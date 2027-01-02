import Foundation
import Observation
import PocketdKit

/// Snapshots and the command-line server have no connection to the owner's calendars.
protocol DaySource: Sendable {
    func status(_ entity: PersonalDataEntity) -> PersonalDataAuthorization
    func requestReadAccess(to entity: PersonalDataEntity) async -> PersonalDataAuthorization
    func dayEvents(in interval: DateInterval, limit: Int) async -> PersonalDataLookup<DayEvent>
    func dayReminders(limit: Int) async -> PersonalDataLookup<DayReminder>
    func events(in interval: DateInterval, limit: Int) async -> PersonalDataLookup<CalendarEventRow>
    func reminders(in window: DateWindow, limit: Int) async -> PersonalDataLookup<ReminderRow>
    func completeReminder(_ reminder: DayReminder) async -> WriteResult
    func uncompleteReminder(identifier: String, matching reminder: DayReminder?) async -> WriteResult
    func recentWrites(now: Date) async -> [PersonalDataWrite]
    func undo(_ write: PersonalDataWrite) async -> WriteResult
}

@MainActor @Observable final class PersonalDay {
    let source: (any DaySource)?
    private let defaults: UserDefaults
    private let brains: BrainLibrary
    private let chat: ChatModel
    private let usage: UsageData
    private(set) var connected: Set<Ability> = []
    private(set) var refused: Set<Ability> = []
    private(set) var requesting: Ability?
    private(set) var events: [DayEvent] = []
    private(set) var reminders: [DayReminder] = []
    private(set) var snapshot = TodaySnapshot(generatedAt: .now, health: .unavailable)
    private(set) var writes: [PersonalDataWrite] = []
    private(set) var checked: DayReminder?
    private(set) var receipt: ReminderCompletion?
    private(set) var pending: Set<String> = []
    private(set) var isWriting = false
    private(set) var modelBrief: String?
    let checks = ReminderCardActions()
    var failure: String?
    var name: String {
        didSet { defaults.set(name, forKey: Keys.name); if oldValue != name { invalidate() } }
    }
    @ObservationIgnored private var revision = UUID()
    @ObservationIgnored private var generation: Task<Void, Never>?
    @ObservationIgnored private var author = UUID()
    @ObservationIgnored private var attempted: UUID?
    @ObservationIgnored var onDisconnect: (() -> Void)?
    static let abilities: [Ability] = [.calendar, .reminders]

    init(_ source: (any DaySource)?, defaults: UserDefaults, brains: BrainLibrary, chat: ChatModel, usage: UsageData) {
        self.source = source
        self.defaults = defaults
        self.brains = brains
        self.chat = chat
        self.usage = usage
        name = defaults.string(forKey: Keys.name) ?? ""
    }

    var agenda: DayAgenda { .make(events: events, availability: snapshot.calendar, now: snapshot.generatedAt) }
    var due: ReminderAgenda { .make(reminders: reminders, availability: snapshot.reminders, now: snapshot.generatedAt) }
    var greeting: String { BriefPrompt.greeting(.from(now: snapshot.generatedAt), name: name) }
    var brief: String {
        if let modelBrief { return modelBrief }
        guard snapshot.hasAnythingConnected else { return mac("Choose Calendar or Reminders to see your day here.") }
        let text = BriefPrompt.fallback(snapshot: snapshot, name: name, now: snapshot.generatedAt)
        return String(text.dropFirst(text.hasPrefix(greeting) ? greeting.count : 0)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func key(_ ability: Ability) -> String { ability == .calendar ? Keys.calendar : Keys.reminders }
    func wants(_ ability: Ability) -> Bool { defaults.bool(forKey: key(ability)) }

    func set(_ ability: Ability, on: Bool) async {
        guard let source, let entity = ability.entity, requesting == nil else { return }
        requesting = ability
        defer { requesting = nil }
        defaults.set(on, forKey: key(ability))
        if on {
            let result = await source.requestReadAccess(to: entity)
            if result == .notDetermined { failure = String(localized: "That didn't work.") }
        } else {
            usage.record(.abilityDisabled(ability: ability.rawValue))
        }
        await refresh()
    }

    /// Recheck both the in-app switches and the current OS answer. A stale, slower read may
    /// never put back a source after the switch goes off, or after a successful tick.
    func refresh(now: Date = .now, calendar: Calendar = .current) async {
        guard let source else { return }
        let read = UUID()
        revision = read
        let wanted = Set(Self.abilities.filter(wants))
        let allowed = Set(wanted.filter { ability in ability.entity.map { source.status($0).canRead } == true })
        refused = wanted.subtracting(allowed)
        if connected != allowed {
            if !connected.isSubset(of: allowed) {
                if chat.isPersonalReply { chat.stop(.interrupted) }
                onDisconnect?()
            }
            connected = allowed
            invalidate()
            if !allowed.contains(.calendar) { events.removeAll() }
            if !allowed.contains(.reminders) { reminders.removeAll(); checked = nil; receipt = nil }
            publish(now: now, calendar: calendar)
            await brains.connect(calendar: allowed.contains(.calendar), reminders: allowed.contains(.reminders))
        }
        let today = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: 2, to: today), revision == read else { return }
        var freshEvents: [DayEvent] = [], freshReminders: [DayReminder] = []
        var unread = Set<Ability>()
        if allowed.contains(.calendar) {
            switch await source.dayEvents(in: DateInterval(start: today, end: end), limit: 60) {
            case .rows(let rows, _): freshEvents = rows
            case .unauthorized: unread.insert(.calendar)
            }
        }
        guard revision == read, !Task.isCancelled else { return }
        if allowed.contains(.reminders) {
            switch await source.dayReminders(limit: 100) {
            case .rows(let rows, _): freshReminders = rows
            case .unauthorized: unread.insert(.reminders)
            }
        }
        let ledger = await source.recentWrites(now: now)
        guard revision == read, !Task.isCancelled else { return }
        if !unread.isEmpty {
            connected.subtract(unread)
            refused.formUnion(unread)
            await brains.connect(calendar: connected.contains(.calendar), reminders: connected.contains(.reminders))
            guard revision == read else { return }
        }
        if events != freshEvents || reminders != freshReminders || !calendar.isDate(snapshot.generatedAt, inSameDayAs: now)
            || snapshot.hasTurned(between: snapshot.generatedAt, and: now) || TimeOfDayKind.from(now: snapshot.generatedAt) != .from(now: now) {
            invalidate()
        }
        events = freshEvents
        reminders = freshReminders
        writes = ledger
        publish(now: now, calendar: calendar)
    }

    private func publish(now: Date, calendar: Calendar) {
        func status(_ ability: Ability) -> TodaySnapshot.Availability {
            connected.contains(ability) ? .connected : refused.contains(ability) ? .refused : .off
        }
        let start = calendar.startOfDay(for: now)
        snapshot = TodaySnapshot(generatedAt: now, calendar: status(.calendar), reminders: status(.reminders), health: .unavailable,
            events: events.map { .init(title: $0.title, start: $0.start, end: $0.end, isAllDay: $0.isAllDay, location: $0.location) },
            dueToday: reminders.filter { $0.due.map { calendar.isDate($0, inSameDayAs: now) } == true }.map(\.briefReminder),
            overdue: reminders.filter { ($0.due ?? .distantFuture) < start }.map(\.briefReminder),
            eventsCoverWholeDay: connected.contains(.calendar))
    }

    func invalidate() {
        generation?.cancel()
        author = UUID()
        generation = nil
        modelBrief = nil
        isWriting = false
    }

    func writeBrief() {
        guard AppLanguage.isEnglish, modelBrief == nil, attempted != author, !isWriting, !chat.isReplying,
              snapshot.hasAnythingConnected, let brain = brains.effective, brains.readiness.canAnswer,
              brains.readsDay, let assistant = brains.assistant else { return }
        let stamp = author, facts = snapshot, now = snapshot.generatedAt
        // A rejected paragraph already has a useful fallback. Avoid resubmitting
        // the same day every minute, especially against a daily allowance.
        attempted = stamp
        let messages = BriefPrompt.messages(snapshot: facts, name: name, now: now, timeOfDay: .from(now: now))
        isWriting = true
        generation = Task { [weak self] in
            guard let self else { return }
            defer { if stamp == author { isWriting = false; generation = nil } }
            do {
                _ = try await brains.prepare(brain)
                guard await assistant.toolGate.registersTools, !Task.isCancelled, author == stamp else { return }
                let request = GenerationRequest(modelID: brain.modelID, messages: messages,
                    options: GenerationOptions(maxTokens: 230), origin: .scheduledTask(id: stamp))
                var output = "", ended = false
                for try await event in try await assistant.generateWithoutTools(request) {
                    try Task.checkCancellation()
                    switch event {
                    case .token(let text): output += text
                    case .finished(let reason, _): ended = reason == .stop
                    default: break
                    }
                }
                guard ended, stamp == author, brains.effective == brain, !Task.isCancelled else { return }
                let clean = PromptEcho.clean(output, against: messages)
                guard !clean.isMostlyEcho, let screened = BriefPrompt.screened(clean.text, facts: BriefFacts(snapshot: facts, now: now)) else { return }
                let trimmed = String(screened.dropFirst(screened.hasPrefix(greeting) ? greeting.count : 0)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { modelBrief = trimmed }
            } catch { /* The template already on screen uses these same records. */ }
        }
    }

    func tick(_ row: DayReminder, card: AnswerCard.Item? = nil) async {
        guard let source, connected.contains(.reminders), pending.insert(row.id).inserted else { return }
        defer { pending.remove(row.id) }
        if let card {
            switch await checks.complete(card, enabled: true, origin: .onDeviceChat, write: { await source.completeReminder($0) }) {
            case .ignored: return
            case .failed(let reason): failure = reason; return
            case .completed: break
            }
        } else {
            guard await source.completeReminder(row) == .written else { failure = String(localized: "That didn't work."); return }
            receipt = ReminderCompletion(reminderID: row.id, title: row.title)
            checked = row
        }
        await refresh()
    }

    func undoTick(_ completion: ReminderCompletion, card: AnswerCard.Item? = nil) async {
        guard let source, connected.contains(.reminders), completion.canUndo(),
              let row = card?.reminder ?? checked, row.id == completion.reminderID,
              pending.insert(row.id).inserted else { return }
        defer { pending.remove(row.id) }
        if let card {
            guard await checks.undo(completion, for: card, write: { value in
                await source.uncompleteReminder(identifier: value.reminderID, matching: row) == .written
            }) == true else { failure = String(localized: "That didn't work."); return }
        } else {
            guard completion == receipt, await source.uncompleteReminder(identifier: row.id, matching: row) == .written else {
                failure = String(localized: "That didn't work."); return
            }
            receipt = nil; checked = nil
        }
        await refresh()
    }

    func undo(_ write: PersonalDataWrite) async {
        guard let source, !WriteUndo.isExpired(write), writes.contains(write),
              connected.contains(write.kind.toolName == PersonalDataToolNames.calendar ? .calendar : .reminders) else { return }
        guard await source.undo(write) == .written else { failure = String(localized: "That didn't work."); return }
        chat.markUndone(write)
        await refresh()
    }

    #if DEBUG
    func stage(_ events: [DayEvent], _ reminders: [DayReminder], now: Date = .now) {
        self.events = events; self.reminders = reminders
        connected = [.calendar, .reminders]
        publish(now: now, calendar: .current)
    }
    #endif
}
