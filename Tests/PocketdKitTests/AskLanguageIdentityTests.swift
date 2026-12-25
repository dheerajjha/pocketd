import Foundation
import Testing
@testable import PocketdKit

/// Titles are translated and identities are not. Each of these joined two
/// things by the words on screen, and came apart the day the words changed.
@Suite("AskLanguage: identity never depends on translated words")
struct AskLanguageIdentityTests {
    private static let now = Date(timeIntervalSince1970: 1_798_200_000)

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    // MARK: - Routines

    private func saved(_ json: String) throws -> ScheduledTask {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(ScheduledTask.self, from: Data(json.utf8))
    }

    /// What 1.1.4 wrote: no `template`, and a title in English.
    private func stored(title: String, body: String) -> String {
        """
        {"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"\(title)","body":\(body),
         "recurrence":{"daily":{"at":{"hour":7,"minute":30}}},"isEnabled":true,"createdAt":"2026-12-01T06:00:00Z"}
        """
    }

    @Test("a routine saved in English is still its template, under the title it was saved with")
    func savedInEnglish() throws {
        for template in [RoutineTemplate.morningBrief, .eveningWrapUp, .weeklyReview, .overdueWatcher] {
            let body = String(decoding: try JSONEncoder().encode(template.body), as: UTF8.self)
            let task = try saved(stored(title: template.englishTitle, body: body))
            #expect(task.template == template)
            #expect(RoutineTemplate.matching(task) == template)
            // The stored title is what an older build would read.
            #expect(task.title == template.englishTitle)
        }
    }

    @Test("a name or a question somebody wrote stays exactly as they wrote it")
    func notTouched() throws {
        let brief = String(decoding: try JSONEncoder().encode(TaskBody.brief), as: UTF8.self)
        let mine = String(decoding: try JSONEncoder().encode(TaskBody.prompt("Was ist los?")), as: UTF8.self)
        for (title, body, template) in [
            ("Mein Morgen", brief, nil), ("MORNING BRIEF", brief, RoutineTemplate.morningBrief), ("Morning brief", mine, .morningBrief)
        ] as [(String, String, RoutineTemplate?)] {
            let task = try saved(stored(title: title, body: body))
            #expect(task.template == nil, "\(title)")
            #expect(task.title == title && task.displayTitle == title)
            // Still known by name, as before, so it is not offered twice.
            #expect(RoutineTemplate.matching(task) == template, "\(title)")
        }
    }

    @Test("a routine made in one language is the same routine in another", .needsCompiledCatalogs)
    func madeInGerman() throws {
        var made = RoutineTemplate.morningBrief.task(now: Self.now, calendar: Self.calendar)
        made = ScheduledTask(id: made.id, title: try ShippedLanguage.text("Morning brief", in: "de"), template: made.template,
                             body: made.body, recurrence: made.recurrence, createdAt: Self.now)
        let read = try JSONDecoder().decode(ScheduledTask.self, from: JSONEncoder().encode(made))
        #expect(read == made)
        #expect(RoutineTemplate.matching(read) == .morningBrief)
        // Read back in English, it is called what English calls it, on every
        // surface that names it.
        #expect(read.displayTitle == "Morning brief")
        #expect(BriefRoutine.headline(for: read) == "Your morning brief is ready.")
    }

    @Test("renaming a routine takes it out of its template; opening and saving it does not")
    func renaming() throws {
        var task = ScheduledTask(title: "Morgenbriefing", template: .morningBrief, body: .brief,
                                 recurrence: .daily(at: TimeOfDay(hour: 7, minute: 30)), createdAt: Self.now)
        var draft = RoutineDraft(task, now: Self.now, calendar: Self.calendar)
        #expect(draft.title == "Morning brief")
        draft.apply(to: &task, now: Self.now, calendar: Self.calendar)
        #expect(task.template == .morningBrief && task.title == "Morgenbriefing")
        draft.title = "Mein Morgen"
        draft.apply(to: &task, now: Self.now, calendar: Self.calendar)
        #expect(task.template == nil && task.displayTitle == "Mein Morgen")
        #expect(RoutineTemplate.matching(task) == nil)
        // The same through a new routine.
        var new = RoutineDraft(.eveningWrapUp, now: Self.now, calendar: Self.calendar)
        #expect(new.newTask(now: Self.now, calendar: Self.calendar).template == .eveningWrapUp)
        new.title = "Feierabend"
        #expect(new.newTask(now: Self.now, calendar: Self.calendar).template == nil)
    }

    @Test("a template a later build invents costs nobody their routine")
    func unknownTemplate() throws {
        let body = String(decoding: try JSONEncoder().encode(TaskBody.brief), as: UTF8.self)
        let task = try saved(stored(title: "Abend", body: body).replacingOccurrences(of: "\"title\"", with: "\"template\":\"moonPhase\",\"title\""))
        #expect(task.title == "Abend" && task.template == nil)
    }

    @Test("Weekly review keeps its English question on disk, however it is shown", .needsCompiledCatalogs, arguments: ShippedLanguage.codes)
    func weeklyReview(_ code: String) throws {
        let review = RoutineTemplate.weeklyReview.task(now: Self.now, calendar: Self.calendar)
        guard case .prompt(let question) = review.body else { Issue.record("no question"); return }
        #expect(question.hasPrefix("Look at the week ahead."))
        let shown = try ShippedLanguage.text(RoutineTemplate.shownWeeklyReview, in: code)
        #expect(RoutineTemplate.shownPrompt(for: question, review: shown) == shown)
        #expect(RoutineTemplate.storedPrompt(for: shown, review: shown) == question)
        #expect(RoutineTemplate.storedPrompt(for: shown + " Kurz.", review: shown) == shown + " Kurz.")
        #expect(RoutineTemplate.shownPrompt(for: "Was ist los?", review: shown) == "Was ist los?")
        #expect(RoutineDraft(review, now: Self.now, calendar: Self.calendar).work == review.body)
    }

    // MARK: - Cards

    private func card(_ tool: String, _ arguments: String, _ data: [String: any Sendable]) throws -> AnswerCard {
        try #require(AnswerCardCatalogue.standard.card(for: tool, arguments: arguments, data: data))
    }

    @Test("a card says what it is about beside what it is called")
    func subjects() throws {
        let events: [String: any Sendable] = ["events": [["title": "Yoga", "start": "Sat"] as [String: any Sendable]]]
        let tomorrow = try card("calendar", #"{"action":"list","range":"tomorrow"}"#, events)
        #expect(tomorrow.subject == "tomorrow" && tomorrow.wrote == nil)
        let read = try JSONDecoder().decode(AnswerCard.self, from: JSONEncoder().encode(tomorrow))
        #expect(read == tomorrow)
        #expect(try card("get_health_summary", #"{"focus":"sleep"}"#, ["text": "x"]).subject == "sleep")
    }

    @Test("the follow-up is chosen by the subject, whatever the heading says", arguments: [
        ("calendar", "today", "Heute", OfferedQuestion.ID.tomorrow), ("calendar", "tomorrow", "明日", .thisWeek),
        ("calendar", "this_week", "هذا الأسبوع", .nextWeek), ("reminders", "overdue", "अतिदेय", .dueToday),
        ("reminders", "all_open", "Offene Erinnerungen", .overdue), ("get_health_summary", "sleep", "Schlaf", .activityToday),
        ("get_health_summary", "activity", "Aktivität", .sleepLastNight),
    ])
    func followUps(_ tool: String, _ subject: String, _ heading: String, _ next: OfferedQuestion.ID) {
        let card = AnswerCard(source: tool, title: heading, sections: [.empty(.init(text: "–"))], subject: subject)
        #expect(OfferedQuestion.followUp(after: [card], lastQuestion: nil, now: Self.now)?.id == next)
    }

    @Test("a card from before subjects is known by its English heading")
    func olderCards() throws {
        let json = #"{"source":"reminders","title":"Due today","sections":[{"kind":"empty","body":{"text":"Nothing due today."}}]}"#
        let old = try JSONDecoder().decode(AnswerCard.self, from: Data(json.utf8))
        #expect(old.subject == nil && old.about == "today")
        #expect(OfferedQuestion.followUp(after: [old], lastQuestion: nil, now: Self.now)?.id == .dueTomorrow)
    }

    @Test("the chip never offers back the question just asked, in either language")
    func notAgain() {
        let card = AnswerCard(source: "calendar", title: "Heute", sections: [.empty(.init(text: "–"))], subject: "today")
        let asked = ChatMessage(role: .user, content: "Was steht morgen an?", english: "What's on tomorrow?")
        #expect(OfferedQuestion.followUp(after: [card], lastQuestion: asked, now: Self.now)?.id == .thisWeek)
        #expect(OfferedQuestion.followUp(after: [card], lastQuestion: .user("whats on tomorrow"), now: Self.now)?.id == .thisWeek)
        #expect(OfferedQuestion.followUp(after: [card], lastQuestion: .user("Was gibt's?"), now: Self.now)?.id == .tomorrow)
    }

    @Test("Undo finds its card behind any language's quotation marks")
    func undo() throws {
        let write = PersonalDataWrite(kind: .reminder, identifier: "x", title: "Milch kaufen", madeAt: Self.now)
        let german = try card("reminders", #"{"action":"create","title":"Milch kaufen"}"#,
                              ["text": "Erinnerung hinzugefügt: „Milch kaufen“, ohne Fälligkeitsdatum.", "created": true])
        #expect(german.wrote == "Milch kaufen")
        #expect(WriteUndo.offer(for: german, from: [write], now: Self.now) == write)
        // The words in a sentence are not enough: this card wrote something else,
        // and that one wrote nothing.
        let other = try card("reminders", #"{"action":"create","title":"Milch kaufen und Brot"}"#,
                             ["text": "Erinnerung: \"Milch kaufen\" und Brot", "created": true])
        #expect(WriteUndo.offer(for: other, from: [write], now: Self.now) == nil)
        let refused = try card("reminders", #"{"action":"create","title":"Milch kaufen"}"#, ["text": "Das geht nicht."])
        #expect(WriteUndo.offer(for: refused, from: [write], now: Self.now) == nil)
    }

    // MARK: - Words that are also values

    @Test("a stopped reply is known for one after the language changes")
    func stopped() {
        AppLanguage.$pretend.withValue("de") {
            #expect(ReplyMarker.markingStopped("Heute") == "Heute\n\nStopped.")
        }
        #expect(ReplyMarker.isMarkedStopped("Heute\n\nStopped."))
    }

    @Test("a failure is known by the sentence it carries and shown by another", .needsCompiledCatalogs, arguments: ShippedLanguage.codes)
    func failures(_ code: String) throws {
        for failure in SystemModelFailure.allCases where failure != .contextExceeded {
            #expect(SystemModelFailure.failure(for: failure.error)?.sentence == failure.sentence)
            #expect(failure.display == failure.sentence)
            #expect(try !ShippedLanguage.text(failure.display, in: code).isEmpty)
        }
        #expect(SystemModelFailure.failure(for: InferenceError.backend("ggml: out of memory")) == nil)
    }

    // MARK: - Put together outside English

    @Test("a count is one phrase from the catalogue, in each language's own forms", .needsCompiledCatalogs)
    func counts() throws {
        func bundle(_ code: String) throws -> Bundle {
            try #require(Bundle.pocketdKit.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:)))
        }
        func counted(_ number: Int, _ nouns: String, _ code: String) throws -> String? {
            Format.counted(number, key: "%lld " + nouns, in: try bundle(code), locale: Locale(identifier: code))
        }
        #expect(try counted(1, "events", "de") == "1 Termin")
        #expect(try counted(3, "events", "de") == "3 Termine")
        let polish = try [1, 2, 5].map { try #require(try counted($0, "reminders", "pl")).drop { !$0.isLetter } }
        #expect(Set(polish).count == 3, "\(polish)")
        #expect(try counted(4_120, "steps", "de") == "4.120 Schritte")
        #expect(try counted(2, "zebras", "de") == nil)
        #expect(Format.counted(2, "zebra") == "2 zebras")
    }

    private func answer(_ question: String, _ data: [String: any Sendable]) async throws -> (String, AnswerCard?) {
        let request = GenerationRequest(modelID: "", messages: [ChatMessage(role: .user, content: "…", english: question)], origin: .onDeviceChat)
        let (stream, sink) = AsyncStream<GenerationEvent>.makeStream()
        _ = try await DownloadedDayRead.answer(request, gate: .declaredCapable, callFor: { read in
            read.call(calendar: { _, _ in data }, reminders: { _, _ in data }, health: { focus, origin in
                await HealthSummary.payload(focus: focus, now: Self.now, calendar: Self.calendar, locale: Locale(identifier: "de_DE"),
                                            timeZone: Self.calendar.timeZone, origin: origin) { _, _ in Self.nights }
            })
        }, isAdmitted: { _ in true }, emit: { sink.yield($0) })
        sink.finish()
        var words = "", card: AnswerCard?
        for await event in stream {
            if case .token(let text) = event { words += text }
            if case .answerCard(let drawn) = event { card = drawn }
        }
        return (words, card)
    }

    /// Fourteen nights of seven hours, then one of six and a half.
    private static var nights: HealthReadout {
        HealthReadout(sleep: (0...14).compactMap { back in
            guard let day = calendar.date(byAdding: .day, value: -back, to: now),
                  let end = calendar.date(bySettingHour: 6, minute: 30, second: 0, of: day) else { return nil }
            return SleepInterval(start: end.addingTimeInterval(back == 0 ? -6.5 * 3600 : -7 * 3600), end: end, asleep: true)
        })
    }

    @Test("what the phone answers by itself is two parts that stand in any language")
    func phoneAnswers() async throws {
        let rows: [String: any Sendable] = ["events": [["title": "Yoga"], ["title": "Lunch"]] as [[String: any Sendable]]]
        let german = try await AppLanguage.$pretend.withValue("de") { try await answer("What's on tomorrow?", rows) }
        #expect(german.0 == "Tomorrow: 2 events.")
        let english = try await answer("What's on tomorrow?", rows)
        #expect(english.0 == "You have 2 events tomorrow.")
    }

    @Test("a night's sleep is drawn from its figures, and in English from its sentence as before")
    func sleepCard() async throws {
        let german = try await AppLanguage.$pretend.withValue("de") { try await answer("How did I sleep last night?", [:]) }
        let card = try #require(german.1)
        guard case .facts(let facts)? = card.sections.first, let row = facts.rows.first else { Issue.record("\(card)"); return }
        #expect(card.subject == "sleep")
        #expect(row.label == "Sleep" && row.accent == "6h 30m")
        #expect(row.value?.hasSuffix("usual 7h") == true, "\(row.value ?? "nil")")
        #expect(!card.transcript.contains(" on ") && !card.transcript.contains("under"), "\(card.transcript)")
        #expect(german.0.hasPrefix("Latest available: Sleep 6h 30m · "))
        let english = try await answer("How did I sleep last night?", [:])
        #expect(english.0.hasPrefix("Latest available: Sleep 6h 30m on "))
        #expect(try #require(english.1).transcript.contains("under your usual"))
    }

    @Test("a measurement for its owner has their separators and no English unit")
    func figures() {
        let german = Locale(identifier: "de_DE")
        #expect(HealthFormat.figure(12_345, metric: .steps, locale: german) == "12.345")
        #expect(HealthFormat.figure(72.4, metric: .body_mass, locale: german) == "72,4 kg")
        #expect(HealthFormat.figure(0.97, metric: .blood_oxygen, locale: german) == "97,0%")
        #expect(HealthFormat.figure(13.5, metric: .respiratory_rate, locale: german).hasSuffix("/min"))
        #expect(HealthFormat.value(12_345, metric: .steps, locale: german) == "12345")
    }

    @Test("a title may be one character where one character is a word")
    func shortTitles() {
        #expect(PersonalDataWrites.usableTitle("薬") == "薬")
        #expect(PersonalDataWrites.usableTitle("x") == nil)
    }
}
