#if DEBUG
import Foundation
import PocketdKit

/// One fictional calendar shared by Today, Ask and both routines. Questions and
/// receipts use the app's language tables; only the person's own words live here.
struct SampleDay {
    let name, meeting, lunch, appointment, review, yoga, plumber, expenses, request: String

    init(language: String) {
        let fields = Self.days[language]!.components(separatedBy: "|")
        precondition(fields.count == 9)
        name = fields[0]; meeting = fields[1]; lunch = fields[2]; appointment = fields[3]
        review = fields[4]; yoga = fields[5]; plumber = fields[6]; expenses = fields[7]; request = fields[8]
    }

    func snapshot(at now: Date) -> TodaySnapshot {
        var day = DemoDay.snapshot(at: now)
        let titles = [meeting, lunch, appointment, review, yoga]
        precondition(day.events.count == titles.count)
        for index in day.events.indices {
            day.events[index].title = titles[index]
            day.events[index].location = nil
        }
        day.dueToday[0].title = plumber
        day.overdue[0].title = expenses
        return day
    }

    func routines(at now: Date) async -> [ScheduledTask] {
        func at(_ hour: Int, _ minute: Int) -> Date {
            Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: now)!
        }
        let morning = at(7, 30), check = at(9, 0)
        let line = BriefPrompt.notificationSentence(snapshot: snapshot(at: morning), now: morning)!
        let late = snapshot(at: check).overdue.map { ReminderRow(title: $0.title, due: $0.due, dueHasTime: true) }
        let result = await WatcherEvaluation.run(.reminders(.overdue), now: check,
            readEvents: { _ in .rows([], truncated: false) }, readReminders: { _ in .rows(late, truncated: false) })
        guard case .found(let report) = result else { preconditionFailure("Missing sample nudge") }
        func routine(_ template: RoutineTemplate, at time: Date, output: String) -> ScheduledTask {
            var task = template.task(now: time.addingTimeInterval(-86400))
            task.runs = [.reported(firing: time, ranAt: time, context: .backgroundRefresh, output: Untrusted(output))]
            task.settledThrough = now
            return task
        }
        return [routine(.morningBrief, at: morning, output: line), routine(.overdueWatcher, at: check, output: report.text)]
    }

    // Name | three events today | two tomorrow | due | overdue | spoken reminder.
    private static let days = [
        "en": "Sam|Team check-in|Lunch with Maya|Eye exam|Design review|Yoga|Call the plumber|Submit expenses|Remind me to call the dentist at 4 pm",
        "ar": "ليلى|اجتماع الفريق|غداء مع نور|فحص النظر|مراجعة التصميم|يوغا|الاتصال بالسبّاك|تقديم المصاريف|ذكّرني أن أتصل بطبيب الأسنان اليوم الساعة 16:00",
        "ca": "Laia|Reunió d’equip|Dinar amb en Pau|Revisió de la vista|Revisió del disseny|Ioga|Trucar al lampista|Passar les despeses|Recorda’m de trucar al dentista avui a les 16:00",
        "cs": "Ester|Týmová porada|Oběd s Evou|Kontrola zraku|Kontrola návrhu|Jóga|Zavolat instalatérovi|Odevzdat účtenky|Připomeň mi dnes v 16:00 zavolat zubaři",
        "da": "Freja|Teammøde|Frokost med Ida|Synstest|Designgennemgang|Yoga|Ring til VVS’eren|Aflever bilag|Mind mig om at ringe til tandlægen i dag kl. 16:00",
        "de": "Lena|Teamrunde|Mittagessen mit Ben|Sehtest|Designbesprechung|Yoga|Klempner anrufen|Belege einreichen|Erinnere mich heute um 16 Uhr daran, beim Zahnarzt anzurufen",
        "el": "Ελένη|Συνάντηση ομάδας|Φαγητό με τη Μαρία|Έλεγχος όρασης|Έλεγχος σχεδίου|Γιόγκα|Τηλέφωνο στον υδραυλικό|Υποβολή εξόδων|Υπενθύμισέ μου να πάρω τον οδοντίατρο σήμερα στις 16:00",
        "es": "Lucía|Reunión de equipo|Comida con Dani|Revisión de la vista|Revisión del diseño|Yoga|Llamar al fontanero|Pasar los gastos|Recuérdame llamar al dentista hoy a las 16:00",
        "fi": "Aino|Tiimipalaveri|Lounas Emman kanssa|Näöntarkastus|Suunnittelupalaveri|Jooga|Soita putkiasentajalle|Lähetä kuitit|Muistuta minua soittamaan hammaslääkärille tänään klo 16:00",
        "fr": "Camille|Point d’équipe|Déjeuner avec Léa|Contrôle de la vue|Revue des maquettes|Yoga|Appeler le plombier|Envoyer les justificatifs|Rappelle-moi d’appeler le dentiste aujourd’hui à 16 h",
        "he": "נועה|ישיבת צוות|ארוחת צהריים עם דנה|בדיקת ראייה|סקירת העיצוב|יוגה|להתקשר לאינסטלטור|להגיש קבלות|תזכיר לי להתקשר לרופא השיניים היום ב-16:00",
        "hi": "नेहा|टीम की मीटिंग|रवि के साथ लंच|आँखों की जाँच|डिज़ाइन पर चर्चा|योग|प्लंबर को फ़ोन करना|रसीदें जमा करना|मुझे शाम 4 बजे डेंटिस्ट को फ़ोन करने की याद दिलाएँ",
        "hr": "Iva|Sastanak tima|Ručak s Anom|Pregled vida|Pregled dizajna|Joga|Nazvati vodoinstalatera|Predati račune|Podsjeti me da nazovem zubara danas u 16:00",
        "hu": "Anna|Csapatmegbeszélés|Ebéd Dórival|Szemvizsgálat|Tervbemutató|Jóga|Felhívni a vízszerelőt|Számlák leadása|Emlékeztess ma 16:00-kor, hogy hívjam fel a fogorvost",
        "id": "Ayu|Rapat tim|Makan siang dengan Rina|Periksa mata|Tinjauan desain|Yoga|Hubungi tukang ledeng|Kirim kuitansi|Ingatkan saya untuk menelepon dokter gigi hari ini pukul 16.00",
        "it": "Giulia|Riunione di squadra|Pranzo con Luca|Visita oculistica|Revisione del progetto|Yoga|Chiamare l’idraulico|Inviare le ricevute|Ricordami di chiamare il dentista oggi alle 16:00",
        "ja": "葵|朝会|遥とランチ|視力検査|デザインレビュー|ヨガ|水道屋さんに電話|経費精算|今日の午後4時に歯医者に電話することをリマインドして",
        "ko": "지민|팀 회의|서연과 점심|시력 검사|디자인 검토|요가|배관 기사님께 전화|영수증 제출|오늘 오후 4시에 ‘치과에 전화하기’ 미리 알림으로 추가해줘",
        "ms": "Aina|Mesyuarat pasukan|Makan tengah hari dengan Siti|Pemeriksaan mata|Semakan reka bentuk|Yoga|Hubungi tukang paip|Hantar resit|Ingatkan saya untuk menelefon doktor gigi hari ini pukul 16:00",
        "nb": "Nora|Teammøte|Lunsj med Emil|Synstest|Designmøte|Yoga|Ring rørleggeren|Send inn kvitteringer|Minn meg på å ringe tannlegen i dag kl. 16:00",
        "nl": "Sanne|Teamoverleg|Lunch met Daan|Oogmeting|Ontwerp bespreken|Yoga|Loodgieter bellen|Bonnetjes indienen|Herinner me eraan om vandaag om 16:00 de tandarts te bellen",
        "pl": "Zosia|Spotkanie zespołu|Obiad z Olą|Badanie wzroku|Przegląd projektu|Joga|Zadzwonić do hydraulika|Rozliczyć wydatki|Przypomnij mi, żebym zadzwoniła do dentysty dzisiaj o 16:00",
        "pt-BR": "Bia|Reunião da equipe|Almoço com a Lu|Exame de vista|Revisão do projeto|Ioga|Ligar para o encanador|Enviar os recibos|Me lembre de ligar para o dentista hoje às 16:00",
        "pt-PT": "Inês|Reunião de equipa|Almoço com o João|Consulta de oftalmologia|Revisão do projeto|Ioga|Ligar ao canalizador|Entregar os recibos|Lembra-me de ligar ao dentista hoje às 16:00",
        "ro": "Ana|Ședință de echipă|Prânz cu Vlad|Control oftalmologic|Revizuirea proiectului|Yoga|Sună instalatorul|Trimite chitanțele|Amintește-mi să sun la dentist azi la 16:00",
        "ru": "Анна|Планёрка|Обед с Машей|Проверка зрения|Обсуждение макета|Йога|Позвонить сантехнику|Сдать чеки|Напомни мне сегодня в 16:00 позвонить стоматологу",
        "sk": "Zuzana|Tímová porada|Obed s Evou|Kontrola zraku|Kontrola návrhu|Joga|Zavolať inštalatérovi|Odovzdať bločky|Pripomeň mi dnes o 16:00 zavolať zubárovi",
        "sv": "Elsa|Teammöte|Lunch med Alva|Synundersökning|Designgenomgång|Yoga|Ring rörmokaren|Lämna in kvitton|Påminn mig om att ringa tandläkaren i dag kl. 16:00",
        "th": "พลอย|ประชุมทีม|กินข้าวกับเมย์|ตรวจสายตา|ทบทวนงานออกแบบ|โยคะ|โทรหาช่างประปา|ส่งใบเสร็จ|เตือนฉันให้โทรหาหมอฟันวันนี้เวลา 16:00",
        "tr": "Ece|Ekip toplantısı|Deniz’le öğle yemeği|Göz muayenesi|Tasarım incelemesi|Yoga|Tesisatçıyı ara|Fişleri gönder|Bana bugün saat 16:00’da diş hekimini aramayı hatırlat",
        "uk": "Олена|Нарада команди|Обід з Ірою|Перевірка зору|Обговорення макета|Йога|Зателефонувати сантехніку|Здати чеки|Нагадай мені сьогодні о 16:00 зателефонувати стоматологу",
        "vi": "Linh|Họp nhóm|Ăn trưa với Mai|Khám mắt|Duyệt thiết kế|Yoga|Gọi thợ sửa ống nước|Nộp hóa đơn|Nhắc tôi gọi cho nha sĩ lúc 16:00 hôm nay",
        "zh-Hans": "小雨|团队早会|和小林吃午饭|检查视力|设计评审|瑜伽|联系水管工|提交报销单|今天下午4点提醒我给牙医打电话",
        "zh-Hant": "怡君|團隊晨會|和小安吃午餐|檢查視力|設計討論|瑜伽|聯絡水電師傅|交收據|今天下午4點提醒我打電話給牙醫",
    ]
}
#endif
