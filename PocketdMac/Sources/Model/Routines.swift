import Foundation
import Observation
import PocketdKit

/// Same banner text as Today. A banner is visible on a locked Mac, so it must
/// never contain a title from an event, reminder, prompt or model response.
enum BriefNotice {
    @TaskLocal static var facts: TodaySnapshot?

    static func sentence(now: Date, calendar: Calendar) async -> String? {
        guard let facts else { return nil }
        return BriefPrompt.notificationSentence(snapshot: facts, now: now, calendar: calendar)
    }

    static func run(sentence: String?, firing: Date, ranAt: Date, context: ExecutionContext) -> TaskRun {
        guard let sentence else { return .nothingToReport(firing: firing, ranAt: ranAt, context: context) }
        return .reported(firing: firing, ranAt: ranAt, context: context, output: Untrusted(sentence))
    }
}

@MainActor @Observable final class Routines {
    let store: ScheduledTaskStore
    private(set) var items: [ScheduledTask] = []
    private(set) var removed: ScheduledTask?
    private(set) var isRunning = false
    private(set) var notificationsOff = false
    var failure: String?
    var editing: RoutineDraft?
    var resultID: UUID?
    @ObservationIgnored private let day: PersonalDay
    @ObservationIgnored private let usage: UsageData
    @ObservationIgnored private let brains: BrainLibrary
    @ObservationIgnored private let chat: ChatModel
    @ObservationIgnored private var sweep: Task<Void, Never>?
    @ObservationIgnored var requestNotifications: (() async -> Bool)?
    @ObservationIgnored var notify: ((ScheduleRunner.Completion) async -> Void)?
    @ObservationIgnored var reschedule: (([ScheduledTask]) async -> Void)?
    @ObservationIgnored var busy: () -> Bool = { false }

    init(directory: URL, day: PersonalDay, brains: BrainLibrary, chat: ChatModel, usage: UsageData) {
        self.day = day; self.brains = brains; self.chat = chat; self.usage = usage
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        store = ScheduledTaskStore(directory: directory)
    }

    func load() async {
        let stored = await store.all()
        items = stored.sorted { lhs, rhs in
            let left = lhs.recurrence.timeOfDay, right = rhs.recurrence.timeOfDay
            if let left, let right, left != right { return left < right }
            return lhs.displayTitle.localizedStandardCompare(rhs.displayTitle) == .orderedAscending
        }
    }

    func existing(_ template: RoutineTemplate) -> ScheduledTask? {
        items.first { RoutineTemplate.matching($0) == template }
    }

    func needsPro(_ draft: RoutineDraft) -> Bool {
        let old = items.first { $0.id == draft.taskID }
        if old == nil, let template = draft.origin {
            return template.needsPro || ProAccess.routineNeedsPro(saving: draft.work, replacing: template.body)
        }
        return ProAccess.routineNeedsPro(saving: draft.work, replacing: old?.body)
    }

    @discardableResult
    func save(_ draft: RoutineDraft, isPro: Bool, notify: Bool = true) async -> Bool {
        if let problem = draft.problem() { failure = problem; return false }
        guard !needsPro(draft) || isPro else { return false }
        let now = Date()
        do {
            if let id = draft.taskID {
                guard try await store.update(id, { draft.apply(to: &$0, now: now) }) != nil else {
                    failure = String(localized: "This routine was deleted."); return false
                }
            } else {
                try await store.save(draft.newTask(now: now))
                let origin: RoutineOrigin = switch draft.origin {
                case .morningBrief: .morningBrief
                case .eveningWrapUp: .eveningWrapUp
                case .overdueWatcher: .overdueWatcher
                case .weeklyReview: .weeklyReview
                case .sleepWatcher, nil: .custom
                }
                usage.record(.routineCreated(template: origin))
            }
            failure = nil
            await load()
            if notify, draft.isEnabled, let requestNotifications { notificationsOff = !(await requestNotifications()) }
            await reschedule?(items)
            return true
        } catch { failure = String(localized: "That didn't work."); return false }
    }

    func setMorning(time: Date, weekdays: Bool) async -> Bool {
        var draft = existing(.morningBrief).map { RoutineDraft($0) } ?? RoutineDraft(.morningBrief)
        draft.time = time; draft.repeats = .weekly; draft.kind = .brief; draft.isEnabled = true
        draft.days = weekdays ? Weekday.workdays : Set(Weekday.allCases)
        return await save(draft, isPro: false)
    }

    func enable(_ id: UUID, _ on: Bool) async {
        do {
            if !on { interrupt() }
            try await store.update(id) { $0.setEnabled(on, at: Date()) }
            await load()
            await reschedule?(items)
        } catch { failure = String(localized: "That didn't work.") }
    }

    func delete(_ id: UUID) async {
        interrupt()
        guard let item = await store.task(id) else { return }
        await store.delete(id)
        await load()
        if items.contains(where: { $0.id == id }) { failure = String(localized: "That didn't work."); return }
        removed = item
        await reschedule?(items)
    }

    func undoDelete() async {
        guard let removed else { return }
        do {
            try await store.save(removed)
            self.removed = nil
            await load()
            await reschedule?(items)
        } catch { failure = String(localized: "That didn't work.") }
    }

    func deleteAll() async {
        interrupt()
        await sweep?.value
        await store.deleteAll()
        editing = nil; removed = nil; resultID = nil
        await load()
        await reschedule?(items)
    }

    func interrupt() { sweep?.cancel() }

    func runDue(now: Date = Date()) async {
        guard !isRunning, !chat.isReplying, !busy() else { return }
        let due = items.filter { $0.isEnabled && ($0.dueness(now: now).isDue || $0.pendingRun(now: now) != nil) }
        guard !due.isEmpty else { return }
        isRunning = true
        defer { isRunning = false; sweep = nil }
        let work = Task { [weak self] in
            guard let self else { return }
            await day.refresh(now: now)
            let source = day.source, enabled = day.connected
            let selection = brains.selection
            let needsBrain = due.contains { $0.body.needsModel }
            var engine: (any InferenceEngine)?
            if needsBrain, let choice = brains.effective, brains.readiness.canAnswer, !Task.isCancelled {
                engine = try? await brains.prepare(choice)
            }
            guard !Task.isCancelled else { return }
            // A missing model may leave a prompt due. Watchers and briefs can still finish.
            let canRunPrompt = engine != nil
            let runner = ScheduleRunner(store: store, engine: engine ?? brains.engine, readEvents: { interval in
                guard enabled.contains(.calendar), let source else { return .unauthorized(.notDetermined) }
                return await source.events(in: interval, limit: PersonalDataTools.rowLimit)
            }, readReminders: { window in
                guard enabled.contains(.reminders), let source else { return .unauthorized(.notDetermined) }
                return await source.reminders(in: window, limit: PersonalDataTools.rowLimit)
            }, host: .init(isUserGenerating: { [self] in
                !canRunPrompt || chat.isReplying || busy() || selection != brains.selection
            }, systemPrompt: { [chat] in chat.instructions }, maxTokens: { [chat] in chat.maximumTokens() },
                          record: { [usage] in usage.record($0) }), now: { now })
            let results = await BriefNotice.$facts.withValue(day.snapshot) { await runner.sweep(in: .deskMode) }
            await load()
            for result in results { await notify?(result) }
            if !results.isEmpty { await reschedule?(items) }
        }
        sweep = work
        await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
    }

    #if DEBUG
    func stage(_ tasks: [ScheduledTask]) { items = tasks }
    #endif
}
