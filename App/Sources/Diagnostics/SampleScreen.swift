#if DEBUG
import PocketdKit
import SwiftUI
import UIKit

/// A still preview of one screen. A separate App keeps the ordinary app
/// delegate, StoreKit, background work and scene callbacks out of this process.
enum SampleScreen: String {
    case calendar = "ask-day", reminder = "ask-reminder", brain, today, sleep, routines, server, models

    static let requested = ProcessInfo.processInfo.environment["POCKETD_SAMPLE_SCREEN"] != nil
    static let current = ProcessInfo.processInfo.environment["POCKETD_SAMPLE_SCREEN"].flatMap(Self.init(rawValue:))
    static let morning = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2027, month: 1, day: 14, hour: 9, minute: 41))!
    @MainActor static var writes: [PersonalDataWrite] = []

    // Stored property initializers (including the pairing history) read
    // .standard before init. Redirect them before even creating SwiftUI's App.
    nonisolated(unsafe) static let defaults = UserDefaults(suiteName: "dev.pocketd.sample")!
    static func isolateDefaults() {
        defaults.removePersistentDomain(forName: "dev.pocketd.sample")
        let normal = class_getClassMethod(UserDefaults.self, #selector(getter: UserDefaults.standard))!
        let sample = class_getClassMethod(UserDefaults.self, #selector(UserDefaults.sampleDefaults))!
        method_exchangeImplementations(normal, sample)
        precondition(UserDefaults.standard === defaults)
    }

    @MainActor func prepare(_ model: AppModel) async {
        let words = SampleDay(language: AppLanguage.current), now = Self.morning
        let day = words.snapshot(at: now)
        model.profile.name = words.name
        model.conversationStartedAt = now
        switch self {
        case .calendar:
            let question = OfferedQuestion.tomorrow
            let message = ChatMessage(role: .user, content: question.text, sentAt: now, english: question.prompt)
            let events = day.events.suffix(2).map { CalendarEventRow(title: $0.title, start: $0.start, end: $0.end) }
            let request = GenerationRequest(modelID: model.loadedModelID!, messages: [message], origin: .onDeviceChat)
            let (stream, sink) = AsyncStream<GenerationEvent>.makeStream()
            _ = try? await DownloadedDayRead.answer(request, gate: .declaredCapable, callFor: { read in
                read.call(calendar: { range, origin in
                    await PersonalDataTools.calendarPayload(range: range, now: now, origin: origin) { _ in .rows(events, truncated: false) }
                }, reminders: { _, _ in [:] }, health: { _, _ in [:] })
            }, isAdmitted: { _ in true }, emit: { sink.yield($0) })
            sink.finish()
            var answer = ChatMessage.assistant("")
            for await event in stream {
                if case .token(let text) = event { answer.content += text }
                if case .answerCard(let card) = event { answer.cards.append(card) }
            }
            precondition(answer.cards.first?.subject == "tomorrow" && !answer.content.isEmpty)
            model.conversation = [message, answer]
        case .reminder:
            let command = AskReading.of(words.request, languages: [AppLanguage.current], now: now)?.command
            precondition(AppLanguage.isEnglish || command?.change == .addReminder)
            let title = command?.title ?? "Call the dentist"
            // The system date detector anchors “today” to the wall clock. A
            // bare time goes through the clock parser anchored to the sample.
            let payload = await PersonalDataWrites.createReminder(title: title, when: "16:00",
                now: now, origin: .onDeviceChat, existing: { .rows([], truncated: false) }, write: { reminder in
                    guard let due = reminder.due, Calendar.current.isDate(due, inSameDayAs: now),
                          Calendar.current.component(.hour, from: due) == 16 else { return .failed }
                    await MainActor.run {
                        Self.writes = [.init(kind: .reminder, identifier: "sample", title: reminder.title)]
                    }
                    return .written
                })
            let arguments = try! JSONEncoder().encode(["action": "create", "title": title])
            let receipt = AnswerCardCatalogue.standard.card(for: PersonalDataToolNames.reminders,
                arguments: String(decoding: arguments, as: UTF8.self), data: payload)!
            precondition(WriteUndo.offer(for: receipt, from: Self.writes) != nil)
            model.conversation = [.user(words.request), ChatMessage(role: .assistant, content: "", cards: [receipt])]
        case .today:
            model.briefing.snapshot = day
            model.briefing.brief = DailyBrief(text: BriefPrompt.fallback(snapshot: day, name: words.name, now: now),
                                              generatedAt: now, source: .template, snapshot: day)
            model.briefing.lastRefresh = now
            model.briefing.phase = .ready
            precondition(model.tileVerdicts().count == 4)
        case .routines: model.scheduledTasks = await words.routines(at: now)
        case .sleep, .brain, .models, .server: break
        }
    }
}

private extension UserDefaults {
    @objc class func sampleDefaults() -> UserDefaults { SampleScreen.defaults }
}

struct SampleApp: App {
    private let screen = SampleScreen.current!
    @State private var model: AppModel?
    @State private var navigator = Navigator()
    @State private var toasts = ToastCenter()
    @State private var pro = ProStore(sample: .purchased)

    var body: some Scene {
        WindowGroup {
            if let model {
                NavigationStack(path: .constant(screen == .today || navigator.isAskPresented ? [] : [screen])) {
                    Group {
                        if screen == .today { TodayView().background(SampleMarker(screen: .today)) }
                        else { Color.pd.canvas.ignoresSafeArea() }
                    }
                    .navigationDestination(for: SampleScreen.self) { page in
                        destination(page).background(SampleMarker(screen: page))
                    }
                }
                .sheet(isPresented: .constant(navigator.isAskPresented)) {
                    ConversationSheet(toasts: toasts).allowsHitTesting(false).interactiveDismissDisabled()
                }
                .environment(model).environment(navigator).environment(toasts).environment(pro)
                .defaultAppStorage(SampleScreen.defaults)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            } else {
                Color.pd.canvas.task {
                    let prepared = AppModel(sample: screen)
                    await screen.prepare(prepared)
                    if screen == .calendar || screen == .reminder {
                        navigator.presentAsk(in: prepared.currentConversationID, focus: false)
                    }
                    model = prepared
                }
            }
        }
    }

    @ViewBuilder private func destination(_ screen: SampleScreen) -> some View {
        switch screen {
        case .brain: BrainView()
        case .sleep:
            let now = SampleScreen.morning
            SleepDetailView(detail: .make(nights: DemoDay.nights(now: now), availability: .connected, now: now))
        case .routines: RoutinesView()
        case .server: OtherDevicesView()
        case .models: MoreBrainsView()
        default: EmptyView()
        }
    }
}

/// Measure in window coordinates, including the sheet offset. Report only a
/// mounted view whose layout has stopped moving in the foreground window.
struct SampleMarker: UIViewRepresentable {
    let screen: SampleScreen

    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) { view.screen = screen }

    final class Probe: UIView {
        var screen: SampleScreen?
        private var link: CADisplayLink?
        private var previous = CGRect.zero
        private var since: CFTimeInterval = 0

        override func didMoveToWindow() {
            super.didMoveToWindow()
            link?.invalidate()
            guard window != nil else { return }
            link = CADisplayLink(target: self, selector: #selector(measure))
            link?.add(to: .main, forMode: .common)
        }

        @objc private func measure(_ link: CADisplayLink) {
            guard let screen, screen == SampleScreen.current, let window, window.isKeyWindow,
                  window.windowScene?.activationState == .foregroundActive, !bounds.isEmpty else { return }
            let rect = convert(bounds, to: window)
            if rect != previous { previous = rect; since = link.timestamp; return }
            guard link.timestamp - since > 0.6 else { return }
            let report: [String: Any] = ["screen": screen.rawValue, "language": AppLanguage.current,
                "locale": Locale.current.identifier, "question": OfferedQuestion.tomorrow.text,
                "pid": ProcessInfo.processInfo.processIdentifier, "scale": window.traitCollection.displayScale,
                "rect": [rect.minX, rect.minY, rect.width, rect.height], "rtl": effectiveUserInterfaceLayoutDirection == .rightToLeft]
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("sample-ready.json")
            try! JSONSerialization.data(withJSONObject: report).write(to: file, options: .atomic)
            link.invalidate()
        }
    }
}
#endif
