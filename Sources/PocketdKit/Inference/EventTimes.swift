import Foundation

public extension AnswerCard.Item {
    /// When an event is, in the pieces its row is drawn from.
    ///
    /// `detail` says the same in one line, and the card used to find the clock
    /// in that line again, knowing only AM and PM. "오후 6:30" came out as
    /// "6:30", which could be the morning, and in Finnish the date, "26.12.",
    /// was taken for the time. Outside English the pieces come from the event.
    struct When: Sendable, Codable, Equatable {
        /// `Sa. 26. Dez.`
        public var day: String
        /// `18:30`, `오후 6:30`.
        public var starts: String
        /// `20:00`, or with its day when the event ends on another one.
        public var ends: String?

        /// Nil for an all-day event, which has no clock to show.
        static func of(_ row: CalendarEventRow, calendar: Calendar = .current, locale: Locale = .current) -> When? {
            guard !row.isAllDay else { return nil }
            // Midnight belongs to the evening it closes.
            let sameDay = calendar.isDate(max(row.start, row.end.addingTimeInterval(-1)), inSameDayAs: row.start)
            return When(
                day: PersonalDataFormat.day(row.start, locale: locale, timeZone: calendar.timeZone, calendar: calendar),
                starts: Format.time(row.start, calendar: calendar, locale: locale),
                ends: row.end <= row.start ? nil : sameDay
                    ? Format.time(row.end, calendar: calendar, locale: locale)
                    : PersonalDataFormat.moment(row.end, locale: locale, timeZone: calendar.timeZone, calendar: calendar)
            )
        }
    }
}

/// The times behind one call of the calendar tool, on their way to its card.
///
/// Out of band for the reason `HealthReadings` is: the payload is what a brain
/// reads, and it already says when each event is.
actor EventTimes {
    @TaskLocal static var current: EventTimes?
    private(set) var rows: [AnswerCard.Item.When?] = []

    func record(_ rows: [CalendarEventRow]) { self.rows = rows.map { .of($0) } }
}

extension AnswerCard {
    /// This card with each event's own times on its row, in the same order.
    func timed(_ rows: [Item.When?]) -> AnswerCard {
        var card = self
        card.sections = sections.map { section in
            guard case .list(var list) = section, list.items.count == rows.count else { return section }
            for (index, when) in rows.enumerated() { list.items[index].when = when }
            return .list(list)
        }
        return card
    }
}
