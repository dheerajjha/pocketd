import Foundation

/// The words one language uses for the things Pocketd can look up and change.
///
/// `CapabilityRouter`, `ToolOffer` and `ModelWriteIntent` read English, so a
/// question in another language reached no tools at all. This is the dictionary
/// in front of them: `AskReading` uses it to say in English what a question in
/// German or Hindi is about, and everything after that stays the one tested
/// router rather than thirty-four of them.
///
/// Keywords for the reason `CapabilityRouter` gives, and for one more. The two
/// other ways to do this were looked at and are worse here: Apple's Translation
/// framework needs a language pack the person has to agree to download and has
/// none for seven of Pocketd's languages, and a model asked to classify the
/// question exists only where Apple Intelligence does, takes a second, and can
/// answer the same words differently twice. A table answers on every phone, in
/// microseconds, offline, the same way every time, and can be read by anyone
/// who speaks the language.
///
/// # The words
///
/// `AskLexicon.source` holds one block per language, `kind=word|word;` with
/// three marks:
///
/// - `termin*` matches any word that starts so. Only for languages that put
///   spaces between words, and only where no common word starts the same way.
/// - `!dormí` already says whose it is ("I slept"), so no "my" is needed. On a
///   weekday it says every week: "dienstags", "щовівторка". In `claim` it says
///   what was done by itself: "I'll remind you" needs no "reminder" beside it.
/// - `ich habe … hinzugefügt` leaves a gap for a few words. Only in `claim`,
///   `done` and the `cue` kinds.
///
/// A command pattern writes `{}` where the task goes, and has four marks of its
/// own. `{라고} 알려줘` takes only a task that ends so, because without that ending
/// the same words ask to be told something. `?completa {}` is a verb that also
/// completes sentences, so it is not a command with one of the `make` words in
/// it. `~erinnere mich an {}` is "remind me about", which without a time is as
/// likely to be a question about the plot of Hamlet as a task, and is neither
/// until it is asked another way. And `@rappelle moi {}` leaves out the "to", so
/// it is that question when what follows is a thing: "the theorem".
struct AskLexicon: Sendable {

    enum Kind: String, CaseIterable, Sendable {
        // What a question is about.
        case cal, rem, late, sleep, move, heart, weight, gym
        /// "My day", "my week": the calendar, whose, and when in one breath.
        case myday, myweek
        /// "What have I got", "what's on": asks about the day once a day is named.
        case on
        /// The asker: "my", "I".
        case mine
        /// Question words. A command that goes on with one is a question about
        /// the past ("remind me who wrote Hamlet"), not a task.
        case ask
        /// "How". Beside a meeting or a reminder and no day it asks to be taught.
        case how
        /// Words that ask for something to be written, explained or taught. A
        /// question with one of these is never a look at somebody's day.
        case make
        /// Words that add nothing to a plain list question.
        case fill

        // When.
        case today, tonight, tomorrow, after, week, next, past
        case sun, mon, tue, wed, thu, fri, sat
        /// Before a time, after one on a twenty-four hour clock ("Uhr"), after
        /// one that leaves the half of the day open ("点").
        case at, h24, h12
        /// The part of the day a time is in: before noon, around it ("11 siang"
        /// is am and "1 siang" is pm), after it, in the evening ("12 de la
        /// noche" is midnight), and at night ("2 ночи" is am, "11 בלילה" pm).
        case am, midday, pm, evening, night
        /// "Half past", written after the hour.
        case thirty
        case every, daily, workday
        /// "In" before an amount and "later" after one.
        case `in`, later, min, hr, dy, wk, one, half
        /// Small words before a day or a time that go with it: "on Friday".
        case pre
        /// Things that are named after a time and are not one: 朝食 is
        /// breakfast, "öğle yemeği" is lunch.
        case name
        /// Times these patterns cannot pin down — "noon", "half past", "later" —
        /// so that one left in a title is a refusal rather than a name.
        case unsure
        /// "Next" as it stands beside a day. "Next Monday" is this one to some
        /// people and the one after to others, so it is a refusal there; in
        /// "prepare the next meeting" it is part of the name.
        case coming

        // Changes.
        /// The app's own way of asking, with `{}` where the task goes.
        case remind, event, tick
        /// Words that ask for a change however the rest is phrased. A sentence
        /// with one of these that the patterns above cannot read whole changes
        /// nothing, and the reply says how to ask.
        case cueRemind, cueEvent, cueTick
        /// Words between a command and its task: "daran", "que".
        case glue
        /// What a thing opens with rather than something to do: "the", "my".
        case recall
        /// "If", "unless", "but": not one plain instruction.
        case no
        case please
        /// A brain saying it made a change: "I've added".
        case claim
        /// The same with nobody in it: "reminder added". An answer read from the
        /// calendar says that too, of an event that is really there.
        case done
    }

    /// One piece of a pattern: a word, the start of one, or a gap.
    struct Piece: Sendable, Equatable {
        var text: String
        var isPrefix = false
        var isGap = false
    }

    struct Entry: Sendable {
        var kind: Kind
        var pieces: [Piece]
        /// Marked `!`: says whose it is by itself.
        var isOwn = false
    }

    /// One command pattern: the pieces before the hole, between two holes, and
    /// after the last one.
    struct Template: Sendable {
        var before: [Piece]
        var between: [Piece]?
        var after: [Piece]
        /// What the last word of the task must end in.
        var ending: String?
        /// A verb that means other things too.
        var isAmbiguous = false
        /// "Remind me" with no "to".
        var isBare = false
        /// "Remind me about".
        var isAbout = false
        var fixedCount: Int { before.count + (between?.count ?? 0) + after.count }
    }

    let code: String
    /// Written without spaces between words, so entries are found inside runs
    /// of characters: Japanese, Chinese, Thai.
    let isUnspaced: Bool
    let entries: [Entry]
    let templates: [Kind: [Template]]
    /// Words for the hours, as they stand in a time: "seven", "siódmej". Dictation
    /// writes the small numbers out, so they matter more than they look.
    let hourWords: [(pieces: [Piece], hour: Int)]
    /// And for an amount: "in zwei Stunden".
    let countWords: [(pieces: [Piece], hour: Int)]
    /// "Two minutes", "two hours", "two days" and "two weeks" where that is one
    /// word: ساعتين.
    let pairs: [(pieces: [Piece], unit: Kind)]
    /// Letters written onto the front of a word: Arabic's "and", "in", "the".
    let clitics: [String]

    // MARK: - One per language

    private static let cache = Cache()

    /// The lexicon for an app language, or nil for English and for a language
    /// there are no words for.
    static func of(_ code: String) -> AskLexicon? {
        guard let source = source[code] else { return nil }
        return cache.lexicon(code) { AskLexicon(code: code, source: source) }
    }

    /// Parsing a block costs a fraction of a millisecond, and a question asks
    /// for the same one or two every time.
    private final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        private var built: [String: AskLexicon] = [:]

        func lexicon(_ code: String, make: () -> AskLexicon) -> AskLexicon {
            lock.withLock {
                if let known = built[code] { return known }
                let made = make()
                built[code] = made
                return made
            }
        }
    }

    private init(code: String, source: String) {
        self.code = code
        let isUnspaced = ["ja", "zh-Hans", "zh-Hant", "th"].contains(code)
        self.isUnspaced = isUnspaced
        clitics = switch code {
        case "ar": ["و", "ف", "ب", "ك", "ل", "ال", "وال", "بال", "كال", "فال", "لل", "ول", "وب", "ولل"]
        case "he": ["ו", "ה", "ב", "ל", "מ", "ש", "כ", "וה", "ול", "וב", "ומ", "שה", "מה", "לכ"]
        default: []
        }

        var entries: [Entry] = []
        var templates: [Kind: [Template]] = [:]
        var hours: [(pieces: [Piece], hour: Int)] = [], counts = hours
        var pairs: [(pieces: [Piece], unit: Kind)] = []
        for statement in source.split(whereSeparator: { $0 == ";" || $0.isNewline }) {
            guard let equals = statement.firstIndex(of: "=") else { continue }
            let name = statement[..<equals].trimmingCharacters(in: .whitespaces)
            let items = statement[statement.index(after: equals)...]
                .split(separator: "|")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            // "hours=one|two|…", in order, with a slash between two ways to
            // write the same number.
            if name == "hours" || name == "count" {
                let words = items.enumerated().flatMap { index, item in
                    item.split(separator: "/").map { (pieces: Self.pieces(String($0), code: code, isUnspaced: isUnspaced), hour: index + 1) }
                }
                if name == "hours" { hours = words } else { counts = words }
                continue
            }
            if name == "pair" {
                pairs = zip(items, [Kind.min, .hr, .dy, .wk]).map { (Self.pieces($0, code: code, isUnspaced: isUnspaced), $1) }
                continue
            }
            guard let kind = Kind(rawValue: name) else {
                assertionFailure("AskLexicon \(code): no kind called \(name)")
                continue
            }
            for item in items {
                if kind == .remind || kind == .event || kind == .tick {
                    templates[kind, default: []].append(Self.template(item, code: code, isUnspaced: isUnspaced))
                } else {
                    let isOwn = item.hasPrefix("!")
                    let pieces = Self.pieces(isOwn ? String(item.dropFirst()) : item, code: code, isUnspaced: isUnspaced)
                    if !pieces.isEmpty { entries.append(Entry(kind: kind, pieces: pieces, isOwn: isOwn)) }
                }
            }
        }
        // "Meu peso" says whose it is as plainly as "!peso" does.
        let owners = entries.filter { $0.kind == .mine }.map(\.pieces)
        let topics: Set<Kind> = [.cal, .rem, .late, .sleep, .move, .heart, .weight, .gym, .on]
        for index in entries.indices where topics.contains(entries[index].kind) {
            let pieces = entries[index].pieces
            if owners.contains(where: { owner in
                owner.count < pieces.count && pieces.indices.contains { pieces[$0...].starts(with: owner) }
            }) { entries[index].isOwn = true }
        }
        // Longest first everywhere, so "day after tomorrow" is never read as
        // "tomorrow", and "remind me to" is tried before "remind me". Among
        // equals, the one that says whose it is, and then the order they are
        // written in.
        func longestFirst<T>(_ items: [T], _ length: (T) -> Int) -> [T] {
            items.enumerated()
                .sorted { (length($0.element), -$0.offset) > (length($1.element), -$1.offset) }
                .map(\.element)
        }
        self.entries = longestFirst(entries) { $0.pieces.count * 2 + ($0.isOwn ? 1 : 0) }
        self.templates = templates.mapValues { longestFirst($0, \.fixedCount) }
        hourWords = longestFirst(hours) { $0.pieces.count }
        countWords = longestFirst(counts) { $0.pieces.count }
        self.pairs = pairs
    }

    private static func pieces(_ text: String, code: String, isUnspaced: Bool) -> [Piece] {
        var result: [Piece] = []
        for word in text.split(separator: " ") {
            if word == "…" {
                result.append(Piece(text: "", isGap: true))
                continue
            }
            let isPrefix = word.hasSuffix("*")
            let units = units(in: String(isPrefix ? word.dropLast() : word), code: code, isUnspaced: isUnspaced)
            for (index, unit) in units.enumerated() {
                result.append(Piece(text: unit.text, isPrefix: isPrefix && index == units.count - 1))
            }
        }
        return result
    }

    private static func template(_ text: String, code: String, isUnspaced: Bool) -> Template {
        var text = text
        let isAmbiguous = text.hasPrefix("?"), isBare = text.hasPrefix("@"), isAbout = text.hasPrefix("~")
        if isAmbiguous || isBare || isAbout { text.removeFirst() }
        var ending: String?
        if let open = text.firstIndex(of: "{"), let close = text[open...].firstIndex(of: "}"), text.index(after: open) < close {
            ending = fold(String(text[text.index(after: open)..<close]))
            text.replaceSubrange(open...close, with: "{}")
        }
        let parts = text.components(separatedBy: "{}").map { pieces($0, code: code, isUnspaced: isUnspaced) }
        return Template(
            before: parts.first ?? [],
            between: parts.count > 2 ? parts[1] : nil,
            after: parts.count > 1 ? parts[parts.count - 1] : [],
            ending: ending,
            isAmbiguous: isAmbiguous,
            isBare: isBare,
            isAbout: isAbout
        )
    }

    // MARK: - Text, cut the way the words are

    /// One word of what somebody typed — or one character, in a language that
    /// does not put spaces between words — and where it stood.
    struct Unit: Sendable, Equatable {
        /// Lower-cased and with its accents off, for matching only.
        var text: String
        /// Where it is in the text as typed, which is what a title is cut from.
        var range: Range<String.Index>
        var number: Int?
        /// The 30 of "9:30".
        var minute: Int?
        /// Written "9.30", which is also how half of Europe writes a date.
        var usesStop = false
    }

    func units(in text: String) -> [Unit] { Self.units(in: text, code: code, isUnspaced: isUnspaced) }

    static func units(in text: String, code: String, isUnspaced: Bool) -> [Unit] {
        var units: [Unit] = []
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if digit(character) != nil {
                let (unit, end) = number(in: text, from: index)
                units.append(unit)
                index = end
            } else if isWordCharacter(character) {
                var end = text.index(after: index)
                if !(isUnspaced && isUnspacedScript(character)) {
                    while end < text.endIndex, isWordCharacter(text[end]), digit(text[end]) == nil,
                          !(isUnspaced && isUnspacedScript(text[end])) {
                        end = text.index(after: end)
                    }
                }
                units.append(Unit(text: fold(String(text[index..<end]), keepingAccents: code == "vi"), range: index..<end))
                index = end
            } else {
                index = text.index(after: index)
            }
        }
        return units
    }

    private static func isWordCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character.unicodeScalars.allSatisfy { $0.properties.generalCategory == .nonspacingMark || $0.properties.generalCategory == .spacingMark }
    }

    private static func isUnspacedScript(_ character: Character) -> Bool {
        guard let value = character.unicodeScalars.first?.value else { return false }
        return switch value {
        case 0x0E00...0x0E7F, 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0xFF66...0xFF9F: true
        default: false
        }
    }

    /// 0–9 in any script's digits: "9", "٩", "९", "９".
    private static func digit(_ character: Character) -> Int? {
        guard character.isNumber, character.unicodeScalars.count == 1,
              character.unicodeScalars.first?.properties.generalCategory == .decimalNumber,
              let value = character.wholeNumberValue, (0...9).contains(value) else { return nil }
        return value
    }

    /// "9", "9:30" and "9.30" — but not "25.12.2026", which is a date, and not
    /// the first two digits of a longer number.
    private static func number(in text: String, from start: String.Index) -> (Unit, String.Index) {
        func run(_ from: String.Index) -> (value: Int, count: Int, end: String.Index) {
            var value = 0, count = 0, at = from
            while at < text.endIndex, let next = digit(text[at]) {
                if count < 9 { value = value * 10 + next }
                count += 1
                at = text.index(after: at)
            }
            return (value, count, at)
        }
        let whole = run(start)
        var unit = Unit(text: String(whole.value), range: start..<whole.end, number: whole.value)
        var end = whole.end
        if whole.count <= 2, end < text.endIndex, ":.：".contains(text[end]) {
            let rest = run(text.index(after: end))
            let goesOn = rest.end < text.endIndex && ":.".contains(text[rest.end])
                && text.index(after: rest.end) < text.endIndex && digit(text[text.index(after: rest.end)]) != nil
            if rest.count == 2, rest.value < 60, whole.value < 24, !goesOn {
                unit.minute = rest.value
                unit.usesStop = text[whole.end] == "."
                unit.range = start..<rest.end
                unit.text += ":" + (rest.value < 10 ? "0" : "") + String(rest.value)
                end = rest.end
            }
        }
        return (unit, end)
    }

    /// What two spellings of one word have in common.
    ///
    /// Accents go, because half of a phone's typing is without them: "uberfallig",
    /// "manana". Vietnamese keeps them — "ngủ" is sleep and "ngữ" is language.
    /// The rest are letters people write two ways: German ß, Danish ø, Turkish ı,
    /// the Arabic alefs, ta marbuta and vowel signs, Hebrew points, Hindi's nukta.
    static func fold(_ text: String, keepingAccents: Bool = false) -> String {
        let lowered = text.precomposedStringWithCompatibilityMapping.lowercased()
        guard !keepingAccents else { return lowered.precomposedStringWithCanonicalMapping }
        var result = String.UnicodeScalarView()
        for scalar in lowered.decomposedStringWithCanonicalMapping.unicodeScalars {
            switch scalar.value {
            case 0x0300...0x036F, 0x0591...0x05C7, 0x0640, 0x064B...0x065F, 0x0670, 0x093C: continue
            case 0x00DF: result.append(contentsOf: "ss".unicodeScalars)
            case 0x00E6: result.append(contentsOf: "ae".unicodeScalars)
            case 0x0153: result.append(contentsOf: "oe".unicodeScalars)
            case 0x00F8: result.append("o")
            case 0x0111: result.append("d")
            case 0x0131: result.append("i")
            case 0x0142: result.append("l")
            case 0x03C2: result.append("σ")
            case 0x0629: result.append("ه")
            case 0x0649: result.append("ي")
            case 0x0671: result.append("ا")
            case 0x0901: result.append("ं")
            default: result.append(scalar)
            }
        }
        return String(result).precomposedStringWithCanonicalMapping
    }

    // MARK: - Finding words

    struct Hit: Sendable, Equatable {
        var kind: Kind
        var units: Range<Int>
        var isOwn: Bool
    }

    func matches(_ piece: Piece, _ unit: Unit) -> Bool {
        guard unit.number == nil else { return false }
        func same(_ word: Substring) -> Bool { piece.isPrefix ? word.hasPrefix(piece.text) : word == piece.text }
        if same(Substring(unit.text)) { return true }
        return clitics.contains { unit.text.count > $0.count + 1 && unit.text.hasPrefix($0) && same(unit.text.dropFirst($0.count)) }
    }

    /// Whether these pieces stand at `start`, one after the other.
    func matches(_ pieces: [Piece], in units: [Unit], at start: Int) -> Bool {
        guard start >= 0, start + pieces.count <= units.count else { return false }
        return pieces.indices.allSatisfy { matches(pieces[$0], units[start + $0]) }
    }

    /// Every known word in the text, left to right, the longest at each place,
    /// and what is left over.
    ///
    /// - Parameter kinds: the kinds to look for, or nil for all but the ones
    ///   that only mean something inside a command or an answer.
    func scan(_ units: [Unit], for kinds: Set<Kind>? = nil) -> (hits: [Hit], rest: [Int]) {
        let wanted = kinds ?? Self.questionKinds
        var hits: [Hit] = []
        var rest: [Int] = []
        var index = 0
        while index < units.count {
            // Entries are longest first; among equals the first listed wins.
            if let entry = entries.first(where: { wanted.contains($0.kind) && matches($0.pieces, in: units, at: index) }) {
                hits.append(Hit(kind: entry.kind, units: index..<(index + entry.pieces.count), isOwn: entry.isOwn))
                index += entry.pieces.count
            } else {
                rest.append(index)
                index += 1
            }
        }
        return (hits, rest)
    }

    static let questionKinds: Set<Kind> = [
        .cal, .rem, .late, .sleep, .move, .heart, .weight, .gym, .myday, .myweek, .on, .mine, .ask, .make, .fill,
        .today, .tonight, .tomorrow, .after, .week, .next, .past, .sun, .mon, .tue, .wed, .thu, .fri, .sat
    ]
    static let weekdays: [Kind] = [.sun, .mon, .tue, .wed, .thu, .fri, .sat]

    /// The longest entry of `kind` standing at `index`, as how many units it takes.
    func length(of kind: Kind, in units: [Unit], at index: Int) -> Int? {
        entries.first { $0.kind == kind && matches($0.pieces, in: units, at: index) }?.pieces.count
    }

    /// The weekday standing at `index`, and whether the word itself means every
    /// week.
    func weekday(in units: [Unit], at index: Int) -> (kind: Kind, length: Int, isEveryWeek: Bool)? {
        entries.first { Self.weekdays.contains($0.kind) && matches($0.pieces, in: units, at: index) }
            .map { ($0.kind, $0.pieces.count, $0.isOwn) }
    }

    /// Every unit that is part of a `name`.
    func names(in units: [Unit]) -> Set<Int> {
        var covered: Set<Int> = []
        var index = 0
        while index < units.count {
            let length = length(of: .name, in: units, at: index) ?? 0
            covered.formUnion(index..<(index + length))
            index += max(1, length)
        }
        return covered
    }

    func has(_ kind: Kind, in units: [Unit]) -> Bool {
        units.indices.contains { length(of: kind, in: units, at: $0) != nil }
    }

    // MARK: - What a brain claims

    /// Whether a sentence says Pocketd made a change: one of the `claim`
    /// phrases, and the calendar or the reminders named beside it unless the
    /// phrase says so by itself. "Ich habe den Text erstellt" is not one.
    ///
    /// - Parameter hasRead: Whether the answer was written from something just
    ///   read, where "kein Termin eingetragen" is true.
    func claimsAChange(_ sentence: String, hasRead: Bool) -> Bool {
        let units = units(in: sentence)
        guard units.count > 1 || isUnspaced else { return false }
        let namesOne = has(.rem, in: units) || has(.cal, in: units)
        return entries.contains { entry in
            (entry.kind == .claim || (entry.kind == .done && !hasRead)) && (entry.isOwn || namesOne) && units.indices.contains { end(of: entry.pieces[...], in: units, from: $0) != nil }
        }
    }

    /// The longest entry of `kind` anywhere in the text, gaps and all.
    func longest(_ kind: Kind, in units: [Unit]) -> Range<Int>? {
        entries.lazy.filter { $0.kind == kind }
            .flatMap { entry in units.indices.compactMap { start in self.end(of: entry.pieces[...], in: units, from: start).map { start..<$0 } } }
            .max { $0.count < $1.count }
    }

    /// Where `pieces` end when they start at `start`, or nil when they are not
    /// there. `…` stands for up to eight words: German puts everything it added
    /// between "habe" and "hinzugefügt".
    private func end(of pieces: ArraySlice<Piece>, in units: [Unit], from start: Int) -> Int? {
        guard let first = pieces.first else { return start }
        let rest = pieces.dropFirst()
        if first.isGap { return (start...(start + 8)).lazy.compactMap { self.end(of: rest, in: units, from: $0) }.first }
        guard start < units.count, matches(first, units[start]) else { return nil }
        return end(of: rest, in: units, from: start + 1)
    }
}
