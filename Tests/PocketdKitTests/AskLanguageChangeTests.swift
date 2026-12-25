import Foundation
import Testing
@testable import PocketdKit

@Suite("AskLanguage: changes asked for in another language")
struct AskLanguageChangeTests {
    private actor Store {
        var events: [NewEvent] = [], reminders: [NewReminder] = [], completed: [String] = []
        let open: [ReminderRow]
        init(open: [String] = []) { self.open = open.map { ReminderRow(title: $0, identifier: $0) } }
        func save(_ event: NewEvent) -> WriteResult { events.append(event); return .written }
        func save(_ reminder: NewReminder) -> WriteResult { reminders.append(reminder); return .written }
        func complete(_ row: ReminderRow) -> WriteResult { completed.append(row.identifier ?? ""); return .written }
        var untouched: Bool { events.isEmpty && reminders.isEmpty && completed.isEmpty }
    }

    /// One Ask turn, from the words to the conversation, with only EventKit
    /// replaced: what `PhoneBrain.generate` does.
    private func ask(
        _ text: String, in code: String, store: Store, enabled: Set<CapabilityGroup> = [.calendar, .reminders, .health]
    ) async throws -> (words: String, cards: [AnswerCard], tools: [String])? {
        let reading = AskReading.of(text, languages: [code])
        let request = GenerationRequest(
            modelID: "", messages: [ChatMessage(role: .user, content: text, english: reading?.english)],
            origin: .onDeviceChat, submittedQuestion: text, reading: reading
        )
        guard let change = PhoneChange.answer(request, enabled: enabled, body: { command in
            switch command.change {
            case .addEvent:
                await ModelPersonalDataWrites.createEvent(title: command.title, start: command.when, durationMinutes: nil,
                                                          origin: ToolContext.origin, write: { await store.save($0) })
            case .addReminder:
                await ModelPersonalDataWrites.createReminder(title: command.title, when: command.when, origin: ToolContext.origin,
                                                             existing: { .rows(store.open, truncated: false) }, write: { await store.save($0) })
            case .tickOff:
                await ModelPersonalDataWrites.completeReminder(title: command.title, when: nil, origin: ToolContext.origin,
                                                               existing: { .rows(store.open, truncated: false) }, complete: { await store.complete($0) })
            }
        }) else { return nil }
        let turn = try #require(request.modelWriteTurn)
        var words = "", cards: [AnswerCard] = [], tools: [String] = [], endings = 0
        for try await event in turn.reporting(change) {
            switch event {
            case .token(let text): words += text
            case .answerCard(let card): cards.append(card)
            case .toolCallStarted(let name): tools.append(name)
            case .finished: endings += 1
            }
        }
        #expect(endings == 1)
        return (words, cards, tools)
    }

    struct Command: Sendable, CustomTestStringConvertible {
        var code: String, text: String, title: String, when: String?
        init(_ code: String, _ text: String, _ title: String, _ when: String? = "tomorrow at 9:00") {
            (self.code, self.text, self.title, self.when) = (code, text, title, when)
        }
        var testDescription: String { "\(code): \(text)" }
    }

    @Test("\"remind me tomorrow at nine to call Mom\", in every language", arguments: [
        .init("ar", "ذكّرني أن أتصل بأمي غدًا الساعة 9:00", "أتصل بأمي"),
        .init("ca", "Recorda'm de trucar a la mare demà a les 9:00", "trucar a la mare"),
        .init("cs", "Připomeň mi zítra v 9:00, abych zavolal mámě", "zavolal mámě"),
        .init("da", "Mind mig om at ringe til mor i morgen kl. 9:00", "ringe til mor"),
        .init("de", "Erinnere mich morgen um 9:00 Uhr daran, Mama anzurufen", "Mama anzurufen"),
        .init("el", "Υπενθύμισέ μου να πάρω τη μαμά αύριο στις 9:00", "πάρω τη μαμά"),
        .init("es", "Recuérdame llamar a mamá mañana a las 9:00", "llamar a mamá"),
        .init("fi", "Muistuta minua soittamaan äidille huomenna klo 9:00", "soittamaan äidille"),
        .init("fr", "Rappelle-moi d’appeler maman demain à 9 h", "appeler maman"),
        .init("he", "תזכיר לי להתקשר לאמא מחר ב-9:00", "להתקשר לאמא"),
        .init("hi", "मुझे कल सुबह 9 बजे माँ को फ़ोन करने की याद दिलाएँ", "माँ को फ़ोन करने", "tomorrow at 9am"),
        .init("hr", "Podsjeti me da nazovem mamu sutra u 9:00", "nazovem mamu"),
        .init("hu", "Emlékeztess holnap 9:00-kor, hogy hívjam fel anyát", "hívjam fel anyát"),
        .init("id", "Ingatkan saya untuk menelepon Ibu besok pukul 9.00", "menelepon Ibu"),
        .init("it", "Ricordami di chiamare mamma domani alle 9:00", "chiamare mamma"),
        .init("ja", "明日の午前9時に母に電話することをリマインドして", "母に電話する", "tomorrow at 9am"),
        .init("ko", "내일 9시에 엄마에게 전화하라고 알려줘", "엄마에게 전화하라고", "tomorrow at 9"),
        .init("ms", "Ingatkan saya untuk menelefon Ibu esok pukul 9:00", "menelefon Ibu"),
        .init("nb", "Minn meg på å ringe mamma i morgen kl. 9:00", "ringe mamma"),
        .init("nl", "Herinner me eraan om morgen om 9:00 mama te bellen", "mama te bellen"),
        .init("pl", "Przypomnij mi, żebym zadzwonił do mamy jutro o 9:00", "zadzwonił do mamy"),
        .init("pt-BR", "Me lembre de ligar para a mamãe amanhã às 9:00", "ligar para a mamãe"),
        .init("pt-PT", "Lembre-me de ligar à mãe amanhã às 9:00", "ligar à mãe"),
        .init("ro", "Amintește-mi să o sun pe mama mâine la 9:00", "o sun pe mama"),
        .init("ru", "Напомни мне завтра в 9:00 позвонить маме", "позвонить маме"),
        .init("sk", "Pripomeň mi zajtra o 9:00 zavolať mame", "zavolať mame"),
        .init("sv", "Påminn mig om att ringa mamma imorgon kl. 9:00", "ringa mamma"),
        .init("th", "เตือนฉันให้โทรหาแม่พรุ่งนี้เวลา 9:00", "โทรหาแม่"),
        .init("tr", "Bana yarın saat 9:00'da annemi aramayı hatırlat", "annemi aramayı"),
        .init("uk", "Нагадай мені завтра о 9:00 зателефонувати мамі", "зателефонувати мамі"),
        .init("vi", "Nhắc tôi gọi cho mẹ lúc 9:00 ngày mai", "gọi cho mẹ"),
        .init("zh-Hans", "明天上午9点提醒我给妈妈打电话", "给妈妈打电话", "tomorrow at 9am"),
        .init("zh-Hant", "明天上午9點提醒我打電話給媽媽", "打電話給媽媽", "tomorrow at 9am"),
    ] as [Command])
    func inEveryLanguage(_ command: Command) async throws {
        let reading = try #require(AskReading.of(command.text, languages: [command.code]))
        #expect(reading.command == AskCommand(change: .addReminder, title: command.title, when: command.when))
        let store = Store()
        let answer = try #require(try await ask(command.text, in: command.code, store: store))
        let saved = try #require(await store.reminders.first)
        #expect(await store.reminders.count == 1)
        #expect(saved.title == command.title)
        let due = try #require(saved.due), calendar = Calendar.current
        #expect(saved.dueHasTime && calendar.isDateInTomorrow(due) && calendar.component(.hour, from: due) == 9)
        // The receipt is the answer, on a card that can be undone.
        #expect(answer.tools == [PersonalDataToolNames.reminders])
        #expect(answer.words == answer.cards.first?.lede)
        #expect(answer.cards.first?.wrote == command.title)
    }

    @Test("times and forms, as people write and as dictation writes them", arguments: [
        .init("de", "Erinnere mich in zwei Stunden daran, den Ofen zu prüfen", "den Ofen zu prüfen", "in 2 hours"),
        .init("de", "Erinnere mich jeden Montag um 8 Uhr daran, den Müll rauszubringen", "den Müll rauszubringen", "every Monday at 8:00"),
        .init("de", "Erinnere mich in einer halben Stunde an die Wäsche", "die Wäsche", "in 30 minutes"),
        .init("de", "Erinnere mich morgen um sieben daran, Mama anzurufen", "Mama anzurufen", "tomorrow at 7"),
        .init("ja", "2時間後に薬を飲むことをリマインドして", "薬を飲む", "in 2 hours"),
        .init("ja", "毎日午後8時に薬を飲むことをリマインドして", "薬を飲む", "every day at 8pm"),
        .init("ar", "ذكرني بعد ساعتين أن أشرب الماء", "أشرب الماء", "in 2 hours"),
        .init("ar", "ذكرني كل يوم الساعة 7 مساءً أن أتناول الدواء", "أتناول الدواء", "every day at 7pm"),
        .init("hi", "मुझे दो घंटे बाद पानी पीने की याद दिलाएँ", "पानी पीने", "in 2 hours"),
        .init("hi", "मुझे याद दिलाएँ कि दूध खरीदना है", "दूध खरीदना है", nil),
        .init("pl", "Przypomnij mi jutro o siódmej zadzwonić do mamy", "zadzwonić do mamy", "tomorrow at 7"),
        .init("zh-Hans", "提醒我明天早上七点半起床", "起床", "tomorrow at 7:30 am"),
        .init("es", "Recuérdame llamar a mamá mañana a las siete de la tarde", "llamar a mamá", "tomorrow at 7pm"),
        .init("sv", "Påminn mig om två timmar om att dricka vatten", "dricka vatten", "in 2 hours"),
    ] as [Command])
    func times(_ command: Command) {
        #expect(AskReading.of(command.text, languages: [command.code])?.command
            == AskCommand(change: .addReminder, title: command.title, when: command.when))
    }

    @Test("events and ticks, in the words Pocketd teaches", arguments: ["de", "ja", "ar", "hi"])
    func eventsAndTicks(_ code: String) async throws {
        let (event, title, tick, open): (String, String, String, String) = switch code {
        case "de": ("Füge Mittagessen mit Sam morgen um 13 Uhr zu meinem Kalender hinzu", "Mittagessen mit Sam", "Hake Milch kaufen ab", "Milch kaufen")
        case "ja": ("明日の午後1時に歯医者をカレンダーに追加して", "歯医者", "牛乳を買うを完了にして", "牛乳を買う")
        case "ar": ("أضف غداء مع سام إلى تقويمي غدًا في الساعة 13:00", "غداء مع سام", "أكمل شراء الحليب", "شراء الحليب")
        default: ("मेरे कैलेंडर में कल दोपहर 1 बजे सैम के साथ लंच जोड़ें", "सैम के साथ लंच", "दूध खरीदें पूरा करें", "दूध खरीदें")
        }
        let store = Store(open: [open, "Something else"])
        _ = try await ask(event, in: code, store: store)
        let added = try #require(await store.events.first)
        #expect(added.title == title)
        #expect(Calendar.current.isDateInTomorrow(added.start) && Calendar.current.component(.hour, from: added.start) == 13)
        #expect(added.end.timeIntervalSince(added.start) == 3600)
        _ = try await ask(tick, in: code, store: store)
        #expect(await store.completed == [open])
    }

    @Test("what was not read whole changes nothing and says how to ask", arguments: [
        ("de", "Erinnere mich am 26. Dezember um 10 Uhr daran, Oma anzurufen"),
        ("de", "Erinnere mich nächsten Montag daran, die Miete zu zahlen"),
        ("de", "Erinnere mich in ein paar Stunden daran, zu trinken"),
        ("de", "Erinnere mich morgen oder am Freitag um 9 Uhr daran, Mama anzurufen"),
        ("de", "Erinnere mich daran, Milch zu kaufen, wenn es regnet"),
        ("ja", "来週の月曜日に家賃を払うことをリマインドして"),
        ("ar", "ذكرني يوم 26 ديسمبر الساعة 10 أن أتصل بجدتي"),
        ("hi", "मुझे अगले सोमवार किराया देने की याद दिलाएँ"),
        ("es", "Recuérdame el próximo lunes pagar el alquiler"),
        ("zh-Hans", "提醒我下周一交房租"),
        // "Remind me about", with no time: a task or a question, and a guess at
        // which would file the plot of Hamlet.
        ("de", "Erinnere mich an die Handlung von Hamlet"), ("ar", "ذكرني بشراء الحليب"), ("hi", "मुझे हैमलेट की कहानी याद दिलाओ"),
        ("de", "Kannst du mich daran erinnern, den Zahnarzt anzurufen?"), ("hi", "क्या आप मुझे कल दूध खरीदने की याद दिला सकते हैं?"),
    ])
    func unread(_ code: String, _ text: String) async throws {
        let store = Store()
        let answer = try #require(try await ask(text, in: code, store: store), "\(text) was left to a brain")
        #expect(answer.words == ModelWriteTurn.refusal(for: .addReminder), "\(text)")
        #expect(answer.tools.isEmpty && answer.cards.isEmpty)
        #expect(await store.untouched)
    }

    @Test("a question that opens like a command is a question", arguments: [
        ("de", "Erinnere mich, wer Hamlet geschrieben hat"), ("de", "Wie füge ich einen Termin hinzu?"),
        ("de", "Übersetze „Erinnere mich daran, Milch zu kaufen“ ins Englische"),
        ("fr", "Rappelle-moi le théorème de Pythagore"), ("fr", "Rappelle-moi qui a écrit Hamlet"),
        ("es", "Completa la frase: el perro corre"), ("ko", "내일 일정 알려줘"), ("ja", "量子物理学をわかるように教えて"),
        ("ar", "ذكرني من كتب هاملت"), ("hi", "मुझे याद दिलाएँ कि हैमलेट किसने लिखा"), ("de", "Wie erstelle ich eine Erinnerung auf dem iPhone?"),
        ("sv", "Kom ihåg att jag är vegetarian"), ("zh-Hans", "完成这个故事"),
    ])
    func recall(_ code: String, _ text: String) async throws {
        let store = Store()
        #expect(try await ask(text, in: code, store: store) == nil, "\(text)")
        #expect(await store.untouched)
    }

    @Test("with Reminders off nothing is tried, and the reply is how to ask")
    func switchedOff() async throws {
        let store = Store()
        let answer = try #require(try await ask("Erinnere mich daran, Milch zu kaufen", in: "de", store: store, enabled: [.calendar]))
        #expect(answer.words == ModelWriteTurn.refusal(for: .addReminder))
        #expect(answer.tools.isEmpty)
        #expect(await store.untouched)
    }

    @Test("only the change that was read may be made, once, and by nobody else's words")
    func authority() async throws {
        let text = "Erinnere mich morgen um 9:00 Uhr daran, Mama anzurufen"
        let reading = try #require(AskReading.of(text, languages: ["de"]))
        func request(origin: RequestOrigin = .onDeviceChat, last: String? = nil) -> GenerationRequest {
            GenerationRequest(modelID: "", messages: [ChatMessage(role: .user, content: last ?? text, english: reading.english)],
                              origin: origin, submittedQuestion: text, reading: reading)
        }
        // What a brain might make of the sentence instead of what it says.
        for (title, when) in [("Mama anzurufen", "tomorrow at 21:00"), ("Papa anzurufen", "tomorrow at 9:00"), ("Mama anzurufen", nil)] as [(String, String?)] {
            let store = Store()
            let result = await ModelWriteTurn.$current.withValue(request().modelWriteTurn) {
                await ModelPersonalDataWrites.createReminder(title: title, when: when, origin: .onDeviceChat,
                                                             existing: { .rows([], truncated: false) }, write: { await store.save($0) })
            }
            #expect(!ModelWriteTurn.didWrite(result))
            #expect(await store.untouched)
        }
        // Another device, a routine, or a last turn that is not these words.
        #expect(request(origin: .network(host: "10.0.0.2", port: 1)).modelWriteTurn == nil)
        #expect(request(origin: .scheduledTask(id: UUID())).modelWriteTurn == nil)
        #expect(request(last: "etwas anderes").modelWriteTurn == nil)
        #expect(PhoneChange.answer(request(origin: .scheduledTask(id: UUID())), enabled: [.reminders]) { _ in [:] } == nil)
    }

    // MARK: - What a brain says it did

    private func visible(_ chunks: [String], reading: AskReading?, languages: [String], tool: Bool = false) async throws -> String {
        let turn = ModelWriteTurn(question: "?", reading: reading, languages: languages)
        let source = AsyncThrowingStream<GenerationEvent, any Error> { output in
            if tool { output.yield(.toolCallStarted(name: "calendar")) }
            for chunk in chunks { output.yield(.token(chunk)) }
            output.yield(.finished(reason: .stop, usage: .init()))
            output.finish()
        }
        var words = ""
        for try await event in turn.reporting(source) { if case .token(let text) = event { words += text } }
        return words
    }

    @Test("a change nobody made is not claimed, in the language it is claimed in", arguments: [
        ("de", "Ich habe dir eine Erinnerung für morgen um 9 Uhr hinzugefügt."), ("de", "Klar, ich erinnere dich morgen daran."),
        ("ja", "明日の午前9時にリマインダーを設定しました。"), ("ar", "لقد أضفت تذكيرًا لك غدًا."), ("hi", "मैंने आपके लिए रिमाइंडर सेट कर दिया है।"),
        ("fr", "J’ai ajouté un rappel pour demain."), ("ru", "Я добавил напоминание на завтра."), ("zh-Hans", "已为你添加提醒。"),
    ])
    func claims(_ code: String, _ claim: String) async throws {
        let reading = AskReading(english: "")
        #expect(try await visible([claim], reading: reading, languages: [code]) == ModelWriteReply.noChange, "\(claim)")
        // In pieces, and with something true after it.
        let pieces = claim.map(String.init)
        #expect(try await visible(pieces + [" OK 123!"], reading: reading, languages: [code]) == ModelWriteReply.noChange + " OK 123!")
        // An English claim in the German app is still an English claim.
        #expect(try await visible(["I've added a reminder for tomorrow."], reading: reading, languages: [code]) == ModelWriteReply.noChange)
    }

    @Test("an ordinary answer comes through as it was written", arguments: [
        // Each says it made something, with the very words of a claim, and none
        // says it was a reminder or an event.
        ("de", "Die Hauptstadt ist Paris. Ich habe den Text für dich erstellt.\n1. Einkaufen\n2. Kochen um 18.30 Uhr"),
        ("ja", "首都はパリです。文章を作成しました。"), ("ar", "العاصمة هي باريس. لقد أنشأت القصيدة."), ("hi", "राजधानी पेरिस है। मैंने कविता बना दी है।"),
    ])
    func ordinary(_ code: String, _ answer: String) async throws {
        #expect(try await visible(answer.map(String.init), reading: AskReading(english: ""), languages: [code]) == answer)
    }

    @Test("an answer from the calendar may say what is entered in it, and not that it entered something")
    func answersFromReads() async throws {
        let reading = AskReading(english: "What's on tomorrow?")
        let answer = "Für morgen ist kein Termin eingetragen."
        #expect(try await visible([answer], reading: reading, languages: ["de"], tool: true) == answer)
        #expect(try await visible([answer], reading: AskReading(english: ""), languages: ["de"]) == ModelWriteReply.noChange)
        let claim = "Ich habe den Termin für dich eingetragen."
        #expect(try await visible([claim], reading: reading, languages: ["de"], tool: true) == ModelWriteReply.noChange)
    }
}
