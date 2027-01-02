import Foundation
import Observation
import PocketdKit

/// The conversations, and the reply being written.
///
/// A reply belongs to the conversation it was asked in, not to the one on screen, so another can be read or started while
/// it is written. One at a time, because there is one engine.
@MainActor
@Observable
final class ChatModel {
    /// A conversation as the sidebar lists it.
    struct Summary: Identifiable, Equatable {
        var id: UUID
        var title: String
        var updatedAt: Date
        var hasDraft: Bool

        init(_ conversation: Conversation) {
            id = conversation.id
            title = conversation.displayTitle
            updatedAt = conversation.updatedAt
            hasDraft = conversation.hasDraft
        }
    }

    /// The reply being written. Its own object, so a word arriving redraws one bubble and not the window.
    @MainActor
    @Observable
    final class Reply {
        enum Phase: Equatable { case gettingReady(String), thinking, writing }

        let target: GenerationTarget
        let modelID: String
        fileprivate(set) var phase: Phase
        fileprivate(set) var text = ""

        init(target: GenerationTarget, modelID: String, phase: Phase) {
            self.target = target
            self.modelID = modelID
            self.phase = phase
        }
    }

    /// How fast a reply came, for this session's replies. Not kept.
    struct Speed: Equatable {
        var brain: String
        var tokensPerSecond: Double
        var seconds: Double
        var modelID: String?
    }

    /// Offer the missing source before a personal question goes to a model.
    enum DayQuestion: Equatable {
        case calendar, reminders, health

        var sentence: String {
            switch self {
            case .calendar: String(localized: "So Pocketd can see what's on")
            case .reminders: String(localized: "So Pocketd can see what's due")
            case .health: mac("Health data is unavailable on this Mac.")
            }
        }

        /// The iPhone app's own detector, which stays silent unless a sentence is plainly about the asker's data.
        static func asked(in text: String, calendar: Bool = false, reminders: Bool = false) -> DayQuestion? {
            switch ToolOffer.decide(for: SystemModelWrites.subjectForRouting(text), enabled: .init(calendar: calendar, reminders: reminders, health: false))?.ability {
            case .calendar?: .calendar
            case .reminders?: .reminders
            case .health?: .health
            case .localServer?, nil: nil
            }
        }
    }

    // MARK: State

    private(set) var summaries: [Summary] = []
    private(set) var currentID = UUID()
    /// The conversation on screen.
    private(set) var messages: [ChatMessage] = []
    var draft = "" {
        didSet {
            guard draft != oldValue else { return }
            if dayQuestion != nil { dayQuestion = nil }
            if waitingID == currentID { stopWaiting() }
            if offered?.text != draft { offered = nil }
            keepDraft()
        }
    }
    private(set) var pictures: [Data] = []
    private(set) var reply: Reply?
    private(set) var failure: ReplyFailure?
    private(set) var dayQuestion: DayQuestion?
    /// The conversation whose draft goes as soon as a brain can take it.
    private(set) var waitingID: UUID?
    private(set) var failedSaves: Set<UUID> = []
    var saveFailed: Bool { !failedSaves.isEmpty }
    private(set) var isPersonalReply = false
    private(set) var speeds: [GenerationSlot: Speed] = [:]
    private(set) var rated: [GenerationSlot: Bool] = [:]
    private(set) var deleted: Conversation?
    private(set) var undoFailed = false
    @ObservationIgnored private var replacement: UUID?
    @ObservationIgnored private var forgetDeleted: Task<Void, Never>?
    static let usualSize = 15
    static let sizes = 13...24
    private(set) var textSize: Int

    func setTextSize(_ points: Int) {
        textSize = min(Self.sizes.upperBound, max(points, Self.sizes.lowerBound))
        defaults.set(textSize, forKey: Keys.chatTextSize)
    }
    var instructions: String {
        didSet { defaults.set(instructions, forKey: Keys.instructions) }
    }

    struct GenerationSlot: Hashable {
        var conversation: UUID
        var index: Int
    }

    static let standardInstructions = "You are a helpful assistant."
    /// Each picture is hundreds of tokens before a word of the question is read.
    static let mostPictures = 4

    @ObservationIgnored private var threads: [UUID: Conversation] = [:]
    @ObservationIgnored private let store: TranscriptFiles
    @ObservationIgnored private let brains: BrainLibrary
    @ObservationIgnored private let usage: UsageData
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var tracker: AnswerTracker?
    @ObservationIgnored private var versions: [UUID: UUID] = [:]
    @ObservationIgnored private var offered: OfferedQuestion?
    @ObservationIgnored private var waitingSelection: UUID?
    @ObservationIgnored private var turn: ModelWriteTurn?
    @ObservationIgnored private var settling: Task<Void, Never>?
    @ObservationIgnored private var main: UUID?
    @ObservationIgnored private var historyLoaded = false
    @ObservationIgnored var onCards: (() -> Void)?
    @ObservationIgnored var onSubmit: (() -> Void)?
    @ObservationIgnored private var draftSave: Task<Void, Never>?
    @ObservationIgnored private var flush: Task<Void, Never>?
    @ObservationIgnored private var buffer = ""
    @ObservationIgnored private var lastCheckpoint = Date.distantPast
    @ObservationIgnored private(set) var lastUse: Date?
    @ObservationIgnored var maximumTokens: () -> Int = { 4096 }
    @ObservationIgnored var onActivity: (() -> Void)?

    init(store: TranscriptFiles, brains: BrainLibrary, usage: UsageData, defaults: UserDefaults) {
        self.store = store
        self.brains = brains
        self.usage = usage
        self.defaults = defaults
        let size = defaults.integer(forKey: Keys.chatTextSize)
        textSize = Self.sizes.contains(size) ? size : Self.usualSize
        main = defaults.string(forKey: Keys.currentConversation).flatMap(UUID.init(uuidString:))
        instructions = defaults.string(forKey: Keys.instructions) ?? Self.standardInstructions
        if main == nil { main = currentID }
    }

    func load() async {
        for thread in await store.all() where threads[thread.id] == nil { threads[thread.id] = thread }
        historyLoaded = true
        refreshSummaries()
        // Back to what was open. A conversation that was being typed into has its draft with it.
        if messages.isEmpty, draft.isEmpty, pictures.isEmpty, let id = main, threads[id] != nil {
            show(id)
        }
    }

    // MARK: Which conversation

    var isBlank: Bool { messages.isEmpty }
    var isReplying: Bool { reply != nil }
    var isReplyingHere: Bool { reply?.target.conversation == currentID }
    var replyingID: UUID? { reply?.target.conversation }

    /// The conversation as it would be saved now, for exporting.
    var current: Conversation { snapshot(currentID) }

    func open(_ id: UUID) {
        if id == currentID { rememberMain(id); return }
        guard threads[id] != nil else { return }
        guard leave() else { return }
        show(id)
    }

    /// A blank conversation. One that is already blank is used again rather than joined by another.
    func startNew() {
        guard !current.isEmpty || current.topic != nil else { rememberMain(currentID); return }
        guard leave() else { return }
        display(Conversation())
    }

    /// On context exhaustion, let the person edit the last question in a
    /// fresh thread. Never send it as a retry or replace a newer draft.
    func continueInNewChat() {
        let question = current.hasDraft || !canRepeat ? nil : messages.last(where: { $0.role == .user })
        let before = currentID
        startNew()
        guard before != currentID, let question, current.isEmpty else { return }
        draft = question.content
        for image in question.images { attach(image) }
    }

    /// A supplied question never inherits another draft or a previous reply's authority.
    @discardableResult
    func enter(_ entry: ConversationEntry, question: OfferedQuestion? = nil, supplied: String? = nil) -> Bool {
        let needsEmpty = question != nil || supplied != nil
        guard !needsEmpty || !isReplying else { return false }
        let outgoing = current
        let target = entry.destination(current: outgoing, history: summaries.compactMap { threads[$0.id] }, main: main, needsEmptyDraft: needsEmpty)
        guard !needsEmpty || !target.hasDraft else { return false }
        if target.id != currentID {
            guard leave() else { return false }
            display(target, explicit: entry == .main)
        }
        if let question { return suggest(question) }
        if let supplied { draft = supplied; send() }
        return true
    }

    @discardableResult
    func suggest(_ question: OfferedQuestion) -> Bool {
        ConversationDraft(thread: currentID, text: draft, photos: pictures).acceptSuggestion(in: currentID, busy: isReplying) {
            draft = question.stem ?? question.text
            offered = question
            if question.sends { send() }
        }
    }

    @discardableResult
    func leave() -> Bool {
        draftSave?.cancel()
        let thread = snapshot(currentID)
        if !historyLoaded, thread.isEmpty { return true }
        do {
            try store.saveBeforeLeaving(forDisk(thread))
            versions[currentID] = nil
            failedSaves.remove(currentID)
            threads[currentID] = thread.isEmpty ? nil : thread
            refreshSummaries()
            stopWaiting()
            return true
        } catch {
            versions[currentID] = nil
            failedSaves.insert(currentID)
            return false
        }
    }

    private func show(_ id: UUID) {
        guard let thread = threads[id] else { return }
        display(thread)
    }

    private func rememberMain(_ id: UUID) {
        main = id
        defaults.set(id.uuidString, forKey: Keys.currentConversation)
    }

    private func display(_ thread: Conversation, explicit: Bool = true) {
        if thread.topic != nil { threads[thread.id] = thread }
        currentID = thread.id
        messages = thread.messages
        draftSave?.cancel()
        draft = thread.draft
        draftSave?.cancel()
        pictures = thread.draftImages ?? []
        failure = nil
        dayQuestion = nil
        offered = nil
        if explicit { rememberMain(thread.id) }
    }

    func rename(_ id: UUID, to title: String) {
        guard threads[id] != nil else { return }
        threads[id]?.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        save(id)
    }

    func delete(_ id: UUID) async {
        guard threads[id] != nil || id == currentID else { return }
        if reply?.target.conversation == id { stop(.conversationClosed) }
        if waitingID == id { stopWaiting() }
        let removed = snapshot(id)
        do { try store.delete(id) } catch { failedSaves.insert(id); return }
        discardUndo()
        deleted = removed
        forgetDeleted = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(15))) != nil else { return }
            self?.discardUndo()
        }
        versions[id] = nil
        failedSaves.remove(id)
        threads[id] = nil
        refreshSummaries()
        if id == currentID {
            display(Conversation(), explicit: id == main)
            replacement = currentID
        }
        if id == main { rememberMain(currentID) }
        speeds = speeds.filter { $0.key.conversation != id }
        rated = rated.filter { $0.key.conversation != id }
    }

    /// The file was actually deleted. One short-lived in-memory copy can
    /// restore it; never keep deleted text in a system undo stack or on disk.
    func undoDelete() {
        guard let deleted, threads[deleted.id] == nil else { return }
        do { try store.saveBeforeLeaving(deleted) } catch {
            undoFailed = true
            forgetDeleted?.cancel()
            return
        }
        threads[deleted.id] = deleted
        refreshSummaries()
        if currentID == replacement, current.isEmpty, !isReplyingHere {
            display(deleted, explicit: currentID == main)
        }
        discardUndo()
    }

    func discardUndo() {
        forgetDeleted?.cancel()
        forgetDeleted = nil
        replacement = nil
        deleted = nil
        undoFailed = false
    }

    func deleteAll() async {
        discardUndo()
        stop(.conversationClosed)
        waitingID = nil
        draftSave?.cancel()
        do { try store.deleteAll() } catch { failedSaves.insert(currentID); return }
        versions.removeAll(); failedSaves.removeAll()
        threads.removeAll(); summaries.removeAll(); speeds.removeAll(); rated.removeAll()
        display(Conversation())
    }

    func conversation(_ id: UUID) -> Conversation? { threads[id] }

    func markUndone(_ write: PersonalDataWrite) {
        let text = WriteUndo.undoneSentence(for: write)
        for i in messages.indices.reversed() {
            guard let j = messages[i].cards.lastIndex(where: { WriteUndo.offer(for: $0, from: [write], now: write.madeAt) != nil }) else { continue }
            messages[i].cards[j].lede = text
            messages[i].cards[j].symbol = "arrow.uturn.backward"
            messages[i].cards[j].wrote = nil
            if messages[i].cards.count == 1 { messages[i].content = text }
            save(currentID)
            return
        }
    }

    /// Titles and words said, whatever their case.
    func matches(_ search: String) -> [Summary] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return summaries }
        return summaries.filter { summary in
            summary.title.localizedStandardContains(term)
                || threads[summary.id]?.draft.localizedStandardContains(term) == true
                || threads[summary.id]?.messages.contains { $0.content.localizedStandardContains(term) } == true
        }
    }

    // MARK: Pictures

    func attach(_ picture: Data) {
        guard pictures.count < Self.mostPictures else { return }
        stopWaiting()
        pictures.append(picture)
        keepDraft()
    }

    func removePicture(at index: Int) {
        guard pictures.indices.contains(index) else { return }
        stopWaiting()
        pictures.remove(at: index)
        keepDraft()
    }

    // MARK: Asking

    var canSend: Bool {
        !isReplying && !(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pictures.isEmpty)
    }

    var canRepeat: Bool {
        guard let index = messages.lastIndex(where: { $0.role == .user }),
              !messages[index...].contains(where: { $0.cards.contains { $0.wrote != nil } }) else { return false }
        return !SystemModelWrites.isChange(GenerationRequest(modelID: "", messages: [messages[index]], origin: .onDeviceChat))
    }

    /// - Parameter anyway: Sends a question about the person's day after they have been told it can't be answered here.
    func send(anyway: Bool = false) { submit(anyway: anyway, replay: false) }

    private func submit(anyway: Bool, replay: Bool) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSend else { return }
        guard pictures.isEmpty || brains.seesPictures else {
            failure = ReplyFailure(SystemModelFailure.pictures.error)
            return
        }
        guard let brain = brains.effective, brains.readiness.canAnswer else {
            switch brains.readiness {
            case .arriving, .checking:
                waitingID = currentID
                waitingSelection = brains.selection
            default: stopWaiting()
            }
            return
        }
        let reading = offered?.text == text ? offered?.reading : AskReading.of(text)
        if !anyway, let question = DayQuestion.asked(in: reading?.english ?? text,
                                                    calendar: brains.readsDay && brains.calendar,
                                                    reminders: brains.readsDay && brains.reminders) {
            dayQuestion = question
            return
        }
        stopWaiting()
        onSubmit?()
        dayQuestion = nil
        failure = nil
        let now = Date()
        var thread = snapshot(currentID)
        thread.messages.append(ChatMessage(role: .user, content: text, images: pictures, sentAt: now, english: reading?.english))
        thread.messages.append(ChatMessage(role: .assistant, content: "", sentAt: now))
        thread.modelID = brain.modelID
        thread.updatedAt = now
        thread.draft = ""
        thread.draftImages = nil
        threads[currentID] = thread
        messages = thread.messages
        draftSave?.cancel()
        draft = ""
        draftSave?.cancel()
        pictures = []
        if thread.topic == nil { rememberMain(currentID) }
        write(GenerationTarget(conversation: currentID, slot: thread.messages.count - 1), with: brain,
              submitted: replay ? nil : text, reading: reading)
        // Before there is a word to save: the question is worth keeping even if nothing ever answers it.
        save(currentID)
    }

    /// Called when a brain becomes able to answer.
    func sendWaiting() {
        guard let waitingID, brains.readiness.canAnswer, !isReplying else { return }
        // Only while it is still the draft on screen. Someone who has gone elsewhere can send it when they are back.
        guard waitingID == currentID, waitingSelection == brains.selection, brains.effective != .privateCloudCompute else {
            stopWaiting()
            return
        }
        send()
    }

    func stopWaiting() { waitingID = nil; waitingSelection = nil }

    /// Asks the last question again in place of the answer it got.
    func askAgain() {
        guard !isReplying, brains.readiness.canAnswer, let index = messages.lastIndex(where: { $0.role == .user }) else { return }
        let question = messages[index]
        guard question.images.isEmpty || brains.seesPictures else {
            failure = ReplyFailure(SystemModelFailure.pictures.error); return
        }
        guard canRepeat else { return }
        let slot = GenerationSlot(conversation: currentID, index: index + 1)
        speeds[slot] = nil; rated[slot] = nil
        messages.removeSubrange(index...)
        threads[currentID]?.messages = messages
        // Whatever was being typed is kept for after.
        let (typed, staged) = (draft, pictures)
        draft = question.content
        pictures = question.images
        submit(anyway: true, replay: true)
        if isReplying { draft = typed; pictures = staged; keepDraft() }
    }

    private func write(_ target: GenerationTarget, with brain: BrainChoice, submitted: String?, reading: AskReading?) {
        let modelID = brain.modelID
        usage.record(.chatMessageSent(modelID: modelID))
        tracker = AnswerTracker(modelID: modelID)
        let isResident = brain == .builtIn || brains.residentID == modelID
        let reply = Reply(target: target, modelID: modelID,
                          phase: isResident ? .thinking : .gettingReady(brains.name(of: modelID)))
        self.reply = reply
        buffer = ""
        lastUse = Date()

        let history = ReplyMarker.modelHistory(Array(threads[target.conversation]?.messages.dropLast() ?? []))
        let system = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        let prompt = AppLanguage.askingForReply(DateContext.inject(into: (system.isEmpty ? [] : [.system(system)]) + history))
        let request = GenerationRequest(
            modelID: modelID, messages: prompt, options: GenerationOptions(maxTokens: maximumTokens()), origin: .onDeviceChat,
            submittedQuestion: submitted, reading: reading
        )
        turn = request.modelWriteTurn
        isPersonalReply = brains.readsDay && (brains.calendar || brains.reminders)
        work = Task { [weak self] in
            await self?.run(request, reply: reply, brain: brain)
        }
        onActivity?()
    }

    private func run(_ request: GenerationRequest, reply: Reply, brain: BrainChoice) async {
        let clock = ContinuousClock.now
        var firstWord: ContinuousClock.Instant?
        var tokens = 0
        var failed: (any Error)?
        var completed = false
        var counted = false
        do {
            var attempts = 0
            while true {
                do {
                    let engine = try await brains.prepare(brain)
                    try Task.checkCancellation()
                    if self.reply === reply { reply.phase = .thinking }
                    for try await event in try await engine.generate(request) {
                        guard self.reply === reply else { return }
                        tracker?.note(event)
                        switch event {
                        case let .token(text):
                            if firstWord == nil { firstWord = .now }
                            buffer += text
                            showSoon(reply)
                        case let .finished(reason, usage):
                            completed = reason != .cancelled
                            tokens = usage.completionTokens
                        case let .answerCard(card):
                            let target = reply.target
                            guard var thread = threads[target.conversation], target.canWrite(to: thread.id, messages: thread.messages) else { continue }
                            thread.messages[target.slot].cards.append(card)
                            threads[thread.id] = thread
                            if thread.id == currentID { messages = thread.messages }
                            if let receipt = turn?.narrationReceipt { buffer = receipt }
                            save(thread.id)
                            onCards?()
                            if !counted && card.reportsSomething { counted = true; usage.usefulAnswer() }
                        case .toolCallStarted:
                            break
                        }
                    }
                    break
                } catch InferenceError.modelMismatch where attempts == 0 && buffer.isEmpty && turn?.preventsReplay != true {
                    // Another device had the server load its own brain between our load and our question.
                    attempts += 1
                }
            }
        } catch {
            failed = error
        }
        guard self.reply === reply else { return }
        if let receipt = turn?.narrationReceipt { buffer = receipt }
        if !completed, failed == nil { failed = InferenceError.cancelled }
        if let failed {
            // The engine was told to stop, and not by the person reading: the memory was freed, or Pocketd is closing.
            let wasStopped = Task.isCancelled || failed is CancellationError || (failed as? InferenceError) == .cancelled
            tracker?.cutOff(wasStopped ? .interrupted : AnalyticsMapping.answerReason(for: failed))
            finish(reply, prompt: request.messages, error: wasStopped ? nil : failed, stopped: wasStopped)
            return
        }
        if let firstWord, tokens > 0 {
            let writing = firstWord.duration(to: .now) / .seconds(1)
            speeds[GenerationSlot(conversation: reply.target.conversation, index: reply.target.slot)] = Speed(
                brain: brains.name(of: reply.modelID),
                tokensPerSecond: Double(tokens) / max(writing, 0.05),
                seconds: clock.duration(to: .now) / .seconds(1), modelID: reply.modelID
            )
        }
        finish(reply, prompt: request.messages, error: nil, stopped: false)
    }

    /// Words arrive hundreds a second on a Mac. Thirty redraws a second is what an eye can use.
    private func showSoon(_ reply: Reply) {
        guard flush == nil else { return }
        flush = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(33))
            guard let self else { return }
            flush = nil
            guard self.reply === reply else { return }
            show(reply)
        }
    }

    private func show(_ reply: Reply) {
        if reply.phase != .writing { reply.phase = .writing }
        reply.text = buffer
        checkpoint(reply)
    }

    private func finish(_ reply: Reply, prompt: [ChatMessage], error: (any Error)?, stopped: Bool) {
        flush?.cancel()
        flush = nil
        // A small brain sometimes ends by repeating its own instructions. Taken out now that the reply is complete.
        let words = PromptEcho(messages: prompt).clean(buffer).text.trimmingCharacters(in: .whitespacesAndNewlines)
        let answered = !words.isEmpty || threads[reply.target.conversation]?.messages.last?.cards.isEmpty == false
        put(stopped ? ReplyMarker.markingStopped(words) : words, in: reply.target)
        if let error {
            fail(ReplyFailure(error), code: (error as NSError).code, in: reply.target)
        } else if !answered, !stopped {
            fail(ReplyFailure(sentence: String(localized: "That one didn't work."), remedy: .tryAgain), code: -1, in: reply.target)
        }
        if let tracker { usage.record(.answerFinished(tracker.report(answered: answered)), since: tracker.startedAt) }
        close()
        save(reply.target.conversation)
    }

    private func fail(_ failure: ReplyFailure, code: Int, in target: GenerationTarget) {
        if target.conversation == currentID {
            var shown = failure
            if shown.remedy == .tryAgain && !canRepeat { shown.remedy = nil }
            self.failure = shown
        }
        usage.record(.errorShown(area: .chat, code: code))
    }

    /// Stops the reply being written, keeping what it had said.
    func stop(_ reason: AnalyticsAnswerReason = .stopButton) {
        guard let reply else { return }
        if let tracker { usage.record(.answerFinished(tracker.report(stopped: reason)), since: tracker.startedAt) }
        let pending = turn
        pending?.revoke()
        let target = reply.target
        let stamp = threads[target.conversation]?.messages.last?.sentAt
        put(ReplyMarker.markingStopped(pending?.narrationReceipt ?? buffer), in: target)
        // Detached from the task first, so a last word on its way can't land on the reply after this one.
        close()
        work?.cancel()
        work = nil
        save(reply.target.conversation)
        if let pending, pending.preventsReplay, let stamp {
            settling = Task { [weak self, previous = settling] in
                await previous?.value
                guard let receipt = await pending.settledReceipt(), let self,
                      let thread = threads[target.conversation], target.canWrite(to: thread.id, messages: thread.messages),
                      thread.messages[target.slot].sentAt == stamp else { return }
                put(ReplyMarker.markingStopped(receipt), in: target)
                save(thread.id)
                onCards?()
            }
        }
    }

    private func close() {
        reply = nil
        turn = nil
        isPersonalReply = false
        tracker = nil
        buffer = ""
        flush?.cancel()
        flush = nil
        lastUse = Date()
        onActivity?()
    }

    /// Writes a reply where it was asked for. An answer with no words is taken out rather than kept as a blank: sent back
    /// to a small brain, a blank is an example of how to answer.
    private func put(_ words: String, in target: GenerationTarget) {
        guard var thread = threads[target.conversation], target.canWrite(to: thread.id, messages: thread.messages) else { return }
        if words.isEmpty && thread.messages[target.slot].cards.isEmpty {
            thread.messages.remove(at: target.slot)
        } else {
            thread.messages[target.slot].content = words
        }
        thread.updatedAt = Date()
        threads[thread.id] = thread
        if thread.id == currentID { messages = thread.messages }
    }

    // MARK: Rating

    func rate(_ index: Int, good: Bool) {
        let slot = GenerationSlot(conversation: currentID, index: index)
        guard rated[slot] == nil else { return }
        rated[slot] = good
        usage.record(.answerFeedback(positive: good))
    }

    func rating(_ index: Int) -> Bool? { rated[GenerationSlot(conversation: currentID, index: index)] }
    func speed(_ index: Int) -> Speed? { speeds[GenerationSlot(conversation: currentID, index: index)] }

    // MARK: Keeping

    private func snapshot(_ id: UUID) -> Conversation {
        var thread = threads[id] ?? Conversation(id: id)
        if id == currentID {
            thread.messages = messages
            thread.draft = draft
            thread.draftImages = pictures.isEmpty ? nil : pictures
        }
        return thread
    }

    private func keepDraft() {
        if current.topic == nil { rememberMain(currentID) }
        draftSave?.cancel()
        draftSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let self else { return }
            save(currentID)
        }
    }

    /// Losing focus is common during a download on Mac. Flush the editor without
    /// treating the switch to another app as cancellation of a queued question.
    func checkpointDraft() {
        guard historyLoaded else { return }
        draftSave?.cancel()
        save(currentID)
    }

    private func checkpoint(_ reply: Reply) {
        guard Date().timeIntervalSince(lastCheckpoint) >= 3, let thread = threads[reply.target.conversation] else { return }
        lastCheckpoint = Date()
        write(thread)
    }

    private func save(_ id: UUID) {
        let thread = snapshot(id)
        if thread.isEmpty { threads[id] = nil } else { threads[id] = thread }
        refreshSummaries()
        write(thread)
    }

    /// In order, one after another: two saves of one conversation must not pass each other.
    ///
    /// The copy on disk already says a reply still being written was cut short, which is how it should read if Pocketd dies
    /// before the end. The finished reply's own save replaces it.
    private func forDisk(_ thread: Conversation) -> Conversation {
        var thread = thread
        if let target = reply?.target, target.canWrite(to: thread.id, messages: thread.messages) {
            thread.messages[target.slot].content = ReplyMarker.markingStopped(turn?.narrationReceipt ?? buffer)
        }
        return thread
    }

    private func write(_ thread: Conversation) {
        let version = UUID(), id = thread.id
        versions[id] = version
        store.schedule(forDisk(thread)) { [weak self] ok in
            guard let self, versions[id] == version else { return }
            if ok { failedSaves.remove(id) } else { failedSaves.insert(id) }
        }
    }

    /// Everything typed or said is on disk when this returns. For quitting.
    func saveNow() async {
        stop(.interrupted)
        await settling?.value
        leave()
        for id in failedSaves where id != currentID {
            if let thread = threads[id], (try? store.saveBeforeLeaving(thread)) != nil { failedSaves.remove(id) }
        }
    }

    private func refreshSummaries() {
        var new = threads.values.filter { !$0.isEmpty }.map(Summary.init)
        new.sort { (a: Summary, b: Summary) -> Bool in
            // Two saved in the same second keep one order rather than swapping places.
            if a.updatedAt == b.updatedAt { return a.id.uuidString < b.id.uuidString }
            return a.updatedAt > b.updatedAt
        }
        if new != summaries { summaries = new }
    }
}

#if DEBUG
extension ChatModel {
    /// Puts conversations on screen without a store, for the screenshots.
    func stage(_ conversations: [Conversation], showing id: UUID?, replying: (text: String, phase: Reply.Phase)? = nil,
               failure: ReplyFailure? = nil, waiting: Bool = false, speed: Speed? = nil, question: DayQuestion? = nil) {
        historyLoaded = true
        threads = Dictionary(uniqueKeysWithValues: conversations.map { ($0.id, $0) })
        refreshSummaries()
        display(id.flatMap { threads[$0] } ?? Conversation())
        draftSave?.cancel()
        if let replying {
            let reply = Reply(target: GenerationTarget(conversation: currentID, slot: messages.count - 1), modelID: "", phase: replying.phase)
            reply.text = replying.text
            self.reply = reply
        }
        self.failure = failure
        dayQuestion = question
        waitingID = waiting ? currentID : nil
        if let speed { speeds[GenerationSlot(conversation: currentID, index: messages.count - 1)] = speed }
    }
}
#endif
