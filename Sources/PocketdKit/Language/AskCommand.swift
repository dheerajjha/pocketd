import Foundation

/// One change to the calendar or the reminders, read out of a sentence that is
/// not in English.
///
/// The counterpart of `ModelWriteIntent`, and the same promise: only a direct
/// instruction from the person changes anything, only once, and only what it
/// says. Where the English grammar checks a brain's proposal against the
/// sentence, this reads the whole of the change itself — the thing, and when —
/// because the forms it takes are few and fixed: the ones Pocketd's own chips
/// and refusals teach in each language, and their close neighbours. Any other
/// way of asking is `unread`, which writes nothing and says how to ask.
///
/// The title is cut from the words as typed. The time comes back in the English
/// `MomentPhrase` reads, so there is still one place where a phrase becomes a
/// date, with one set of rules about what it refuses to guess.
public struct AskCommand: Sendable, Equatable {
    public var change: SystemToolPolicy.Change
    public var title: String
    /// "tomorrow at 9:00", "in 20 minutes", "every day at 7:00", or nil when no
    /// time was said.
    public var when: String?

    public init(change: SystemToolPolicy.Change, title: String, when: String? = nil) {
        self.change = change
        self.title = title
        self.when = when
    }

    enum Outcome: Equatable {
        case command(AskCommand)
        /// It asks for this change, in a form that was not read whole.
        case unread(SystemToolPolicy.Change)
        case none
    }

    private typealias Kind = AskLexicon.Kind
    private typealias Unit = AskLexicon.Unit

    // MARK: - Reading one

    static func read(_ text: String, _ lexicon: AskLexicon) -> Outcome {
        guard text.count <= 1_024 else { return .none }
        let units = lexicon.units(in: text)
        guard !units.isEmpty else { return .none }
        // More than one sentence is more than one instruction, and a condition
        // is not one at all.
        let isPlain = isOneSentence(text, units) && !lexicon.has(.no, in: units)

        for (kind, change) in [(Kind.remind, Change.addReminder), (.event, .addEvent), (.tick, .tickOff)] {
            let matches = matches(kind, units, lexicon)
            for match in matches {
                guard let first = match.holes.first(where: { !$0.isEmpty })?.first else {
                    // The chip's own words with nothing after them.
                    return .unread(change)
                }
                // "Remind me who wrote Hamlet": a question, not a task. Hindi,
                // Turkish and Korean ask it with the "who" where the name goes.
                let asked = ["hi", "tr", "ko"].contains(lexicon.code) ? match.holes.flatMap { $0 } : [first]
                if asked.contains(where: { lexicon.length(of: .ask, in: units, at: $0) != nil }) { return .none }
                guard isPlain else { return .unread(change) }
                let command = command(change, match, units, text, lexicon)
                // Nor is "remind me the theorem", where that is all it says.
                if match.isBare, matches.count == 1 || command != nil, command?.when == nil,
                   lexicon.length(of: .recall, in: units, at: first) != nil { return .none }
                // "Remind me about the bins" may be either, so without a time it
                // is answered with how to ask rather than with a guess.
                if match.isAbout, command?.when == nil { return .unread(change) }
                if let command { return .command(command) }
            }
        }
        return asksForAChange(units, lexicon).map { .unread($0) } ?? .none
    }

    private typealias Change = SystemToolPolicy.Change

    /// Whether the words ask for a change however they are put. Not a question
    /// about making one ("how do I add an event"), and not "remind me who…".
    private static func asksForAChange(_ units: [Unit], _ lexicon: AskLexicon) -> Change? {
        // "Can you…" opens with a question word in Arabic, Hindi and Polish.
        guard lexicon.length(of: .ask, in: units, at: 0) == nil || lexicon.length(of: .please, in: units, at: 0) != nil else { return nil }
        // The longest such words anywhere: "ضع علامة" (tick) also opens with "ضع" (put).
        var best: (change: Change, words: Range<Int>)?
        for (kind, change) in [(Kind.cueRemind, Change.addReminder), (.cueTick, .tickOff), (.cueEvent, .addEvent)] {
            guard let words = lexicon.longest(kind, in: units), words.count > (best?.words.count ?? 0) else { continue }
            best = (change, words)
        }
        guard let best else { return nil }
        if best.words.upperBound < units.count, lexicon.length(of: .ask, in: units, at: best.words.upperBound) != nil { return nil }
        // "Translate: remind me to…" is about the words, not a request.
        if lexicon.has(.make, in: Array(units[..<best.words.lowerBound])) { return nil }
        // "Add" and "put" open a great many sentences. One of those is about
        // the calendar when it names it, or a time.
        if best.change == .addEvent, !lexicon.has(.cal, in: units),
           !units.indices.contains(where: { phrase(at: $0, in: units[...], lexicon) != nil }) { return nil }
        return best.change
    }

    private static func isOneSentence(_ text: String, _ units: [Unit]) -> Bool {
        for (unit, next) in zip(units, units.dropFirst()) {
            let between = text[unit.range.upperBound..<next.range.lowerBound]
            if between.contains(where: { $0.isNewline || "!?;。！？；؟؛।".contains($0) }) { return false }
            // A stop and a space ends a sentence — unless the word before it is
            // an abbreviation ("kl. 9", "7 p.m. idag") or a number ("26. Dez.").
            if between.hasPrefix(". "), unit.number == nil, unit.text.count > 4 { return false }
        }
        return true
    }

    // MARK: - Finding the pattern

    private struct Match {
        /// The units in each hole, in order.
        var holes: [[Int]]
        /// The first of two holes is for when: "明天9点提醒我…", "påminn mig
        /// imorgon om …". Anything else there means the words between were part
        /// of the task, or that this is another sentence.
        var opensWithTime = false
        var isBare = false, isAbout = false
        /// A time said before the command: "tomorrow at 9, remind me to…".
        var lead: Phrase?
    }

    private static func matches(_ kind: Kind, _ units: [Unit], _ lexicon: AskLexicon) -> [Match] {
        var start = 0, end = units.count
        while start < end, let length = lexicon.length(of: .please, in: units, at: start) { start += length }
        trailing: while end > start {
            for length in 1...3 where end - length > start && lexicon.length(of: .please, in: units, at: end - length) == length {
                end -= length
                continue trailing
            }
            break
        }
        var starts: [(at: Int, lead: Phrase?)] = [(start, nil)]
        if let lead = phrase(at: start, in: units[..<end], lexicon), start + lead.length < end {
            starts.append((start + lead.length, lead))
        }

        var found: [Match] = []
        for template in lexicon.templates[kind] ?? [] {
            for (from, lead) in starts {
                let open = from + template.before.count
                let close = end - template.after.count
                guard open <= close, lexicon.matches(template.before, in: units, at: from),
                      lexicon.matches(template.after, in: units, at: close) else { continue }
                if let between = template.between {
                    // The middle at its first place with something before it, and
                    // not where it is the "at" of a time: Polish "o" is both the
                    // "about" of "o praniu" and the "at" of "o siódmej".
                    guard let middle = (open..<close).first(where: {
                        $0 > open && lexicon.matches(between, in: units, at: $0) && $0 + between.count <= close
                            && clockTime(at: $0, in: units, lexicon, afterADay: false, hasHalf: false) == nil
                    }) else { continue }
                    found.append(Match(
                        holes: [Array(open..<middle), Array((middle + between.count)..<close)],
                        opensWithTime: kind == .remind,
                        lead: lead
                    ))
                } else {
                    if let ending = template.ending, open == close || !units[close - 1].text.hasSuffix(ending) { continue }
                    found.append(Match(holes: [Array(open..<close)], isBare: template.isBare, isAbout: template.isAbout, lead: lead))
                }
                if template.isAmbiguous, found[found.count - 1].holes.joined().contains(where: { lexicon.length(of: .make, in: units, at: $0) != nil }) {
                    found.removeLast()
                }
            }
        }
        return found
    }

    // MARK: - Taking it apart

    private static func command(_ change: Change, _ match: Match, _ units: [Unit], _ text: String, _ lexicon: AskLexicon) -> AskCommand? {
        var moment = match.lead
        var titles: [[Int]] = []
        for hole in match.holes where !hole.isEmpty {
            guard change != .tickOff else { titles.append(hole); continue }
            // A quoted name is a name, whatever words are in it.
            if isQuoted(hole, units, text) { titles.append(hole); continue }
            guard let split = split(hole, units, lexicon) else { return nil }
            if match.opensWithTime, hole == match.holes[0], split.phrase == nil || !split.title.isEmpty { return nil }
            if let found = split.phrase {
                guard moment == nil else { return nil }
                moment = found
            }
            titles += split.title
        }
        guard change != .tickOff || moment == nil else { return nil }
        let pieces = titles.compactMap { piece -> String? in
            var piece = piece
            while piece.count > 1, let first = piece.first, let length = lexicon.length(of: .glue, in: units, at: first), length < piece.count {
                piece.removeFirst(length)
            }
            guard let first = piece.first, let last = piece.last else { return nil }
            return String(text[units[first].range.lowerBound..<units[last].range.upperBound])
        }
        let title = tidy(pieces.joined(separator: lexicon.isUnspaced ? "" : " "), in: text)
        guard PersonalDataWrites.usableTitle(title) != nil else { return nil }
        var when: String?
        if let moment {
            guard let english = moment.english else { return nil }
            when = english
        }
        return AskCommand(change: change, title: title, when: when)
    }

    /// The closing bracket or symbol that the last word does not include —
    /// "C++", "(blue)" — is put back; quotes and stops are not part of a name.
    private static func tidy(_ title: String, in text: String) -> String {
        var result = title
        if let range = text.range(of: title, options: .backwards) {
            let after = text[range.upperBound...].prefix { !$0.isWhitespace && !$0.isLetter && !$0.isNumber && !".,!?;:。、！？，；؟،।\"'“”„‘’«»「」『』›‹".contains($0) }
            result += after
        }
        return result.trimmingCharacters(in: CharacterSet(charactersIn: " \t,:;-–—\"'“”„‘’«»「」『』"))
    }

    private static func isQuoted(_ hole: [Int], _ units: [Unit], _ text: String) -> Bool {
        guard let first = hole.first, let last = hole.last else { return false }
        let start = units[first].range.lowerBound, end = units[last].range.upperBound
        guard start > text.startIndex, end < text.endIndex else { return false }
        let before = text[text.index(before: start)], after = text[end]
        return "\"“”„‘‚«»「『".contains(before) && "\"“”‘’»«」』".contains(after)
    }

    /// One hole as a title and at most one time.
    ///
    /// Nil when the words name a time this could not read, or two of them. A
    /// reminder for the wrong hour is worse than none, so a day word left over
    /// in the title is a refusal and not part of the name — the rule the English
    /// grammar keeps, and for its reason.
    private static func split(_ hole: [Int], _ units: [Unit], _ lexicon: AskLexicon) -> (phrase: Phrase?, title: [[Int]])? {
        guard let start = hole.first, let end = hole.last.map({ $0 + 1 }) else { return (nil, []) }
        var found: Phrase?
        var left: [Int] = [], right: [Int] = []
        var index = start
        let names = lexicon.names(in: units)
        while index < end {
            if !names.contains(index), let phrase = phrase(at: index, in: units[..<end], lexicon) {
                guard found == nil else { return nil }
                found = phrase
                index += phrase.length
            } else if index == start, index > 0, lexicon.length(of: .in, in: units, at: index - 1) == 1,
                      let phrase = offset(at: index - 1, in: Array(units[..<end]), lexicon) {
                // The command's own last word was the "in" of "in 20 minutes":
                // Danish "påmind mig om 20 minutter".
                found = phrase
                index += phrase.length - 1
            } else {
                if found == nil { left.append(index) } else { right.append(index) }
                index += 1
            }
        }
        for index in left + right where !names.contains(index) {
            if units[index].minute != nil || namesAMonth(units[index], lexicon) || opensAnAmount(at: index, in: units[..<end], lexicon) { return nil }
            for kind in timeWords where lexicon.length(of: kind, in: units, at: index) != nil { return nil }
        }
        if found != nil {
            let isBefore = (1...3).contains { count in
                left.count >= count && lexicon.length(of: .coming, in: units, at: left[left.count - count]) == count
            }
            if isBefore || right.first.map({ lexicon.length(of: .coming, in: units, at: $0) != nil }) == true { return nil }
        }
        // "Milk on | Friday": the small word goes with the day it was before.
        if found != nil, let last = left.last, lexicon.length(of: .pre, in: units, at: last) == 1 { left.removeLast() }
        return (found, [left, right].filter { !$0.isEmpty })
    }

    /// "In a couple of hours": an amount of time these patterns cannot count.
    private static func opensAnAmount(at index: Int, in units: ArraySlice<Unit>, _ lexicon: AskLexicon) -> Bool {
        guard lexicon.length(of: .in, in: Array(units), at: index) != nil else { return false }
        return (index + 1...index + 3).contains { next in
            next < units.endIndex && ([Kind.min, .hr, .wk].contains { lexicon.length(of: $0, in: Array(units), at: next) != nil }
                || lexicon.pairs.contains { lexicon.matches($0.pieces, in: Array(units), at: next) })
        }
    }

    private static let timeWords: [Kind] = [
        .today, .tonight, .tomorrow, .after, .next, .every, .daily, .workday, .am, .midday, .pm, .evening, .night, .unsure
    ] + AskLexicon.weekdays

    /// Month names, from iOS: "am 26. Dezember um 10" has an hour these patterns
    /// read and a day they do not, and ten o'clock today is not what it says.
    private static func namesAMonth(_ unit: Unit, _ lexicon: AskLexicon) -> Bool {
        guard unit.number == nil, unit.text.count > 2 else { return false }
        return months(lexicon.code).contains(unit.text)
    }

    private static func months(_ code: String) -> Set<String> {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: code)
        return Set((calendar.monthSymbols + calendar.standaloneMonthSymbols).map { AskLexicon.fold($0, keepingAccents: code == "vi") })
    }

    // MARK: - Telling the time

    /// A run of words that says when.
    private struct Phrase {
        var length: Int
        /// Nil for a time that was understood as one and cannot be pinned down:
        /// "tomorrow evening" with no hour.
        var english: String?
    }

    /// The longest time phrase standing at `start`.
    ///
    /// Parts in any order, since languages put them in every order: "tomorrow
    /// at 9", "kl. 9 i morgen", "3 giờ chiều ngày mai", "明日の午後3時に".
    private static func phrase(at start: Int, in units: ArraySlice<Unit>, _ lexicon: AskLexicon) -> Phrase? {
        let all = Array(units)
        let names = lexicon.names(in: all)
        if let offset = offset(at: start, in: all, lexicon) { return offset }

        var index = start
        var day: Kind?, every: Kind?, half: Kind?
        var clock: (hour: Int, minute: Int?, isTwentyFour: Bool)?
        var end = start
        var lastWasDay = false

        while index < all.count, !names.contains(index) {
            // Particles between and after the parts belong to the phrase only
            // when a part has already been read, and only if one follows or the
            // phrase ends there.
            if index > start, let skip = lexicon.length(of: .later, in: all, at: index), clock != nil || day != nil || every != nil {
                index += skip
                end = index
                continue
            }
            // "Every Tuesday" before "every day": Hebrew's Tuesday is itself
            // "third day".
            if every == nil, day == nil, let length = lexicon.length(of: .every, in: all, at: index),
               let (weekday, more, _) = lexicon.weekday(in: all, at: index + length) {
                every = .every; day = weekday
                index += length + more; end = index; lastWasDay = true; continue
            }
            if every == nil, day == nil, let length = lexicon.length(of: .workday, in: all, at: index) {
                every = .workday; index += length; end = index; lastWasDay = true; continue
            }
            if every == nil, day == nil, let length = lexicon.length(of: .daily, in: all, at: index) {
                every = .daily; index += length; end = index; lastWasDay = true; continue
            }
            if day == nil, every == nil, let read = dayWord(at: index, in: all, lexicon) {
                day = read.kind; index += read.length; end = index; lastWasDay = true
                if read.isEveryWeek { every = .every }
                continue
            }
            if half == nil, let (kind, length) = halfOfTheDay(at: index, in: all, lexicon) {
                half = kind; index += length; end = index; continue
            }
            if clock == nil, let read = clockTime(at: index, in: all, lexicon, afterADay: lastWasDay, hasHalf: half != nil) {
                clock = (read.hour, read.minute, read.isTwentyFour)
                index += read.length; end = index; lastWasDay = false; continue
            }
            break
        }

        guard day != nil || every != nil || clock != nil else { return nil }
        return Phrase(length: end - start, english: english(day: day, every: every, half: half, clock: clock))
    }

    private static func dayWord(at index: Int, in units: [Unit], _ lexicon: AskLexicon) -> (kind: Kind, length: Int, isEveryWeek: Bool)? {
        let skip = lexicon.length(of: .pre, in: units, at: index) ?? 0
        for offset in skip > 0 ? [0, skip] : [0] {
            let at = index + offset
            var best: (kind: Kind, length: Int, isEveryWeek: Bool)?
            for kind in [Kind.tonight, .today, .tomorrow] {
                guard let length = lexicon.length(of: kind, in: units, at: at), length > (best?.length ?? 0) else { continue }
                best = (kind, length, false)
            }
            if let weekday = lexicon.weekday(in: units, at: at), weekday.length > (best?.length ?? 0) { best = weekday }
            guard var best else { continue }
            // "Day after tomorrow" and "next week" are known only to be refused
            // rather than read as tomorrow: `MomentPhrase` has no such days.
            for kind in [Kind.after, .next] {
                if let longer = lexicon.length(of: kind, in: units, at: at), longer >= best.length { return nil }
            }
            best.length += offset
            return best
        }
        return nil
    }

    private static func halfOfTheDay(at index: Int, in units: [Unit], _ lexicon: AskLexicon) -> (Kind, Int)? {
        [Kind.am, .midday, .pm, .evening, .night]
            .compactMap { kind in lexicon.length(of: kind, in: units, at: index).map { (kind, $0) } }
            .max { $0.1 < $1.1 }
    }

    /// "at 9", "9:30", "9 Uhr", "kl. 9", "7 h 30", "午後3時".
    ///
    /// A number by itself is not a time, for the reason `MomentPhrase` gives:
    /// "tomorrow buy 3 eggs" would be three o'clock. It needs minutes, a word
    /// for "at" or "o'clock", a half of the day, or a day just before it with
    /// nothing after.
    private static func clockTime(
        at index: Int, in units: [Unit], _ lexicon: AskLexicon, afterADay: Bool, hasHalf: Bool
    ) -> (hour: Int, minute: Int?, isTwentyFour: Bool, length: Int)? {
        let lead = lexicon.length(of: .at, in: units, at: index) ?? 0
        var cursor = index + lead
        guard cursor < units.count else { return nil }
        var hour: Int, minute: Int?
        if let number = units[cursor].number {
            guard (0...23).contains(number) else { return nil }
            hour = number
            minute = units[cursor].minute
            cursor += 1
        } else if let word = lexicon.hourWords.first(where: { lexicon.matches($0.pieces, in: units, at: cursor) }) {
            hour = word.hour
            cursor += word.pieces.count
        } else {
            return nil
        }
        var isTwentyFour = minute != nil
        var hasMark = false
        for kind in [Kind.h24, .h12] {
            guard let length = lexicon.length(of: kind, in: units, at: cursor) else { continue }
            hasMark = true
            isTwentyFour = isTwentyFour || kind == .h24
            cursor += length
            // "7 h 30", "7h30", "3時30分", "三点半".
            if minute == nil, let length = lexicon.length(of: .thirty, in: units, at: cursor) {
                minute = 30
                cursor += length
            } else if minute == nil, cursor < units.count, let number = units[cursor].number, (0...59).contains(number), units[cursor].minute == nil {
                let mark = lexicon.length(of: .min, in: units, at: cursor + 1)
                let isGlued = units[cursor].range.lowerBound == units[cursor - 1].range.upperBound
                if mark != nil || isGlued || cursor + 1 == units.count {
                    minute = number
                    cursor += 1 + (mark ?? 0)
                }
            }
            break
        }
        let halfFollows = halfOfTheDay(at: cursor, in: units, lexicon) != nil
        let endsThePhrase = afterADay && cursor == units.count
        let isMarked = lead > 0 || hasMark || hasHalf || halfFollows
        // "5.12." is the fifth of December until something says it is a time.
        guard isMarked || (minute != nil && !units[index + lead].usesStop) || endsThePhrase else { return nil }
        return (hour, minute, isTwentyFour, cursor - index)
    }

    /// "in 20 minutes", "in einer Stunde", "20分後に".
    private static func offset(at start: Int, in units: [Unit], _ lexicon: AskLexicon) -> Phrase? {
        if let length = lexicon.length(of: .half, in: units, at: start) { return Phrase(length: length, english: "in 30 minutes") }
        let lead = lexicon.length(of: .in, in: units, at: start) ?? 0
        var cursor = start + lead
        guard cursor < units.count else { return nil }
        if let pair = lexicon.pairs.first(where: { lexicon.matches($0.pieces, in: units, at: cursor) }) {
            cursor += pair.pieces.count
            let trail = trailingLater(at: cursor, in: units, lexicon)
            guard lead > 0 || trail > 0, let name = amountNames.first(where: { $0.unit == pair.unit })?.name else { return nil }
            return Phrase(length: cursor + trail - start, english: "in 2 \(name)")
        }
        let amount: Int
        if let number = units[cursor].number, units[cursor].minute == nil, number > 0 {
            amount = number
            cursor += 1
        } else if let length = lexicon.length(of: .one, in: units, at: cursor) {
            amount = 1
            cursor += length
        } else if let word = lexicon.countWords.first(where: { lexicon.matches($0.pieces, in: units, at: cursor) }) {
            amount = word.hour
            cursor += word.pieces.count
        } else if lead > 0, [Kind.hr, .dy, .wk].contains(where: { lexicon.length(of: $0, in: units, at: cursor) != nil }) {
            amount = 1 // "через час", "بعد ساعة"
        } else {
            return nil
        }
        for (kind, name) in amountNames {
            guard let length = lexicon.length(of: kind, in: units, at: cursor) else { continue }
            cursor += length
            let trail = trailingLater(at: cursor, in: units, lexicon)
            guard lead > 0 || trail > 0 else { return nil }
            return Phrase(length: cursor + trail - start, english: "in \(amount) \(name)")
        }
        return nil
    }

    private static let amountNames: [(unit: Kind, name: String)] = [(.min, "minutes"), (.hr, "hours"), (.dy, "days"), (.wk, "weeks")]

    private static func trailingLater(at index: Int, in units: [Unit], _ lexicon: AskLexicon) -> Int {
        var end = index
        while let length = lexicon.length(of: .later, in: units, at: end) { end += length }
        return end - index
    }

    /// The parts, as `MomentPhrase` reads them, or nil for a time that names no
    /// hour anybody could be sure of.
    private static func english(day: Kind?, every: Kind?, half: Kind?, clock: (hour: Int, minute: Int?, isTwentyFour: Bool)?) -> String? {
        var time: String?
        if let clock {
            let minutes = clock.minute.map { ":" + ($0 < 10 ? "0" : "") + String($0) } ?? ""
            let half: Kind? = switch half {
            case .midday?: (9...11).contains(clock.hour) ? .am : .pm
            case .evening?: clock.hour == 12 ? .am : .pm
            case .night?: clock.hour < 6 || clock.hour == 12 ? .am : .pm
            default: half
            }
            // Two "tonight" is two tomorrow morning; which day that is is not
            // something to guess.
            if day == .tonight, clock.hour < 6 || half == .am { return nil }
            if half == .am, clock.hour <= 12 {
                time = "at \(clock.hour == 0 ? 12 : clock.hour)\(minutes)\(minutes.isEmpty ? "" : " ")am"
            } else if half == .pm, (1...12).contains(clock.hour) {
                time = "at \(clock.hour)\(minutes)\(minutes.isEmpty ? "" : " ")pm"
            } else {
                // "19 Uhr", "7:00" and "7 Uhr" are what a twenty-four hour
                // clock shows. "um 7" is not, and gets the reading "at 7" has.
                // Something for every day at seven is for the morning.
                time = clock.isTwentyFour || clock.hour > 12 || clock.hour == 0 || (every != nil && clock.hour > 6)
                    ? "at \(clock.hour)\(minutes.isEmpty ? ":00" : minutes)" : "at \(clock.hour)"
            }
        } else if half != nil {
            guard half == .am, every == nil, let day, day != .tonight else { return nil }
            return "\(word(day)) morning"
        }
        let when: String? = switch every {
        case .daily?: "every day"
        case .workday?: "every weekday"
        case .every?: day.map { "every \(word($0))" }
        default: day.map(word)
        }
        return [when, time].compactMap { $0 }.joined(separator: " ")
    }

    private static func word(_ day: Kind) -> String {
        switch day {
        case .today: "today"
        case .tonight: "tonight"
        case .tomorrow: "tomorrow"
        default: AskReading.name(of: day)
        }
    }
}
