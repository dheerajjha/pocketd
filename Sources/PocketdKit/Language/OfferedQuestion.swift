import Foundation

/// A question Pocketd puts in front of somebody — a chip above the composer, an
/// example in the empty conversation, the follow-up under an answer — with the
/// words they read and the English that stands for them.
///
/// The two are kept apart because they have two readers. The words are for the
/// person, in the app's language; they are what the conversation shows and what
/// the brain is asked. `prompt` is for `CapabilityRouter` and everything after
/// it, which read English, and it never changes with the language — so a chip
/// that read the calendar when the app was in English reads it in Japanese.
///
/// Both used to be the same string, and translating the string took the tools
/// away: "Was steht heute an?" names nothing the router knows, so a German
/// phone's own suggestion was answered by a brain guessing at the day.
public struct OfferedQuestion: Sendable, Equatable, Identifiable {

    public enum ID: String, Sendable, CaseIterable {
        case today, tomorrow, thisWeek, nextWeek, restOfToday, restOfTomorrow
        case overdue, dueToday, dueTomorrow, dueThisWeek, restDueToday, restDueTomorrow, dueBefore
        case remind
        case sleep, sleepLastNight, sleepThisWeek, sleepAgainstUsual, activityToday, activityThisWeek
    }

    public let id: ID
    /// What the chip says, and what is sent when it is tapped.
    public let text: String
    /// What this question asks, in English, whatever language `text` is in.
    ///
    /// Where the wording on the chip is a shade more particular than anything
    /// Pocketd does with it ("What *else* is on today?"), this is the plain
    /// question, which `DownloadedDayRead` answers from the phone itself. A
    /// small downloaded brain asked in Turkish to call a tool mostly does not.
    public let prompt: String
    /// What goes in the box when this is not sent as it stands: "Remind me
    /// to ", with the cursor after it, for the person to finish.
    public let stem: String?
    /// The wording an English phone shows.
    private let original: String

    init(_ id: ID, _ text: String, english original: String, prompt: String? = nil, stem: String? = nil) {
        self.id = id
        self.text = text
        self.original = original
        self.prompt = prompt ?? original
        self.stem = stem
    }

    /// Whether a tap asks at once.
    public var sends: Bool { stem == nil }

    /// What to send beside the words, or nil when the words are the English
    /// already and speak for themselves.
    public var reading: AskReading? { text == original ? nil : AskReading(english: prompt) }

    // MARK: - What it is about

    public var ability: Ability {
        switch id {
        case .today, .tomorrow, .thisWeek, .nextWeek, .restOfToday, .restOfTomorrow: .calendar
        case .overdue, .dueToday, .dueTomorrow, .dueThisWeek, .restDueToday, .restDueTomorrow, .dueBefore, .remind: .reminders
        case .sleep, .sleepLastNight, .sleepThisWeek, .sleepAgainstUsual, .activityToday, .activityThisWeek: .health
        }
    }

    public var symbol: String {
        switch id {
        case .remind: "bell"
        case .activityToday, .activityThisWeek: "figure.walk"
        case .sleep, .sleepLastNight, .sleepThisWeek, .sleepAgainstUsual: "bed.double"
        default: ability == .calendar ? "calendar" : "checklist"
        }
    }

    /// The conversation it belongs in when it is asked from Today.
    public var topic: ConversationTopic {
        switch id {
        case .activityToday, .activityThisWeek: .activity
        case .sleep, .sleepLastNight, .sleepThisWeek, .sleepAgainstUsual: .sleep
        default: ability == .calendar ? .day : .reminders
        }
    }

    // MARK: - All of them

    public static var today: OfferedQuestion {
        .init(.today, String(localized: "What's on today?", bundle: .module, comment: "Suggested question; tapping it sends this text to the assistant · OfferedQuestion"),
              english: "What's on today?")
    }
    public static var tomorrow: OfferedQuestion {
        .init(.tomorrow, String(localized: "What's on tomorrow?", bundle: .module, comment: "Suggested question; tapping it sends this text to the assistant · OfferedQuestion"),
              english: "What's on tomorrow?")
    }
    public static var thisWeek: OfferedQuestion {
        .init(.thisWeek, String(localized: "What's on this week?", bundle: .module, comment: "Suggested question; tapping it sends this text to the assistant · OfferedQuestion"),
              english: "What's on this week?")
    }
    public static var nextWeek: OfferedQuestion {
        .init(.nextWeek, String(localized: "What's on next week?", bundle: .module, comment: "Suggested question; tapping it sends this text to the assistant · OfferedQuestion"),
              english: "What's on next week?")
    }
    public static var restOfToday: OfferedQuestion {
        .init(.restOfToday, String(localized: "What else is on today?", bundle: .module, comment: "Suggested question; tapping it sends this text to the assistant · OfferedQuestion"),
              english: "What else is on today?", prompt: "What's on today?")
    }
    public static var restOfTomorrow: OfferedQuestion {
        .init(.restOfTomorrow, String(localized: "What else is on tomorrow?", bundle: .module, comment: "Suggested question; tapping it sends this text to the assistant · OfferedQuestion"),
              english: "What else is on tomorrow?", prompt: "What's on tomorrow?")
    }
    public static var overdue: OfferedQuestion {
        .init(.overdue, String(localized: "Anything overdue?", bundle: .module, comment: "Suggested question; tapping it sends this text to the assistant · OfferedQuestion"),
              english: "Anything overdue?")
    }
    public static var dueToday: OfferedQuestion {
        .init(.dueToday, String(localized: "What's due today?", bundle: .module, comment: "Suggested question; tapping it sends this text to the assistant · OfferedQuestion"),
              english: "What's due today?")
    }
    public static var dueTomorrow: OfferedQuestion {
        .init(.dueTomorrow, String(localized: "What's due tomorrow?", bundle: .module, comment: "Suggested question; tapping it sends this text to the assistant · OfferedQuestion"),
              english: "What's due tomorrow?")
    }
    public static var dueThisWeek: OfferedQuestion {
        .init(.dueThisWeek, String(localized: "What's due this week?", bundle: .module, comment: "Suggested question; tapping it sends this text to the assistant · OfferedQuestion"),
              english: "What's due this week?")
    }
    public static var restDueToday: OfferedQuestion {
        .init(.restDueToday, String(localized: "What else is due today?", bundle: .module, comment: "Suggested question; tapping it sends this text to the assistant · OfferedQuestion"),
              english: "What else is due today?", prompt: "What's due today?")
    }
    public static var restDueTomorrow: OfferedQuestion {
        .init(.restDueTomorrow, String(localized: "What else is due tomorrow?", bundle: .module, comment: "Suggested question; tapping it sends this text to the assistant · OfferedQuestion"),
              english: "What else is due tomorrow?", prompt: "What's due tomorrow?")
    }
    /// "Anything due before Lunch at The Arches?" — the title is somebody
    /// else's text and stays out of the English, where a word in it could name
    /// another source.
    public static func dueBefore(_ title: String) -> OfferedQuestion {
        .init(.dueBefore, String(localized: "Anything due before \(title)?", bundle: .module, comment: "Suggested question; tapping it sends this text to the assistant. The argument is the name of a calendar event, never a time · OfferedQuestion"),
              english: "Anything due before \(title)?", prompt: "What's due today?")
    }
    public static var remind: OfferedQuestion {
        .init(.remind, String(localized: "Remind me to…", bundle: .module, comment: "Start of a request; tapping it puts the words in the text field for the user to finish · OfferedQuestion"),
              english: "Remind me to…",
              stem: String(localized: "Remind me to ", bundle: .module, comment: "Start of a question placed in the text field for the user to finish · OfferedQuestion · FRAGMENT: joined with other words at runtime"))
    }
    public static var sleep: OfferedQuestion {
        .init(.sleep, String(localized: "How did I sleep?", bundle: .module, comment: "Suggested question; tapping it sends this text to the assistant · OfferedQuestion"),
              english: "How did I sleep?")
    }
    public static var sleepLastNight: OfferedQuestion {
        .init(.sleepLastNight, String(localized: "How did I sleep last night?", bundle: .module, comment: "Suggested question; tapping it sends this text to the assistant · OfferedQuestion"),
              english: "How did I sleep last night?")
    }
    public static var sleepThisWeek: OfferedQuestion {
        .init(.sleepThisWeek, String(localized: "How did I sleep this week?", bundle: .module, comment: "Suggested question; tapping it sends this text to the assistant · OfferedQuestion"),
              english: "How did I sleep this week?", prompt: "How did I sleep last night?")
    }
    public static var sleepAgainstUsual: OfferedQuestion {
        .init(.sleepAgainstUsual, String(localized: "How did I sleep compared with my usual?", bundle: .module, comment: "Suggested question; tapping it sends this text to the assistant · OfferedQuestion"),
              english: "How did I sleep compared with my usual?", prompt: "How did I sleep last night?")
    }
    public static var activityToday: OfferedQuestion {
        .init(.activityToday, String(localized: "How active was I today?", bundle: .module, comment: "Suggested question; tapping it sends this text to the assistant · OfferedQuestion"),
              english: "How active was I today?", prompt: "How active have I been?")
    }
    public static var activityThisWeek: OfferedQuestion {
        .init(.activityThisWeek, String(localized: "How active was I this week?", bundle: .module, comment: "Suggested question; tapping it sends this text to the assistant · OfferedQuestion"),
              english: "How active was I this week?", prompt: "How active have I been?")
    }

    /// Every question there is, for the tests that hold each of them to its
    /// tool in each language.
    static var all: [OfferedQuestion] {
        [today, tomorrow, thisWeek, nextWeek, restOfToday, restOfTomorrow,
         overdue, dueToday, dueTomorrow, dueThisWeek, restDueToday, restDueTomorrow, dueBefore("Lunch at The Arches"),
         remind,
         sleep, sleepLastNight, sleepThisWeek, sleepAgainstUsual, activityToday, activityThisWeek]
    }

    // MARK: - Choosing one

    /// The empty conversation's three examples: one look at the calendar, one
    /// at the reminders, and one that shows Pocketd can *do* something.
    ///
    /// The third is half a sentence, and deliberately so. An example that
    /// files a reminder the moment it is tapped would put "call Mom" in
    /// somebody's real Reminders because they wanted to see what the row did.
    public static var examples: [OfferedQuestion] { [today, overdue, remind] }

    /// The question that follows on from what a routine reports: a brief leads
    /// to the day it was about, the overdue nudge to the overdue list, the
    /// weekly review to the week ahead. A routine somebody wrote themselves
    /// could be about anything, so it gets the most useful question there is.
    public static func after(_ template: RoutineTemplate?) -> OfferedQuestion {
        switch template {
        case .morningBrief, nil: today
        case .eveningWrapUp: tomorrow
        case .weeklyReview: nextWeek
        case .overdueWatcher: overdue
        case .sleepWatcher: sleep
        }
    }

    /// The one question worth asking next, chosen from what the last answer
    /// actually drew rather than from what it said.
    ///
    /// One chip and never a row of them. A row of follow-ups turns a
    /// conversation into a quiz; one is the obvious next thing, and it only
    /// exists because a card above it already narrowed the subject. It stays in
    /// that card's domain — the day after the day just read, the reminders due
    /// after the ones just listed — so the answer it gets is one the same tool
    /// can give.
    ///
    /// Two candidates each, so the chip never offers back the question that was
    /// just asked. Chosen by what the card is about and never by its heading,
    /// which is in whatever language it was drawn in.
    public static func followUp(
        after cards: [AnswerCard],
        lastQuestion: ChatMessage?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> OfferedQuestion? {
        guard let card = cards.last(where: { $0.source != nil }), let source = card.source else { return nil }
        // A write is about the day it was for: after "Added lunch… for
        // tomorrow", "What else is on today?" asks about the wrong day.
        let written = writtenDay(of: card, now: now, calendar: calendar)
        let candidates: [OfferedQuestion]
        switch source {
        case PersonalDataToolNames.calendar:
            candidates = switch (card.about.flatMap(CalendarRange.init(rawValue:)), written) {
            case (.today?, _): [tomorrow, thisWeek]
            case (.tomorrow?, _): [thisWeek, today]
            case (.this_week?, _): [nextWeek, tomorrow]
            case (.next_week?, _): [thisWeek, tomorrow]
            case (nil, .today?): [restOfToday, tomorrow]
            case (nil, .tomorrow?): [restOfTomorrow, today]
            case (nil, nil): [thisWeek, today]
            }
        case PersonalDataToolNames.reminders:
            candidates = switch (card.about.flatMap(ReminderFilter.init(rawValue:)), written) {
            case (.overdue?, _): [dueToday, dueTomorrow]
            case (.today?, _): [dueTomorrow, overdue]
            case (.tomorrow?, _): [dueThisWeek, overdue]
            case (.this_week?, _), (.all_open?, _): [overdue, dueToday]
            case (nil, .today?): [restDueToday, overdue]
            case (nil, .tomorrow?): [restDueTomorrow, dueToday]
            case (nil, nil): [dueThisWeek, overdue]
            }
        case PersonalDataToolNames.health:
            candidates = card.about == HealthFocus.sleep.rawValue ? [activityToday, sleepThisWeek] : [sleepLastNight, activityToday]
        default:
            return nil
        }
        return candidates.first { !$0.isWhat(lastQuestion) }
    }

    /// Case and punctuation aside, so "what's on tomorrow" typed by hand still
    /// counts as the chip's own question.
    private func isWhat(_ asked: ChatMessage?) -> Bool {
        guard let asked else { return false }
        func plain(_ text: String) -> String {
            text.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " }.trimmingCharacters(in: .whitespaces)
        }
        return plain(text) == plain(asked.content) || (asked.english != nil && plain(prompt) == plain(asked.routed))
    }

    enum WrittenDay { case today, tomorrow }

    /// The day a write was for, read from its own sentence — "Reminder set:
    /// “Call Mom” for Thu, 22 Oct at 6:00 PM." — which the tool wrote with
    /// `PersonalDataFormat`, so the same formatter finds it. `nil` for a reading
    /// (it has rows) or for a day further off.
    static func writtenDay(of card: AnswerCard, now: Date, calendar: Calendar) -> WrittenDay? {
        guard card.sections.isEmpty, let lede = card.lede else { return nil }
        if lede.contains(PersonalDataFormat.day(now, timeZone: calendar.timeZone, calendar: calendar)) { return .today }
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) else { return nil }
        if lede.contains(PersonalDataFormat.day(tomorrow, timeZone: calendar.timeZone, calendar: calendar)) { return .tomorrow }
        return nil
    }

    // MARK: - On Today

    /// The question above Today's composer: one, and the one most worth asking
    /// at this hour about this day — and never one about a source Pocketd cannot
    /// read.
    ///
    /// Evening is for tomorrow. Something overdue outranks the rest of the day,
    /// because it is the thing the person is most likely to want handled. The
    /// morning asks what today holds; the rest of the day offers "Remind me
    /// to…", which is half a sentence the person finishes — the thing people
    /// most often think of mid-afternoon — but only with Reminders connected:
    /// offered with Reminders off, it was a chip that led straight to a refusal.
    /// Without Reminders it is the calendar's question, without either Health's,
    /// and with nothing connected there is no chip at all.
    ///
    /// Morning and evening are the brief's own (`TimeOfDayKind`), so the chip
    /// and the greeting above it never disagree about what time of day it is.
    public static func onToday(_ snapshot: TodaySnapshot, now: Date, calendar: Calendar = .current) -> OfferedQuestion? {
        let time = TimeOfDayKind.from(now: now, calendar: calendar)
        if time == .evening, snapshot.calendar.isReadable { return tomorrow }
        if snapshot.reminders.isReadable, !DueSplit.of(snapshot, now: now, calendar: calendar).overdue.isEmpty { return overdue }
        if time == .morning, snapshot.calendar.isReadable { return today }
        if snapshot.reminders.isReadable { return remind }
        if snapshot.calendar.isReadable { return today }
        if snapshot.health.isReadable { return sleep }
        return nil
    }
}
