import Foundation
import NaturalLanguage

/// What somebody asked, in the English the rest of Pocketd reads.
///
/// `CapabilityRouter`, `ToolOffer`, `SystemModelReads` and the write grammar
/// all match English words. Taught thirty-three more languages each, they would
/// be a hundred and thirty-two rule sets to keep agreeing; instead this puts
/// one English sentence in front of them — "Was habe ich morgen vor?" is
/// "What's on tomorrow?" — and they stay as they were. The brain still reads
/// the words as they were typed. Only the parts that decide what may be read
/// or changed read this.
///
/// Everything here happens on the phone, from a table (`AskLexicon`).
public struct AskReading: Sendable, Equatable {
    /// The English that stands for the words. Empty for words in another
    /// language that ask for nothing Pocketd looks up, which is not the same as
    /// having no reading: Swedish "i" is "in", and handed to the English router
    /// it is "I", so "Vad är huvudstaden i Frankrike?" opened the calendar.
    public var english: String
    /// The change the words ask for, when they were read whole.
    public var command: AskCommand?
    /// The words ask for a change in a way this could not read whole. Nothing
    /// is changed, and the reply says how to ask instead of leaving a brain to
    /// claim it was done.
    public var unread: SystemToolPolicy.Change?

    public init(english: String, command: AskCommand? = nil, unread: SystemToolPolicy.Change? = nil) {
        self.english = english
        self.command = command
        self.unread = unread
    }

    /// The reading of a question, or nil to read the words as the English they
    /// are — always, for somebody whose phone knows no other language, so
    /// nothing about an English phone changes.
    ///
    /// - Parameter languages: the languages the words may be in, the app's own
    ///   first. See `AppLanguage.spoken`.
    public static func of(
        _ text: String,
        languages: [String] = AppLanguage.spoken,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> AskReading? {
        let lexicons = languages.compactMap(AskLexicon.of)
        guard !lexicons.isEmpty else { return nil }
        let words = SystemModelPlan.withoutReasoningSwitch(text)
        // On an English phone that also knows Spanish, English is asked about
        // first: "Send me the agenda" has two Spanish words in it. In the Spanish
        // app the table is, because a word or two is too little for iOS to
        // tell a language from.
        if languages.first == "en", isEnglish(words, besides: lexicons.map(\.code)) { return nil }
        for lexicon in lexicons {
            switch AskCommand.read(words, lexicon) {
            case let .command(command): return AskReading(english: standIn(for: command.change), command: command)
            case let .unread(change): return AskReading(english: standIn(for: change), unread: change)
            case .none: break
            }
            if let english = question(words, lexicon, now: now, calendar: calendar) { return AskReading(english: english) }
        }
        return isEnglish(words, besides: lexicons.map(\.code)) ? nil : AskReading(english: "")
    }

    /// A change as the offers and refusals need to hear it: which kind it is
    /// and nothing of what it says, so a word in the title that happens to look
    /// English cannot point them at something else.
    private static func standIn(for change: SystemToolPolicy.Change) -> String {
        switch change {
        case .addReminder: "Remind me to do this"
        case .addEvent: "Add this to my calendar"
        case .tickOff: "Tick off my reminder"
        }
    }

    // MARK: - Questions

    private static let days: Set<AskLexicon.Kind> = [
        .today, .tonight, .tomorrow, .after, .week, .next, .past, .sun, .mon, .tue, .wed, .thu, .fri, .sat
    ]

    /// The list question these words ask, in English, or nil.
    ///
    /// Stricter than `CapabilityRouter`, which arms the calendar for "write a
    /// story about a meeting": naming a thing is not enough. The sentence must
    /// also name a day, or say it is about the person asking, or be nothing but
    /// a list question from its first word to its last. Health needs one of the
    /// first two whatever else is there — "how much sleep does a child need" is
    /// a question about children.
    ///
    /// Two shapes come back. A question understood to its last word is written
    /// as the whole question it is, which `DownloadedDayRead` answers with no
    /// brain at all. Anything with more in it — "when is my *first* meeting
    /// tomorrow" — names the same source and day in words that function does not
    /// know, so the brain gets it, with the right tool.
    static func question(_ text: String, _ lexicon: AskLexicon, now: Date, calendar: Calendar) -> String? {
        let units = lexicon.units(in: text)
        let (hits, rest) = lexicon.scan(units)
        let kinds = Set(hits.map(\.kind))
        guard !kinds.contains(.make) else { return nil }

        let isWhole = rest.isEmpty
        let isDated = !kinds.isDisjoint(with: days)
        let isOwn = !kinds.isDisjoint(with: [.mine, .myday, .myweek]) || hits.contains { $0.isOwn && !days.contains($0.kind) }
        let asksTheDay = kinds.contains(.on)

        let wantsReminders = kinds.contains(.rem) || kinds.contains(.late)
        var wantsCalendar = !kinds.isDisjoint(with: [.cal, .myday, .myweek])
        if wantsReminders || wantsCalendar {
            guard isDated || isOwn || kinds.contains(.late) || isWhole else { return nil }
            // "How do I plan a meeting?" is not about one. "How does my day
            // look?" is.
            if lexicon.has(.how, in: units), !isDated, !kinds.contains(.late), kinds.isDisjoint(with: [.myday, .myweek]) { return nil }
        } else if let focus = focus(kinds) {
            guard isDated || isOwn else { return nil }
            return health(focus, kinds, isWhole: isWhole)
        } else {
            // "What have I got tomorrow" and not one word more: "what did I
            // have today for lunch" opens the same way. "And tomorrow?" is the
            // same question, and only with its question mark.
            guard isDated, isWhole, asksTheDay || isQuestion(text) else { return nil }
            wantsCalendar = true
        }

        if wantsCalendar, wantsReminders {
            let when = kinds.contains(.late) && !isDated ? "" : " " + day(kinds, now: now, calendar: calendar)
            return "My calendar and \(kinds.contains(.late) ? "overdue " : "")reminders\(when)?"
        }
        if wantsCalendar {
            let when = day(kinds, now: now, calendar: calendar)
            return isWhole ? "What's on \(when)?" : "My calendar \(when)?"
        }
        // Nothing is late tomorrow: "forfalt i morgen" is what falls due then.
        if kinds.contains(.late), !kinds.contains(.tomorrow) { return isWhole ? "Anything overdue?" : "My overdue reminders?" }
        let due: String? = if kinds.contains(.tomorrow) { "tomorrow" }
            else if !kinds.isDisjoint(with: [.today, .tonight]) { "today" }
            else if kinds.contains(.week) { "this week" }
            else { nil }
        guard let due else { return isWhole ? "Show my reminders" : "My reminders?" }
        return isWhole ? "What's due \(due)?" : "My reminders due \(due)?"
    }

    /// Whether the words end in a question mark, in any script's.
    static func isQuestion(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).last.map { "?？؟;".contains($0) } ?? false
    }

    private static func focus(_ kinds: Set<AskLexicon.Kind>) -> HealthFocus? {
        if kinds.contains(.sleep) { return .sleep }
        if kinds.contains(.heart) { return .heart }
        if kinds.contains(.weight) { return .body }
        if kinds.contains(.gym) { return .workouts }
        return kinds.contains(.move) ? .activity : nil
    }

    private static func health(_ focus: HealthFocus, _ kinds: Set<AskLexicon.Kind>, isWhole: Bool) -> String {
        let when = kinds.contains(.week) ? " this week" : kinds.contains(.today) ? " today" : ""
        return switch focus {
        case .sleep: isWhole ? "How did I sleep last night?" : "My sleep\(when)?"
        case .heart: isWhole ? "What's my resting heart rate?" : "My heart rate?"
        case .body: "My weight?"
        case .workouts: isWhole ? "Show my recent workouts" : "My workouts\(when)?"
        case .activity: isWhole ? "How active have I been?" : "My steps\(when)?"
        }
    }

    /// The day in the words `SystemModelReads.range` reads. The calendar has no
    /// "yesterday"; the English router reads today for one and lets the brain
    /// say it does not answer the question, and so does this.
    private static func day(_ kinds: Set<AskLexicon.Kind>, now: Date, calendar: Calendar) -> String {
        if kinds.contains(.tomorrow) { return "tomorrow" }
        if kinds.contains(.after), let later = calendar.date(byAdding: .day, value: 2, to: now) {
            return name(of: AskLexicon.weekdays[calendar.component(.weekday, from: later) - 1])
        }
        if kinds.contains(.next) { return "next week" }
        if !kinds.isDisjoint(with: [.week, .myweek]) { return "this week" }
        return AskLexicon.weekdays.first(where: kinds.contains).map(name(of:)) ?? "today"
    }

    static func name(of weekday: AskLexicon.Kind) -> String {
        switch weekday {
        case .sun: "Sunday"
        case .mon: "Monday"
        case .tue: "Tuesday"
        case .wed: "Wednesday"
        case .thu: "Thursday"
        case .fri: "Friday"
        default: "Saturday"
        }
    }

    // MARK: - Which language

    /// Whether words no table could read are English. iOS's own recogniser,
    /// asked only to choose between English and the languages in question: left
    /// open it hears Danish as Norwegian and three words as anything.
    static func isEnglish(_ text: String, besides codes: [String]) -> Bool {
        guard text.contains(where: \.isLetter) else { return true }
        let recognizer = NLLanguageRecognizer()
        // It has no Malay of its own and called every Malay sentence English;
        // it knows Indonesian, which is near enough to say which of two it is.
        recognizer.languageConstraints = [.english] + codes.map {
            $0 == "ms" ? .indonesian : NLLanguage(rawValue: $0.hasPrefix("pt") ? "pt" : $0)
        }
        recognizer.processString(text)
        return recognizer.dominantLanguage == .english
    }
}
