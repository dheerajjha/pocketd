import Foundation
import Testing
@testable import PocketdKit

/// The catalogue translates sentences; these are the joints code puts between
/// them. Written in English, they gave a German phone "…, and du hast 6h 36m
/// geschlafen" on its lock screen and "für Sa. 26. Dez.." in its receipts.
@Suite("AskLanguage: what is put together from parts reads in the app's language")
struct AskLanguageSentenceTests {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    /// 25 December 2026, a Friday, at `hour` in Berlin.
    private static func at(_ hour: Double) -> Date {
        calendar.startOfDay(for: Date(timeIntervalSince1970: 1_798_200_000)).addingTimeInterval(hour * 3600)
    }

    @Test("a list ends in the language's own “and”, and in English as it always did")
    func lists() {
        #expect([[], ["A"], ["A", "B"], ["A", "B", "C"]].map(Format.list) == ["", "A", "A and B", "A, B and C"])
        for (code, expected) in [
            ("de", "A, B und C"), ("ja", "A、B、C"), ("hi", "A, B और C"), ("zh-Hans", "A、B和C"), ("tr", "A, B ve C")
        ] {
            #expect(AppLanguage.$pretend.withValue(code) { Format.list(["A", "B", "C"]) } == expected)
        }
        for code in ShippedLanguage.codes {
            let list = AppLanguage.$pretend.withValue(code) { Format.list(["1", "2", "3"]) }
            #expect(!list.contains("and") && list.filter(\.isNumber) == "123", "\(code): \(list)")
        }
    }

    @Test("three clauses are joined the way the catalogue joins two", .needsCompiledCatalogs, arguments: ShippedLanguage.codes)
    func clauses(_ code: String) throws {
        let pair = try ShippedLanguage.text("%@, and %@", in: code)
        let sentence = AppLanguage.$pretend.withValue(code) {
            BriefPrompt.sentence(from: ["1", "2", "3"]) { String(format: pair, $0, $1) }
        }.filter { $0 != "\u{200F}" }
        #expect(!sentence.contains("and") && sentence.filter(\.isNumber) == "123", "\(code): \(sentence)")
        if let expected = [
            "de": "1, 2, und 3.", "es": "1, 2 y 3.", "ja": "1。2。3。", "ko": "1. 2. 3.", "zh-Hans": "1，2，3。",
            "ar": "1، 2، و3.", "hi": "1, 2, और 3।", "th": "1 2 และ 3"
        ][code] {
            #expect(sentence == expected)
        }
    }

    @Test("English clauses read as they did")
    func englishClauses() {
        #expect(BriefPrompt.sentence(from: ["you slept"]) == "You slept.")
        #expect(BriefPrompt.sentence(from: ["one", "two"]) == "One, and two.")
        #expect(BriefPrompt.sentence(from: ["one", "two", "three"]) == "One, two, and three.")
    }

    @Test("a brief opens with the greeting the screen looks for", arguments: [
        ("en", "Good morning, Sam."), ("de", "Good morning, Sam."), ("ja", "Good morning、Sam。"),
        ("ar", "Good morning، Sam."), ("hi", "Good morning, Sam।"), ("th", "Good morning Sam")
    ])
    func greeting(_ code: String, _ expected: String) {
        AppLanguage.$pretend.withValue(code) {
            #expect(BriefPrompt.greeting(.morning, name: "Sam") == expected)
            #expect(!BriefPrompt.greeting(.morning, name: "Sam Jr.").contains(".."))
            let quiet = TodaySnapshot(generatedAt: Self.at(8), calendar: .connected)
            for name in ["Sam", nil] {
                let brief = BriefPrompt.fallback(snapshot: quiet, name: name, now: Self.at(8), calendar: Self.calendar)
                #expect(brief.hasPrefix(BriefPrompt.greeting(.morning, name: name)), "\(brief)")
            }
        }
    }

    @Test("a date that ends in a full stop does not bring a second one", arguments: [
        "de_DE", "fr_FR", "ru_RU", "da_DK", "pt_BR", "es_US", "en_US"
    ])
    func oneFullStop(_ identifier: String) {
        let locale = Locale(identifier: identifier), calendar = Self.calendar
        let timed = NewReminder(title: "Milch", due: Self.at(33), dueHasTime: true, repeats: nil)
        let dated = NewReminder(title: "Milch", due: Self.at(24), dueHasTime: false, repeats: nil)
        let yoga = BriefEvent(title: "Yoga", start: Self.at(13), end: Self.at(14))
        let running = BriefEvent(title: "Lunch", start: Self.at(12), end: Self.at(12.75)), tomorrow = BriefEvent(title: "Yoga", start: Self.at(33), end: Self.at(34))
        func day(_ events: [BriefEvent], due: [BriefReminder] = []) -> TodaySnapshot {
            TodaySnapshot(generatedAt: Self.at(12.5), calendar: .connected, reminders: .connected, events: events, dueToday: due)
        }
        func page(_ start: Double) -> String {
            let event = DayEvent(eventIdentifier: "1", title: "Yoga", start: Self.at(start), end: Self.at(start + 1))
            return DayAgenda.make(events: [event], availability: .connected, now: Self.at(12.5), calendar: calendar, locale: locale).summary
        }
        let milk = BriefReminder(title: "Milch", due: Self.at(18), dueHasTime: true)
        let list = ReminderAgenda.make(
            reminders: [DayReminder(id: "1", title: "Milch", due: Self.at(18), dueHasTime: true)],
            availability: .connected, now: Self.at(12.5), calendar: calendar, locale: locale
        )
        var sentences = [
            PersonalDataWrites.confirmation(for: dated, calendar: calendar, locale: locale),
            PersonalDataWrites.confirmation(for: timed, calendar: calendar, locale: locale),
            PersonalDataWrites.confirmation(for: timed, calendar: calendar, movedForward: true, locale: locale),
            page(13), page(33), list.summary,
            TodayVerdicts.due(day([], due: [milk]), now: Self.at(12.5), calendar: calendar, locale: locale).sentence
        ]
        for events in [[yoga], [running, yoga], [tomorrow], [running, tomorrow]] {
            sentences.append(BriefPrompt.fallback(snapshot: day(events), name: nil, now: Self.at(12.5), calendar: calendar, locale: locale))
        }
        for sentence in sentences {
            #expect(!sentence.contains("..") && sentence.hasSuffix("."), "\(sentence)")
        }
        #expect(Format.closed("Wait...") == "Wait..." && Format.closed("Done.") == "Done.")
    }

    @Test("an event's row has its time whole, as each country writes one", arguments: [
        ("ar_AE", "6:30م"), ("el_GR", "6:30μμ"), ("fi_FI", "18.30"), ("hi_IN", "शाम6:30|अ6:30"), ("ko_KR", "오후6:30"),
        ("ms_MY", "6:30PTG"), ("zh_TW", "下午6:30"), ("de_DE", "18:30"), ("en_US", "6:30PM")
    ])
    func eventTimes(_ identifier: String, _ expected: String) throws {
        let locale = Locale(identifier: identifier)
        func when(_ start: Double, _ end: Double, isAllDay: Bool = false) -> AnswerCard.Item.When? {
            .of(CalendarEventRow(title: "Yoga", start: Self.at(start), end: Self.at(end), isAllDay: isAllDay), calendar: Self.calendar, locale: locale)
        }
        // Spaces apart, which differ in kind between systems.
        let evening = try #require(when(18.5, 20))
        // Older systems write Hindi evenings as अ; either form is whole.
        #expect(expected.split(separator: "|").map(String.init).contains(evening.starts.filter { !$0.isWhitespace }))
        #expect(!evening.day.isEmpty && !evening.day.contains(evening.starts))
        #expect(evening.ends.map { !$0.contains(evening.day) } == true)
        // Midnight closes the evening; one o'clock is another day, and says so.
        #expect(when(22, 24)?.ends == Format.time(Self.at(24), calendar: Self.calendar, locale: locale))
        let overnight = try #require(when(22, 25)?.ends)
        #expect(overnight != Format.time(Self.at(25), calendar: Self.calendar, locale: locale), "\(overnight)")
        #expect(when(0, 24, isAllDay: true) == nil && when(9, 9)?.ends == nil)
    }

    @Test("those times reach the card and not the brain, and no English card")
    func eventTimesOutOfBand() async throws {
        let rows = [
            CalendarEventRow(title: "Yoga", start: Self.at(18.5), end: Self.at(20)),
            CalendarEventRow(title: "Holiday", start: Self.at(0), end: Self.at(24), isAllDay: true)
        ]
        func ask() async -> ToolResult.CardOutput {
            await ToolResult.withCard(from: PersonalDataToolNames.calendar, arguments: #"{"range":"today"}"#) {
                await PersonalDataTools.calendarPayload(range: .today, origin: .onDeviceChat) { _ in .rows(rows, truncated: false) }
            }
        }
        func items(_ card: AnswerCard?) -> [AnswerCard.Item] {
            card?.sections.compactMap { if case .list(let list) = $0 { list.items } else { nil } }.first ?? []
        }
        let english = await ask()
        let korean = await AppLanguage.$pretend.withValue("ko") { await ask() }
        #expect(items(korean.card).map { $0.when != nil } == [true, false])
        #expect(items(english.card).map { $0.when != nil } == [false, false])
        #expect(ToolResult.encode(korean.data) == ToolResult.encode(english.data))
        // Kept with the conversation; and a card from before has none.
        let saved = try JSONEncoder().encode(try #require(korean.card))
        #expect(items(try JSONDecoder().decode(AnswerCard.self, from: saved)) == items(korean.card))
        let old = try JSONDecoder().decode(AnswerCard.Item.self, from: Data(#"{"text":"Yoga","detail":"Sat, Dec 26 at 6:30 PM"}"#.utf8))
        #expect(old.when == nil)
    }

    @Test("the widget's first sentence ends where the language ends one")
    func widgetSentence() {
        #expect(WidgetBrief.firstSentence(of: "おはようございます、Sam。次は13:00のYogaです。") == "おはようございます、Sam。")
        #expect(WidgetBrief.firstSentence(of: "सुप्रभात, Sam। Yoga अगला है।") == "सुप्रभात, Sam।")
        #expect(WidgetBrief.firstSentence(of: "Good morning, Sam. Yoga is next.") == "Good morning, Sam.")
    }

    @Test("a Turkish i keeps its dot in capitals")
    func capitals() {
        #expect(AppLanguage.$pretend.withValue("tr") { BriefPrompt.capitalisingFirst("iki") } == "İki")
        #expect(AppLanguage.$pretend.withValue("tr") { TodayVerdicts.capitalisingFirst("iki") } == "İki")
        #expect(BriefPrompt.capitalisingFirst("in") == "In")
    }

    @Test("the minutes left are a phrase from the catalogue", .needsCompiledCatalogs, arguments: ShippedLanguage.codes)
    func minutes(_ code: String) throws {
        let folder = try #require(Bundle.pocketdKit.path(forResource: code, ofType: "lproj"))
        for number in [1, 5] {
            let phrase = Format.counted(number, key: "about %lld minutes", in: try #require(Bundle(path: folder)), locale: Locale(identifier: code))
            #expect(try #require(phrase, "\(code)").hasPrefix("about") == false, "\(phrase ?? "nil")")
        }
        #expect(AskNotice.gettingReady(minutesLeft: 1, questionWaiting: false).sentence == "Pocketd is getting ready — about 1 minute.")
    }

    /// The one that catches the next joint written in English: a list joined
    /// with "and", or a plural made with an "s", inside something translated.
    @Test("no line of code joins with an English word")
    func sourceScan() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let joint = /"(, | )(and|or) "/
        // Where English is what is meant: the list in English, and a line in Xcode's console.
        let english = ["Format+Words.swift", "DemoSeed.swift"]
        for folder in ["App/Sources", "App/Widgets", "Sources/PocketdKit"] {
            var scanned = 0
            let walker = FileManager.default.enumerator(at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil)
            while let url = walker?.nextObject() as? URL {
                guard url.pathExtension == "swift" else { continue }
                scanned += 1
                for (index, line) in try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\n").enumerated() {
                    guard !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") else { continue }
                    let place = "\(url.lastPathComponent):\(index + 1)"
                    #expect(!line.contains(joint) || english.contains(url.lastPathComponent), "\(place) joins with an English word")
                    #expect(!(line.contains("localized:") && line.contains(#"? "" : "s""#)), "\(place) makes an English plural")
                }
            }
            #expect(scanned > 3, "only \(scanned) Swift files under \(folder)")
        }
    }
}
