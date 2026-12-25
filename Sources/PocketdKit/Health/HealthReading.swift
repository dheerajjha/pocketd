import Foundation

/// One figure of a health answer, as values rather than as a sentence.
///
/// `HealthSummary` writes its findings as finished English clauses, because the
/// reader they are for is a small brain that must not do arithmetic. The answer
/// card then lifts the figure back out of the clause, which works while the
/// card is in English too. Outside English the card is drawn from these
/// instead: the same measurement, day and usual, in words the app already has
/// in every language. The brain goes on reading the clause.
struct HealthReading: Sendable, Equatable {
    var metric: HealthMetric
    /// "6h 36m". Nil when only today's figures exist, and today is still going.
    var figure: String?
    var day: String?
    var usual: String?
}

/// The readings behind one call of the health tool, on their way to its card.
///
/// Out of band for the reason `NativeReminderCard` is: the payload is what a
/// brain reads, and everything in it costs it something to read.
actor HealthReadings {
    @TaskLocal static var current: HealthReadings?
    private(set) var rows: [HealthReading] = []

    func record(_ rows: [HealthReading]) { self.rows = rows }
}

extension AnswerCardBuilders {

    /// The health card outside English. Nil for a payload with no readings in
    /// it — a refusal, an empty store, workouts — which the ordinary builder
    /// draws in any language.
    static func healthCard(_ rows: [HealthReading], arguments: String, data: [String: any Sendable]) -> AnswerCard? {
        guard data["text"] == nil, data["workouts"] == nil, !rows.isEmpty else { return nil }
        let focus = argument(HealthFocus.self, named: "focus", in: arguments)
        let tiles = rows.compactMap { row in row.figure.map { AnswerCard.Tile(value: $0, caption: row.metric.label) } }
        // The same rule as the English card's: a strip only when it holds every
        // figure, because a figure on it is left off its row.
        let hasStrip = tiles.count == rows.count && tiles.count >= 2

        var sections: [AnswerCard.Section] = []
        if hasStrip {
            sections.append(.metrics(AnswerCard.Metrics(eyebrow: String(localized: "Latest whole day", bundle: .module, comment: "Small heading above an answer card · AnswerCard"), tiles: tiles)))
        }
        sections.append(.facts(AnswerCard.Facts(
            eyebrow: String(localized: "Against your own baseline", bundle: .module, comment: "Small heading above an answer card · AnswerCard"),
            rows: rows.map { row in
                let usual = row.usual.map { String(localized: "usual \($0)", bundle: .module, comment: "Explanatory text · TodayTiles · FRAGMENT: joined with other words at runtime") }
                    ?? String(localized: "Your usual shows after a few more days.", bundle: .module, comment: "Shown while there is too little history to compare with · AnswerCard")
                return AnswerCard.Fact(
                    label: row.metric.label,
                    value: [row.day, usual].compactMap { $0 }.joined(separator: " · "),
                    accent: hasStrip ? nil : row.figure
                )
            }
        )))
        // Something came back and the thing asked about did not.
        if data["note"] != nil, let asked = focus?.metrics.first {
            sections.append(.note(AnswerCard.Note(text: missing(asked), symbol: "questionmark.circle", tone: .info)))
        }
        return AnswerCard(
            source: PersonalDataToolNames.health,
            symbol: focus.map(symbol(for:)) ?? "heart.text.square",
            title: focus.map(name(for:)) ?? String(localized: "Health", bundle: .module, comment: "Title · AnswerCard"),
            sections: sections
        )
    }

    private static func missing(_ metric: HealthMetric) -> String {
        metric == .sleep
            ? String(localized: "No sleep recorded last night.", bundle: .module, comment: "Shown when Health holds no sleep for the last night · AnswerCard")
            : String(localized: "Nothing came back for \(metric.label).", bundle: .module, comment: "Explanatory text · AnswerCard")
    }

    /// The one line to say above that card when no brain writes it: what was
    /// missing if the thing asked about was, and otherwise the first figure.
    static func healthSentence(for card: AnswerCard) -> String? {
        var figure: String?, first: AnswerCard.Fact?
        for section in card.sections {
            switch section {
            case .note(let note): return note.text
            case .metrics(let strip): figure = strip.tiles.first?.value
            case .facts(let facts): first = facts.rows.first
            default: break
            }
        }
        guard let first else { return nil }
        let reading = [first.label, figure ?? first.accent].compactMap { $0 }.joined(separator: " ")
        let whole = [reading, first.value ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        return String(localized: "Latest available: \(whole)", bundle: .module, comment: "Explanatory text · DownloadedDayRead")
    }
}

extension HealthFormat {
    /// A measurement for the person it is about: their own digits and
    /// separators, which `value` leaves off for a brain's sake, and no English
    /// word in the unit.
    static func figure(_ value: Double, metric: HealthMetric, locale: Locale) -> String {
        guard value.isFinite else { return "—" }
        let shown = metric == .blood_oxygen ? value * 100 : value
        let plain = number(shown, digits: metric.fractionDigits, locale: locale)
        let local = shown.formatted(.number.precision(.fractionLength(metric.fractionDigits)).locale(locale))
        return self.value(value, metric: metric, locale: locale)
            .replacingOccurrences(of: plain, with: local)
            .replacingOccurrences(of: " breaths/min", with: "/min")
    }
}
