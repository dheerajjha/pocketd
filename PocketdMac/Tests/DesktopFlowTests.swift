import Foundation
import PocketdKit
import Testing

@MainActor @Suite("Desktop entry and delivery") struct DesktopFlowTests {
    @Test("a failed save vetoes navigation and the old click is retired")
    func failedSave() async throws {
        let rig = try Rig()
        await rig.start()
        rig.app.place = .chat
        let folder = rig.folder.appendingPathComponent("Conversations")
        try FileManager.default.removeItem(at: folder)
        try Data([1]).write(to: folder)
        let id = rig.chat.currentID
        rig.chat.draft = "Keep this"
        rig.chat.attach(Data([5, 42]))
        rig.chat.startNew()
        #expect(rig.chat.saveFailed)
        rig.app.place = .server
        #expect(rig.app.place == .chat)
        #expect(rig.chat.currentID == id)
        #expect(!rig.chat.enter(.page(.day)))
        #expect(rig.chat.pictures == [Data([5, 42])])
        #expect(rig.chat.draft == "Keep this")
        try FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(rig.chat.currentID == id)
        rig.chat.startNew()
        #expect(!rig.chat.saveFailed)
        #expect(rig.chat.currentID != id)
        rig.chat.open(id)
        #expect(rig.chat.pictures == [Data([5, 42])])
        #expect(rig.chat.draft == "Keep this")
        await rig.remove()
    }

    @Test("page and shortcut questions respect the chosen chat and its draft")
    func entry() async throws {
        let rig = try Rig(brains: ["qwen3-1.7b"])
        await rig.start()
        let original = rig.chat.currentID
        rig.chat.draft = "My unfinished note"
        rig.chat.attach(Data([2]))
        #expect(!rig.chat.suggest(.overdue))
        #expect(rig.chat.enter(.page(.reminders), question: .remind))
        let page = rig.chat.currentID
        #expect(page != original)
        #expect(rig.chat.current.topic == .reminders)
        #expect(rig.chat.pictures.isEmpty)
        #expect(rig.chat.enter(.main))
        #expect(rig.chat.currentID == original)
        #expect(rig.chat.draft == "My unfinished note")
        #expect(rig.chat.pictures == [Data([2])])
        #expect(rig.chat.enter(.page(.reminders)))
        #expect(rig.chat.currentID == page)
        let invocation = UUID()
        #expect(rig.chat.enter(.shortcut(invocation), supplied: "What is 3 + 2?"))
        #expect(rig.chat.currentID == invocation)
        #expect(rig.chat.current.topic == .shortcut)
        await eventually("reply") { !rig.chat.isReplying }
        await rig.app.finish()
        let next = try Rig(after: rig)
        await next.start()
        #expect(next.chat.currentID == original)
        #expect(next.chat.draft == "My unfinished note")
        await next.remove()
    }

    @Test("a queued question never silently sends edits or a new photo")
    func changedDraft() async throws {
        let rig = try Rig()
        await rig.start()
        let model = try #require(rig.brains.recommended)
        rig.brains.stage(transfers: [ModelTransfer(record: model, state: .waiting)])
        rig.chat.draft = "One"
        rig.chat.send()
        #expect(rig.chat.waitingID == rig.chat.currentID)
        rig.chat.draft = "One more thought"
        rig.chat.attach(Data([3]))
        rig.brains.stage(installed: [model])
        rig.chat.sendWaiting()
        #expect(rig.chat.waitingID == nil)
        #expect(rig.chat.messages.isEmpty)
        #expect(rig.chat.draft == "One more thought")
        rig.chat.send()
        #expect(rig.chat.failure?.remedy == .chooseBrain)
        #expect(rig.chat.pictures.count == 1)
        await rig.remove()
    }

    @Test("the intro offer happens once and only for an eligible, idle store")
    func offer() async throws {
        let rig = try Rig()
        await rig.start()
        #expect(!rig.app.claimIntroOffer(checked: true, idle: true))
        rig.app.isPro = false
        #expect(!rig.app.claimIntroOffer(checked: false, idle: true))
        #expect(!rig.app.claimIntroOffer(checked: true, idle: false))
        rig.app.hasShortcut = true
        #expect(!rig.app.claimIntroOffer(checked: true, idle: true))
        rig.app.hasShortcut = false
        #expect(rig.app.claimIntroOffer(checked: true, idle: true))
        #expect(!rig.app.claimIntroOffer(checked: true, idle: true))
        rig.app.finishWelcome()
        #expect(rig.app.place == .server)
        rig.app.replay()
        #expect(!rig.app.claimIntroOffer(checked: true, idle: true))
        let again = try Rig(after: rig)
        #expect(!again.app.showWelcome)
        #expect(again.defaults.bool(forKey: Keys.introOffer))
        await rig.remove()
    }

    @Test("the arc reflects real, nonempty wire deliveries", arguments: ["api/chat", "v1/chat/completions"])
    func stream(_ path: String) async throws {
        let engine = ScriptedEngine(["One ", "two ", "three"], pause: .milliseconds(40))
        let rig = try Rig(brains: ["smollm2-360m"], engine: engine)
        await rig.start()
        await rig.server.start()
        #expect(rig.server.traffic.flight.isStill)
        let response = try await rig.ask(path, ["model": "smollm2-360m", "messages": [["role":"user", "content":"Count"]], "stream": true])
        #expect(response.status == 200)
        #expect(response.text.contains("three"))
        await eventually("three deliveries") { rig.server.traffic.count == 3 }
        #expect(rig.server.traffic.request == rig.server.requests.first?.id)
        #expect(rig.server.traffic.model == "smollm2-360m")
        await eventually("clock parks after the last chunk") { rig.server.traffic.flight.isStill && rig.server.traffic.menuPosition == nil }
        await rig.server.clearRequests()
        #expect(rig.server.traffic.request == nil)
        await rig.remove()
    }

    @Test("flight direction and stopping time follow real spacing")
    func positions() throws {
        let now = Date(timeIntervalSince1970: 1000)
        let marks = [now, now.addingTimeInterval(0.1), now.addingTimeInterval(0.14)]
        let start = Flight.positions(at: now, received: now, sent: [])
        let next = Flight.positions(at: now.addingTimeInterval(0.18), received: now, sent: marks)
        #expect(start.incoming == 1)
        #expect(try #require(next.incoming) < 1)
        #expect(next.outgoing.count == 3)
        #expect(next.outgoing[0] > next.outgoing[1] && next.outgoing[1] > next.outgoing[2])
        #expect(Flight.positions(at: now.addingTimeInterval(1), received: now, sent: marks).isStill)
    }

    @Test("rotating the key retires any outstanding browser code")
    func replace() async throws {
        let rig = try Rig()
        await rig.start(); await rig.server.start(); await rig.server.newPairingCode()
        let before = try #require(await rig.server.server.pairing.snapshot().code)
        await rig.server.replaceKey()
        let old = try await rig.ask("pair", ["code": before], anonymous: true)
        #expect(old.status == 403)
        #expect(!old.text.contains(rig.server.configuration.apiKey))
        await rig.remove()
    }
}

private actor FictionalDay: DaySource {
    let row = DayReminder(id: "paper", title: "Order paper", due: .now)
    var done = false
    var reads = 0
    nonisolated func status(_ entity: PersonalDataEntity) -> PersonalDataAuthorization { .granted }
    func requestReadAccess(to entity: PersonalDataEntity) -> PersonalDataAuthorization { .granted }
    func dayEvents(in interval: DateInterval, limit: Int) -> PersonalDataLookup<DayEvent> { .rows([], truncated: false) }
    func dayReminders(limit: Int) -> PersonalDataLookup<DayReminder> { reads += 1; return .rows(done ? [] : [row], truncated: false) }
    func events(in interval: DateInterval, limit: Int) -> PersonalDataLookup<CalendarEventRow> { .rows([], truncated: false) }
    func reminders(in window: DateWindow, limit: Int) -> PersonalDataLookup<ReminderRow> { .rows([], truncated: false) }
    func completeReminder(_ reminder: DayReminder) -> WriteResult {
        guard row == reminder, !done else { return .failed }; done = true; return .written
    }
    func uncompleteReminder(identifier: String, matching reminder: DayReminder?) -> WriteResult {
        guard row == reminder, done else { return .failed }; done = false; return .written
    }
    func recentWrites(now: Date) -> [PersonalDataWrite] { [] }
    func undo(_ write: PersonalDataWrite) -> WriteResult { .failed }
}

@MainActor @Suite("The day and its routines") struct DesktopDayTests {
    @Test("an OS permission on its own does not enable a source, and confirmed ticks undo")
    func day() async throws {
        let source = FictionalDay()
        let rig = try Rig(brains: ["qwen3-1.7b"], day: source)
        await rig.start()
        let day = rig.app.day
        #expect(await source.reads == 0)
        await day.set(.reminders, on: true)
        #expect(day.connected == [.reminders])
        let row = try #require(day.reminders.first)
        await day.tick(row)
        #expect(day.reminders.isEmpty)
        let receipt = try #require(day.receipt)
        #expect(!receipt.canUndo(now: receipt.completedAt.addingTimeInterval(300)))
        await day.undoTick(receipt)
        #expect(day.reminders == [row])
        #expect(rig.brains.reminders)
        await day.set(.reminders, on: false)
        #expect(!rig.brains.reminders && day.reminders.isEmpty && !day.snapshot.hasAnythingConnected)
        await rig.remove()
    }

    @Test("free templates, paid creations, updates, history and Undo survive relaunch")
    func routineRules() async throws {
        let rig = try Rig()
        await rig.start()
        let list = rig.app.routines
        #expect(!list.needsPro(RoutineDraft(.morningBrief)))
        #expect(!list.needsPro(RoutineDraft(.overdueWatcher)))
        #expect(list.needsPro(RoutineDraft(.eveningWrapUp)))
        #expect(list.needsPro(RoutineDraft(.weeklyReview)))
        #expect(list.needsPro(RoutineDraft()))
        #expect(!(await list.save(RoutineDraft(.weeklyReview), isPro: false)))
        let first = RoutineDraft.date(from: .init(hour: 7, minute: 30))
        #expect(await list.setMorning(time: first, weekdays: true))
        let created = try #require(list.items.first)
        let new = RoutineDraft.date(from: .init(hour: 8, minute: 15))
        #expect(await list.setMorning(time: new, weekdays: false))
        #expect(list.items.count == 1)
        #expect(list.items.first?.id == created.id)
        #expect(list.items.first?.recurrence == .daily(at: .init(hour: 8, minute: 15)))
        var changed = RoutineDraft(created)
        changed.kind = .ask; changed.prompt = "Hello"
        #expect(list.needsPro(changed))
        await list.delete(created.id)
        #expect(list.items.isEmpty)
        await list.undoDelete()
        let again = try Rig(after: rig)
        await again.start()
        #expect(again.app.routines.items.map(\.id) == [created.id])
        await again.app.routines.delete(created.id)
        await list.load()
        #expect(list.items.isEmpty)
        await rig.remove()
    }

    @Test("an interrupted prompt stays due and the next run has no write authority")
    func cancelled() async throws {
        let engine = ScriptedEngine(["A ", "brief ", "answer"], pause: .milliseconds(110))
        let rig = try Rig(brains: ["qwen3-1.7b"], engine: engine)
        await rig.start()
        let list = rig.app.routines
        let now = Date()
        let task = ScheduledTask(title: "Read", body: .prompt("Summary?"), recurrence: .once(now.addingTimeInterval(-20)), createdAt: now.addingTimeInterval(-60))
        try await list.store.save(task)
        await list.load()
        let run = Task { await list.runDue() }
        await eventually("started") { list.isRunning }
        try await Task.sleep(for: .milliseconds(150))
        list.interrupt(); await run.value
        #expect(list.items.first?.dueness().isDue == true)
        await list.runDue()
        #expect(list.items.first?.dueness().isDue == false)
        #expect(list.items.first?.lastCompletedRun?.output?.sanitisedForPrompt() == "A brief answer")
        let asked = try #require(await engine.asked.last)
        #expect(!asked.origin.mayWritePersonalData)
        #expect(asked.modelWriteTurn == nil)
        await rig.remove()
    }

    @Test("clear removes drafts, unreadable transcripts and models; preferences and other files survive")
    func erase() async throws {
        let rig = try Rig(brains: ["smollm2-360m"])
        await rig.start()
        let key = rig.server.configuration.apiKey
        rig.chat.draft = "draft with a picture"
        rig.chat.attach(Data([2, 4, 5]))
        rig.chat.startNew()
        let bad = rig.folder.appendingPathComponent("Conversations/\(UUID().uuidString).json")
        let unrelated = rig.app.modelsDirectory.appendingPathComponent("unrelated.txt")
        try Data([1]).write(to: bad)
        try Data([2]).write(to: unrelated)
        #expect(await rig.app.routines.save(RoutineDraft(.overdueWatcher), isPro: false))
        #expect(await rig.app.eraseFiles())
        #expect(!FileManager.default.fileExists(atPath: bad.path))
        #expect(try Data(contentsOf: unrelated) == Data([2]))
        let next = try Rig(after: rig)
        await next.start()
        #expect(next.chat.summaries.isEmpty && next.brains.installed.isEmpty && next.app.routines.items.isEmpty)
        #expect(next.server.configuration.apiKey == key)
        await next.remove()
    }
}
