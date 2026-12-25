import PocketdKit
import SwiftUI

/// The conversation: what was asked, what came back, and the box.
///
/// Two things, and only two: the transcript scrolling, and the bar pinned
/// under it — the composer with exactly one thing above it. That one thing is
/// the Stop pill while a reply is being written, else the notice the
/// conversation has to give (`AppModel.askNotice`), else one follow-up
/// question. No brain pill, no model name, no stack of warnings: the old tab
/// spent nearly half the screen on chrome and left the rest for the answer.
///
/// Everything this screen can do to the user's own data goes through `AppModel`
/// — see `AppModel+Reminders`. Nothing here touches EventKit.
///
/// The content of `ConversationSheet`, which owns the navigation bar (✕,
/// History, New chat) around it.
struct AskView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @Environment(ToastCenter.self) private var toasts: ToastCenter?

    /// Writes still inside their undo window, pulled after every generation.
    @State private var writes: [PersonalDataWrite] = []
    @State private var reminderActions = ReminderCardActions()

    var body: some View {
        ConversationContent(
            writes: writes,
            forcedThinking: stagesPendingStates,
            onExample: ask(_:in:),
            onConnect: connect(_:),
            reminderActions: .init(state: reminderActions, complete: completeReminder(_:)),
            onUndo: undo(_:),
            onCopy: copy(_:),
            onFeedback: feedback(_:)
        )
        .pdBottomBar {
            AskComposer {
                AskBarAccessory(stagedNotice: stagedNotice, onSuggestion: ask(_:in:))
            }
            .padding(.horizontal, PDSpacing.gutter)
            .padding(.top, PDSpacing.xs)
            .padding(.bottom, PDSpacing.xs)
        }
        .pdCanvas()
        .task(id: model.isUsingPrivateCloudCompute) {
            if model.isUsingPrivateCloudCompute { await model.watchCloudStatus() }
        }
        .task {
            #if DEBUG
            if SampleScreen.requested {
                writes = SampleScreen.writes
                return
            }
            // Every card shape on screen at once, without waiting on a brain
            // for each — see `AskPreviewChat`.
            await AskPreviewChat.seedIfRequested(into: model)
            #endif
            await refreshWrites()
        }
        // After a generation, because that is when a tool may have written
        // something. Not on a timer: the pills expire by themselves.
        .onChange(of: model.isGenerating) { _, generating in
            guard !generating else { return }
            Task { await refreshWrites() }
        }
    }

    /// The two mid-generation states, staged rather than reached.
    ///
    /// Both last a second or two under a real brain, which is too short to
    /// screenshot. DEBUG only; in a Release build these are a constant `false`
    /// and a constant `nil`, and nothing can set them.
    private var stagesPendingStates: Bool {
        #if DEBUG
        AskPreviewChat.showsPendingStates
        #else
        false
        #endif
    }

    private var stagedNotice: AskNotice? {
        stagesPendingStates ? .offer(ToolOffer(ability: .calendar)) : nil
    }

    // MARK: - Actions

    /// Examples and follow-ups stay with the thread that drew them. Neither
    /// can appropriate text or photos the person hasn't chosen to send.
    private func ask(_ question: OfferedQuestion, in thread: UUID) {
        guard navigator.isAskPresented, !navigator.isHistoryPresented, model.currentConversationID == thread else { return }
        let accepted = model.deliver(question, in: thread, usingCloud: model.isUsingPrivateCloudCompute)
        if !accepted {
            guard !model.isGenerating else { return }
            toasts?.show(ConversationDraft.occupiedMessage, seconds: 4)
        }
        navigator.presentAsk(in: thread, focus: !accepted || !question.sends || !model.draft.isEmpty)
    }

    /// Through the one door. "Connected" only when iOS said yes.
    private func connect(_ ability: Ability) {
        Task {
            let outcome = await model.connect(ability, from: .chatOffer)
            if outcome.isConnected {
                toasts?.show(String(localized: "\(ability.title) connected", comment: "Short toast message · AskView"), symbol: "checkmark.circle", tint: .pd.positive)
            } else if let sentence = outcome.sentence(for: ability) {
                toasts?.show(sentence, symbol: "exclamationmark.circle", tint: .pd.caution)
            }
        }
    }

    private func completeReminder(_ item: AnswerCard.Item) {
        Task {
            switch await model.completeReminder(item, using: reminderActions) {
            case .ignored: break
            case .failed(let sentence):
                toasts?.show(sentence, symbol: "exclamationmark.circle", tint: .pd.caution)
            case .completed(let completion):
                Haptics.success()
                toasts?.show(completion.sentence, symbol: "checkmark.circle", tint: .pd.positive,
                             action: ToastAction(title: String(localized: "Undo", comment: "Button label · AskView")) { undoTick(completion, item: item) })
            }
        }
    }

    private func undoTick(_ completion: ReminderCompletion, item: AnswerCard.Item) {
        guard let reminder = item.reminder else { return }
        Task {
            guard let restored = await reminderActions.undo(completion, for: item, write: {
                await model.undoCompletion($0, matching: reminder)
            }) else { return }
            if restored {
                toasts?.show(completion.undoneSentence, symbol: "arrow.uturn.backward")
            } else {
                toasts?.show(String(localized: "Pocketd couldn’t confirm Undo. Check Reminders.", comment: "Short toast message · AskView"), symbol: "exclamationmark.circle", tint: .pd.caution,
                             action: completion.canUndo() ? ToastAction(title: String(localized: "Retry", comment: "Button label · AskView")) { undoTick(completion, item: item) } : nil)
            }
        }
    }

    private func undo(_ write: PersonalDataWrite) {
        Task {
            let removed = await model.undoWrite(write)
            await refreshWrites()
            guard removed else {
                toasts?.show(String(localized: "That has already gone.", comment: "Short toast message · AskView"), symbol: "exclamationmark.circle", tint: .pd.caution)
                return
            }
            Haptics.success()
            // The block that said "Reminder set" now says it was removed: the
            // transcript is a record, and that line is no longer true.
            model.markWriteUndone(write)
            model.dayMayHaveChanged()
            toasts?.show(
                AnswerWords.curlingQuotes(WriteUndo.undoneSentence(for: write)),
                symbol: "arrow.uturn.backward",
                tint: .pd.ink
            )
        }
    }

    /// The cards too. The substance of an answer that ran a tool is drawn rather
    /// than written, so copying the prose alone hands back "here is your day"
    /// and none of the day.
    private func copy(_ message: ChatMessage) {
        UIPasteboard.general.string = ([ReplyMarker.strippingStopped(message.content)] + message.cards.map(\.transcript))
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
        Haptics.tap()
        toasts?.show(String(localized: "Copied", comment: "Short toast message · AskView"), symbol: "doc.on.doc")
    }

    private func feedback(_ positive: Bool) {
        model.record(.answerFeedback(positive: positive))
        Haptics.tap()
        toasts?.show(String(localized: "Thanks", comment: "Short toast message · AskView"), symbol: positive ? "hand.thumbsup" : "hand.thumbsdown")
    }

    private func refreshWrites() async {
        writes = await model.recentWrites()
    }
}

// MARK: - The scrolling part

/// The transcript, or — before the first question — the empty conversation.
///
/// Its own view so that `model.conversation`, which changes on every token, is
/// read here and not by `AskView`: the screen's body, and the bar under it, do
/// not run again per word.
private struct ConversationContent: View {
    let writes: [PersonalDataWrite]
    let forcedThinking: Bool
    let onExample: (OfferedQuestion, UUID) -> Void
    let onConnect: (Ability) -> Void
    let reminderActions: AnswerCardView.ReminderActions
    let onUndo: (PersonalDataWrite) -> Void
    let onCopy: (ChatMessage) -> Void
    let onFeedback: (Bool) -> Void

    @Environment(AppModel.self) private var model
    /// Read so the source row is re-judged on coming back from Settings,
    /// where a refusal may just have been turned into a yes.
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        if model.conversation.isEmpty && !forcedThinking {
            let thread = model.currentConversationID
            ScrollView {
                AskEmptyState(
                    readsYourDay: model.brainStatus != .cannotReadYourDay,
                    onExample: { onExample($0, thread) },
                    onConnect: onConnect,
                    offSource: offSource
                )
                .padding(.bottom, PDSpacing.l)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .conversationScrollEdges()
        } else {
            AskTranscript(
                writes: writes,
                reminderActions: reminderActions,
                onUndo: onUndo,
                onCopy: onCopy,
                onFeedback: onFeedback,
                forcedThinking: forcedThinking
            )
        }
    }

    /// Calendar, then Reminders: the first that Pocketd cannot read yet.
    ///
    /// Off means the switch is off *or* iOS has not said yes — a switch left
    /// on over a refusal still reads nothing. Health is not offered here: it
    /// is optional, and a sheet about your day opens with your day.
    private var offSource: Ability? {
        // `standingGrant` asks EventKit directly, which SwiftUI cannot watch.
        // The door writes iOS's answer here when Connect gets one, so reading
        // it is what redraws this row the moment Calendar is allowed.
        _ = model.personalDataAuthorization
        _ = scenePhase
        return [Ability.calendar, .reminders].first { ability in
            !(model.isOn(ability) && model.standingGrant(for: ability) == .granted)
        }
    }
}

// MARK: - Above the bar

/// The one thing above the composer: Stop, a notice, or a follow-up question.
///
/// In that order. Stop while a reply is being written, because it is the only
/// control that matters then; the notice next, because it is something the
/// reader may need to act on; and only when there is nothing to say, the next
/// question — chosen from the last answer's own subject.
private struct AskBarAccessory: View {
    /// A notice to draw instead of the model's own. DEBUG launch argument only.
    let stagedNotice: AskNotice?
    let onSuggestion: (OfferedQuestion, UUID) -> Void

    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator

    var body: some View {
        Group {
            if model.isGenerating {
                PillButton(title: String(localized: "Stop", comment: "Small button · AskView"), symbol: "stop.fill") {
                    Haptics.tap()
                    model.stopGenerating(.stopButton)
                }
                .accessibilityHint("Stops the answer being written")
            } else if let refusal = model.dayRefusal, model.brainStatus == .cannotReadYourDay {
                // The question just asked, answered honestly: this brain
                // cannot see what it was about. Shown even when the general
                // warning was put away — this one is about this question.
                //
                // No ✕. It goes by itself with the next question sent or a new
                // conversation, and the ✕'s column was what squeezed the
                // sentence onto two lines ("This brain can't read / your
                // reminders.") beside a card with room to spare.
                NoticeCard(
                    symbol: refusal.symbol,
                    tint: .pd.caution,
                    text: refusal.sentence,
                    linkTitle: String(localized: "Switch", comment: "Button label on a notice card · AskView"),
                    action: { navigator.openYou(.brain) }
                )
            } else if let notice = stagedNotice ?? model.askNotice {
                AskNoticeView(notice: notice)
            } else if let followUp {
                let thread = model.currentConversationID
                SuggestionChip(followUp.text, symbol: followUp.symbol) {
                    onSuggestion(followUp, thread)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .transition(.opacity)
        .animation(PDMotion.gentle, value: model.isGenerating)
    }

    /// From the last answer only, and only one that drew something: what to
    /// ask next depends on what was just read.
    private var followUp: OfferedQuestion? {
        guard let lastIndex = model.conversation.indices.last else { return nil }
        let last = model.conversation[lastIndex]
        guard last.role == .assistant, !last.cards.isEmpty,
              !ReplyMarker.isMarkedStopped(last.content) else { return nil }
        let question = model.conversation[..<lastIndex].last(where: { $0.role == .user })
        return OfferedQuestion.followUp(after: last.cards, lastQuestion: question, now: DemoClock.now)
    }
}
