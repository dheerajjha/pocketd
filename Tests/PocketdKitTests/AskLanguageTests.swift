import Foundation
import Testing
@testable import PocketdKit

/// The languages Pocketd is in beside English, and the words it ships in them.
enum ShippedLanguage {
    static let codes = AppLanguage.names.keys.filter { $0 != "en" }.sorted()

    /// Whether the build compiled the String Catalogs. `swift build` before Swift 6.4 only copies them, so on
    /// older toolchains the package has no language but English. The app is built by Xcode, which compiles them.
    static let compiledIn = Bundle.pocketdKit.path(forResource: "de", ofType: "lproj") != nil

    /// A string as the built app says it in `code`.
    static func text(_ key: String, in code: String) throws -> String {
        let folder = try #require(Bundle.pocketdKit.path(forResource: code, ofType: "lproj"), "PocketdKit has no \(code)")
        let text = try #require(Bundle(path: folder)).localizedString(forKey: key, value: nil, table: nil)
        try #require(text != key || code == "en", "\(code) has no \"\(key)\"")
        return text
    }

    /// What a chip says in `code`, as the app would hand it over.
    static func offered(_ question: OfferedQuestion, in code: String) throws -> OfferedQuestion {
        let title = "Zürich 7"
        let words = question.id == .dueBefore
            ? String(format: try text("Anything due before %@?", in: code), title)
            : try text(question.text, in: code)
        return OfferedQuestion(
            question.id, words, english: question.text, prompt: question.prompt,
            stem: try question.stem.map { try text($0, in: code) }
        )
    }
}

extension Trait where Self == ConditionTrait {
    static var needsCompiledCatalogs: Self {
        .enabled(if: ShippedLanguage.compiledIn, "This toolchain copies String Catalogs instead of compiling them")
    }
}

@Suite("AskLanguage: every question Pocketd offers keeps its tool in every language")
struct AskLanguageOfferedTests {
    private static let everything: Set<CapabilityGroup> = [.calendar, .reminders, .health]
    /// 25 December 2026 is a Friday.
    private static let now = Date(timeIntervalSince1970: 1_798_200_000)

    private static func expected(_ id: OfferedQuestion.ID) -> SystemModelReads.Read? {
        switch id {
        case .today, .restOfToday: .calendar(.today)
        case .tomorrow, .restOfTomorrow: .calendar(.tomorrow)
        case .thisWeek: .calendar(.this_week)
        case .nextWeek: .calendar(.next_week)
        case .overdue: .reminders(.overdue)
        case .dueToday, .restDueToday, .dueBefore: .reminders(.today)
        case .dueTomorrow, .restDueTomorrow: .reminders(.tomorrow)
        case .dueThisWeek: .reminders(.this_week)
        case .sleep, .sleepLastNight, .sleepThisWeek, .sleepAgainstUsual: .health(.sleep)
        case .activityToday, .activityThisWeek: .health(.activity)
        case .remind: nil
        }
    }

    private static func request(_ text: String, _ reading: AskReading?) -> GenerationRequest {
        GenerationRequest(
            modelID: "", messages: [.system("Be brief."), ChatMessage(role: .user, content: text, english: reading?.english)],
            origin: .onDeviceChat, submittedQuestion: text, reading: reading
        )
    }

    @Test("a tapped chip reads what the English one read, for both kinds of brain", .needsCompiledCatalogs, arguments: ShippedLanguage.codes)
    func tapped(_ code: String) async throws {
        for question in OfferedQuestion.all where question.sends {
            let chip = try ShippedLanguage.offered(question, in: code)
            let reading = try #require(chip.reading, "\(code) \(chip.id): \(chip.text) went out as English")
            let read = try #require(Self.expected(chip.id))
            let request = Self.request(chip.text, reading)
            #expect(SystemModelReads.plan(for: request, enabled: Self.everything, now: Self.now) == [read], "\(code): \(chip.text)")
            // A downloaded brain is not asked at all: the phone answers.
            let (stream, sink) = AsyncStream<SystemModelReads.Read>.makeStream()
            let handled = try await DownloadedDayRead.answer(
                request, gate: .declaredCapable, callFor: { sink.yield($0); return nil }, isAdmitted: { _ in true }, emit: { _ in }
            )
            sink.finish()
            #expect(handled, "\(code): \(chip.text) was left to a downloaded brain")
            #expect(await stream.first { _ in true } == read)
            // And with the source switched off, the offer to turn it on,
            // wherever the English question got one.
            let off = ToolOffer.Enabled(calendar: false, reminders: false, health: false)
            if let offer = ToolOffer.decide(for: question.text, enabled: off) {
                #expect(ToolOffer.decide(for: chip.prompt, enabled: off) == offer, "\(chip.id)")
            }
        }
    }

    @Test("typed by hand, the same words reach the same tool", .needsCompiledCatalogs, arguments: ShippedLanguage.codes)
    func typed(_ code: String) throws {
        for question in OfferedQuestion.all where question.sends && question.id != .dueBefore {
            let text = try ShippedLanguage.offered(question, in: code).text
            let reading = AskReading.of(text, languages: [code], now: Self.now)
            let read = try #require(Self.expected(question.id))
            #expect(SystemModelReads.plan(for: Self.request(text, reading), enabled: Self.everything, now: Self.now) == [read], "\(code): \(text)")
        }
    }

    @Test("the start of a reminder, finished, is a reminder", .needsCompiledCatalogs, arguments: ShippedLanguage.codes)
    func stem(_ code: String) throws {
        let stem = try #require(ShippedLanguage.offered(.remind, in: code).stem)
        let reading = try #require(AskReading.of(stem + "Zürich 7000 XK", languages: [code]))
        #expect(reading.command == AskCommand(change: .addReminder, title: "Zürich 7000 XK"), "\(code): \(stem)")
    }

    @Test("English chips send what they say, and nothing beside it")
    func english() {
        for question in OfferedQuestion.all {
            #expect(question.reading == nil, "\(question.text)")
            guard question.sends else { continue }
            let request = Self.request(question.text, question.reading)
            // The English wording names no day, and reads every open reminder.
            let read = question.id == .dueBefore ? .reminders(.all_open) : Self.expected(question.id)
            #expect(SystemModelReads.plan(for: request, enabled: Self.everything, now: Self.now) == read.map { [$0] }, "\(question.text)")
        }
        #expect(OfferedQuestion.remind.stem == "Remind me to ")
        #expect(OfferedQuestion.remind.text == "Remind me to…")
        #expect(OfferedQuestion.examples.map(\.text) == ["What's on today?", "Anything overdue?", "Remind me to…"])
    }

    @Test("which question follows a routine, and which one Today asks")
    func chosen() {
        #expect(OfferedQuestion.after(.weeklyReview).id == .nextWeek)
        #expect(OfferedQuestion.after(.eveningWrapUp).id == .tomorrow)
        #expect(OfferedQuestion.after(.overdueWatcher).id == .overdue)
        #expect(OfferedQuestion.after(nil).id == .today)
        var snapshot = TodaySnapshot.empty
        #expect(OfferedQuestion.onToday(snapshot, now: Self.now) == nil)
        snapshot.health = .connected
        #expect(OfferedQuestion.onToday(snapshot, now: Self.now)?.id == .sleep)
    }
}

@Suite("AskLanguage: questions somebody types")
struct AskLanguageTypedTests {
    private static let everything: Set<CapabilityGroup> = [.calendar, .reminders, .health]
    private static let now = Date(timeIntervalSince1970: 1_798_200_000)

    struct Row: Sendable, CustomTestStringConvertible {
        var code: String, tomorrow: String, overdue: String, sleep: String, general: String
        var testDescription: String { code }
    }

    /// Written the way people type, not the way the app's own strings do.
    static let rows: [Row] = [
        .init(code: "ar", tomorrow: "ماذا لدي غدًا؟", overdue: "ما المهام المتأخرة؟", sleep: "كيف نمت الليلة الماضية؟", general: "لماذا ينام الناس؟"),
        .init(code: "ca", tomorrow: "Què tinc demà?", overdue: "Quines tasques estan fora de termini?", sleep: "Quant he dormit aquesta nit?", general: "Per què dormim?"),
        .init(code: "cs", tomorrow: "Co mám zítra?", overdue: "Které úkoly jsou po termínu?", sleep: "Jak jsem spal?", general: "Proč lidé spí?"),
        .init(code: "da", tomorrow: "Hvad har jeg i morgen?", overdue: "Hvilke opgaver er forsinkede?", sleep: "Hvordan har jeg sovet?", general: "Hvorfor sover mennesker?"),
        .init(code: "de", tomorrow: "Was habe ich morgen vor?", overdue: "Welche Aufgaben sind überfällig?", sleep: "Wie lange habe ich letzte Nacht geschlafen?", general: "Warum schlafen Menschen?"),
        .init(code: "el", tomorrow: "Τι έχω αύριο;", overdue: "Ποιες εργασίες είναι εκπρόθεσμες;", sleep: "Πόσο κοιμήθηκα χθες το βράδυ;", general: "Γιατί κοιμούνται οι άνθρωποι;"),
        .init(code: "es", tomorrow: "¿Qué tengo mañana?", overdue: "¿Qué tareas tengo vencidas?", sleep: "¿Cuánto dormí anoche?", general: "¿Por qué dormimos?"),
        .init(code: "fi", tomorrow: "Mitä minulla on huomenna?", overdue: "Mitkä tehtävät ovat myöhässä?", sleep: "Miten nukuin viime yönä?", general: "Miksi ihmiset nukkuvat?"),
        .init(code: "fr", tomorrow: "Qu'est-ce que j'ai demain ?", overdue: "Quelles tâches sont en retard ?", sleep: "Combien d'heures ai-je dormi ?", general: "Pourquoi dort-on ?"),
        .init(code: "he", tomorrow: "מה יש לי מחר?", overdue: "אילו משימות באיחור?", sleep: "כמה ישנתי הלילה?", general: "למה אנשים ישנים?"),
        .init(code: "hi", tomorrow: "कल मेरे पास क्या है?", overdue: "कौन से काम अतिदेय हैं?", sleep: "मैं कल रात कैसे सोया?", general: "लोग क्यों सोते हैं?"),
        .init(code: "hr", tomorrow: "Što imam sutra?", overdue: "Koji zadaci kasne?", sleep: "Kako sam spavao?", general: "Zašto ljudi spavaju?"),
        .init(code: "hu", tomorrow: "Mi lesz holnap a naptáramban?", overdue: "Mely feladatok késnek?", sleep: "Hogyan aludtam?", general: "Miért alszanak az emberek?"),
        .init(code: "id", tomorrow: "Apa yang saya punya besok?", overdue: "Tugas apa yang terlambat?", sleep: "Berapa lama saya tidur semalam?", general: "Mengapa manusia tidur?"),
        .init(code: "it", tomorrow: "Che cosa ho domani?", overdue: "Quali attività sono in ritardo?", sleep: "Quanto ho dormito stanotte?", general: "Perché si dorme?"),
        .init(code: "ja", tomorrow: "明日は何がある？", overdue: "期限が切れているタスクは？", sleep: "昨夜はどのくらい寝た？", general: "人はなぜ眠るの？"),
        .init(code: "ko", tomorrow: "내일 뭐 있어요?", overdue: "기한이 지난 할 일이 있어요?", sleep: "어젯밤에 얼마나 잤어요?", general: "사람은 왜 잠을 자나요?"),
        .init(code: "ms", tomorrow: "Apa yang saya ada esok?", overdue: "Tugas apa yang lewat?", sleep: "Berapa lama saya tidur semalam?", general: "Mengapa manusia tidur?"),
        .init(code: "nb", tomorrow: "Hva har jeg i morgen?", overdue: "Hvilke oppgaver er på overtid?", sleep: "Hvordan sov jeg?", general: "Hvorfor sover mennesker?"),
        .init(code: "nl", tomorrow: "Wat heb ik morgen?", overdue: "Welke taken zijn te laat?", sleep: "Hoe heb ik geslapen?", general: "Waarom slapen mensen?"),
        .init(code: "pl", tomorrow: "Co mam jutro?", overdue: "Które zadania są zaległe?", sleep: "Ile spałem tej nocy?", general: "Dlaczego ludzie śpią?"),
        .init(code: "pt-BR", tomorrow: "O que eu tenho amanhã?", overdue: "Quais tarefas estão atrasadas?", sleep: "Quanto eu dormi esta noite?", general: "Por que as pessoas dormem?"),
        .init(code: "pt-PT", tomorrow: "O que tenho amanhã?", overdue: "Que tarefas estão em atraso?", sleep: "Quanto dormi esta noite?", general: "Porque é que as pessoas dormem?"),
        .init(code: "ro", tomorrow: "Ce am mâine?", overdue: "Ce sarcini sunt restante?", sleep: "Cât am dormit azi-noapte?", general: "De ce dorm oamenii?"),
        .init(code: "ru", tomorrow: "Что у меня завтра?", overdue: "Какие задачи просрочены?", sleep: "Как я спал?", general: "Почему люди спят?"),
        .init(code: "sk", tomorrow: "Čo mám zajtra?", overdue: "Ktoré úlohy sú po termíne?", sleep: "Ako som spal?", general: "Prečo ľudia spia?"),
        .init(code: "sv", tomorrow: "Vad har jag imorgon?", overdue: "Vilka uppgifter är försenade?", sleep: "Hur sov jag?", general: "Varför sover människor?"),
        .init(code: "th", tomorrow: "พรุ่งนี้ฉันมีอะไรบ้าง", overdue: "งานไหนเลยกำหนดแล้ว", sleep: "เมื่อคืนฉันนอนหลับเป็นอย่างไร", general: "ทำไมคนเราต้องนอน"),
        .init(code: "tr", tomorrow: "Yarın neyim var?", overdue: "Hangi görevlerim gecikti?", sleep: "Dün gece nasıl uyudum?", general: "İnsanlar neden uyur?"),
        .init(code: "uk", tomorrow: "Що в мене завтра?", overdue: "Які завдання прострочені?", sleep: "Як я спав?", general: "Чому люди сплять?"),
        .init(code: "vi", tomorrow: "Ngày mai tôi có gì?", overdue: "Việc nào đã quá hạn?", sleep: "Đêm qua tôi ngủ thế nào?", general: "Tại sao con người ngủ?"),
        .init(code: "zh-Hans", tomorrow: "我明天有什么安排？", overdue: "哪些任务已经逾期？", sleep: "我昨晚睡得怎么样？", general: "人为什么要睡觉？"),
        .init(code: "zh-Hant", tomorrow: "我明天有什麼行程？", overdue: "哪些任務已經逾期？", sleep: "我昨晚睡得怎麼樣？", general: "人為什麼要睡覺？"),
    ]

    private func plan(_ text: String, _ code: String) -> [SystemModelReads.Read]? {
        let english = AskReading.of(text, languages: [code], now: Self.now)?.english
        let request = GenerationRequest(modelID: "", messages: [ChatMessage(role: .user, content: text, english: english)], origin: .onDeviceChat)
        return SystemModelReads.plan(for: request, enabled: Self.everything, now: Self.now)
    }

    @Test("a day, what is late, a night's sleep — and a question about people", arguments: rows)
    func inEveryLanguage(_ row: Row) {
        #expect(plan(row.tomorrow, row.code) == [.calendar(.tomorrow)], "\(row.tomorrow)")
        #expect(plan(row.overdue, row.code) == [.reminders(.overdue)], "\(row.overdue)")
        #expect(plan(row.sleep, row.code) == [.health(.sleep)], "\(row.sleep)")
        #expect(plan(row.general, row.code) == nil, "\(row.general)")
    }

    @Test("the table has a row for every language there are words for")
    func everyLanguage() {
        #expect(Self.rows.map(\.code) == ShippedLanguage.codes)
        #expect(AskLexicon.source.keys.sorted() == ShippedLanguage.codes)
        #expect(AskLexicon.of("en") == nil)
    }

    @Test("more ways of asking, in four languages with four alphabets", arguments: [
        ("de", "Wann ist mein erster Termin morgen?", [.calendar(.tomorrow)]),
        ("de", "Habe ich am Montag etwas vor?", [.calendar(.next_week)]),
        ("de", "Und morgen?", [.calendar(.tomorrow)]),
        ("de", "Zeig mir meine Erinnerungen", [.reminders(.all_open)]),
        ("de", "Wie ist mein Ruhepuls?", [.health(.heart)]),
        ("de", "Wie viele Schritte bin ich heute gelaufen?", [.health(.activity)]),
        ("ja", "今週の予定を教えて", [.calendar(.this_week)]),
        ("ja", "来週は忙しい？", [.calendar(.next_week)]),
        ("ja", "明日は？", [.calendar(.tomorrow)]),
        ("ja", "今日が期限のリマインダーは？", [.reminders(.today)]),
        ("ja", "昨日は何歩歩いた？", [.health(.activity)]),
        ("ja", "私の体重は？", [.health(.body)]),
        ("ar", "متى أول اجتماع لي غدًا؟", [.calendar(.tomorrow)]),
        ("ar", "ماذا لدي هذا الأسبوع؟", [.calendar(.this_week)]),
        ("ar", "وغدًا؟", [.calendar(.tomorrow)]),
        ("ar", "هل لدي تذكيرات اليوم؟", [.reminders(.today)]),
        ("ar", "كم خطوة مشيت اليوم؟", [.health(.activity)]),
        ("ar", "ما معدل ضربات قلبي؟", [.health(.heart)]),
        ("hi", "इस हफ़्ते मेरी कौन सी मीटिंग हैं?", [.calendar(.this_week)]),
        ("hi", "क्या मैं कल व्यस्त हूँ?", [.calendar(.tomorrow)]),
        ("hi", "मेरे रिमाइंडर दिखाएँ", [.reminders(.all_open)]),
        ("hi", "आज मैं कितने कदम चला?", [.health(.activity)]),
        ("hi", "मेरा वज़न कितना है?", [.health(.body)]),
    ] as [(String, String, [SystemModelReads.Read])])
    func moreWays(_ code: String, _ text: String, _ reads: [SystemModelReads.Read]) {
        #expect(plan(text, code) == reads, "\(text)")
    }

    @Test("a question about anything else gets no tools, however like one of these it looks", arguments: [
        ("de", "Wie viel Schlaf braucht ein Kind?"), ("de", "Schreib eine Geschichte über ein Treffen"), ("de", "Wie wird das Wetter morgen?"),
        ("de", "Kannst du dich an unser Gespräch erinnern?"), ("de", "Was bedeutet abhaken?"), ("de", "Wie plane ich ein gutes Treffen?"),
        ("ja", "健康的な心拍数は？"), ("ja", "カレンダーの歴史を説明して"), ("ja", "明日の天気は？"), ("ja", "この文を完了して"),
        ("ar", "كم ساعة نوم يحتاج الطفل؟"), ("ar", "اكتب قصة عن اجتماع"), ("ar", "كيف سيكون الطقس غدًا؟"), ("ar", "أكمل الجملة التالية"),
        ("hi", "एक बच्चे को कितनी नींद चाहिए?"), ("hi", "मीटिंग के बारे में एक कहानी लिखो"), ("hi", "कल मौसम कैसा रहेगा?"), ("hi", "इस वाक्य को पूरा करें"),
        // Read as English these were: "i" is the asker and "me" is "me".
        ("sv", "Vad är huvudstaden i Frankrike?"), ("fr", "Ça me fait rire, pourquoi ?"), ("ko", "로마 제국에 대해 뭔가 알려줘."),
        ("es", "¿Qué marca de coche es la mejor?"), ("zh-Hans", "完成这个故事"),
    ])
    func anythingElse(_ code: String, _ text: String) throws {
        let reading = try #require(AskReading.of(text, languages: [code], now: Self.now))
        #expect(reading == AskReading(english: ""), "\(text): \(reading)")
        let request = GenerationRequest(
            modelID: "", messages: [ChatMessage(role: .user, content: text, english: reading.english)],
            origin: .onDeviceChat, submittedQuestion: text, reading: reading
        )
        #expect(SystemModelPlan.armedTools(for: request, enabled: Self.everything).isEmpty)
        #expect(SystemModelReads.plan(for: request, enabled: Self.everything) == nil)
        #expect(PhoneChange.answer(request, enabled: Self.everything) { _ in [:] } == nil)
        // Apple's model is told it looked nothing up, so that it does not
        // answer a question this missed with a day it invented.
        let told = try SystemModelPlan.make(for: request, enabled: Self.everything).instructions
        #expect(told.contains(SystemModelPlan.unseenRule))
    }

    @Test("a downloaded brain is not left to look up a question in another language, however it is put", arguments: [
        ("de", "Wann ist mein erster Termin morgen?", true), ("ja", "明日の最初の会議は何時？", true), ("ar", "متى أول اجتماع لي غدًا؟", true),
        ("hi", "कल मेरी पहली मीटिंग कब है?", true), ("de", "Erinnere mich daran, Milch zu kaufen", false), ("de", "Wie wird das Wetter morgen?", false),
        ("en", "When is my first meeting tomorrow?", false),
    ])
    func downloaded(_ code: String, _ text: String, _ isAnswered: Bool) async throws {
        let request = GenerationRequest(
            modelID: "", messages: [ChatMessage(role: .user, content: text, english: AskReading.of(text, languages: [code])?.english)], origin: .onDeviceChat
        )
        let handled = try await DownloadedDayRead.answer(
            request, gate: .declaredCapable, callFor: { _ in nil }, isAdmitted: { _ in true }, emit: { _ in }
        )
        #expect(handled == isAnswered, "\(text)")
    }

    @Test("English on an English phone is never read at all, and in the German app it is still English")
    func english() throws {
        for text in ["What's on tomorrow?", "Remind me to buy milk", "Write a story about a meeting", "And tomorrow?"] {
            #expect(AskReading.of(text, languages: ["en"]) == nil)
            #expect(AskReading.of(text, languages: ["de", "en"]) == nil, "\(text)")
        }
        // An English phone whose owner also reads Spanish: both, each as itself.
        #expect(AskReading.of("Send me the agenda", languages: ["en", "es"]) == nil)
        #expect(AskReading.of("¿Qué tengo mañana?", languages: ["en", "es"])?.english == "What's on tomorrow?")
        #expect(AskReading.of("Send me the agenda", languages: ["es"]) != nil, "the first of these proves nothing")
        let request = GenerationRequest(modelID: "", messages: [.user("Write a poem")], origin: .onDeviceChat, submittedQuestion: "Write a poem")
        #expect(try !SystemModelPlan.make(for: request, enabled: Self.everything).instructions.contains(SystemModelPlan.unseenRule))
    }

    @Test("the languages a question may be in: the app's, then the phone's")
    func identifiers() {
        #expect(AppLanguage.code(for: "de-AT") == "de")
        #expect(AppLanguage.code(for: "zh-HK") == "zh-Hant")
        #expect(AppLanguage.code(for: "zh-CN") == "zh-Hans")
        #expect(AppLanguage.code(for: "pt-AO") == "pt-PT")
        #expect(AppLanguage.code(for: "pt") == "pt-BR")
        #expect(AppLanguage.code(for: "nn-NO") == "nb")
        #expect(AppLanguage.code(for: "cy-GB") == nil)
        AppLanguage.$pretend.withValue("ja") {
            #expect(AppLanguage.spoken.first == "ja")
            #expect(!AppLanguage.isEnglish)
        }
    }

    @Test("the brain is told which language to answer in, and an English one is told nothing new")
    func replyLine() {
        let messages: [ChatMessage] = [.system("Today is Friday."), .user("Was steht an?")]
        #expect(AppLanguage.askingForReply(in: "en", messages) == messages)
        let german = AppLanguage.askingForReply(in: "de", messages)
        #expect(german[0].content == "Today is Friday.\n\nAnswer in German (Deutsch), unless the question asks for another language.")
        #expect(german[1] == messages[1])
        #expect(AppLanguage.askingForReply(in: "ja", [.user("明日は？")]).first?.role == .system)
        #expect(ShippedLanguage.codes.allSatisfy { AppLanguage.replyLine($0) != nil })
        // It is an instruction like the others: read back, it is taken out.
        #expect(PromptEcho(messages: german).clean("Answer in German (Deutsch), unless the question asks for another language.").text.isEmpty)
    }

    @Test("the English travels with the question, on disk too, and a message without one says nothing")
    func stored() throws {
        let asked = ChatMessage(role: .user, content: "Was steht morgen an?", english: "What's on tomorrow?")
        let read = try JSONDecoder().decode(ChatMessage.self, from: JSONEncoder().encode(asked))
        #expect(read.routed == "What's on tomorrow?")
        #expect(read == asked)
        let plain = try JSONEncoder().encode(ChatMessage.user("What's on?"))
        #expect(!String(decoding: plain, as: UTF8.self).contains("english"))
        #expect(ChatMessage.user("What's on?").routed == "What's on?")
    }
}
