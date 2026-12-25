import Foundation

/// The language Pocketd is drawn in, and what a brain is told about it.
public enum AppLanguage {

    /// The localization in use: "de", "pt-BR", "zh-Hans", or "en".
    ///
    /// The bundle's own answer rather than `Locale.current`: a phone in Welsh
    /// is reading Pocketd in English, and an answer in Welsh under English
    /// labels is not what anybody asked for.
    public static var current: String {
        pretend ?? Bundle.main.preferredLocalizations.first.flatMap(code(for:)) ?? "en"
    }

    /// Whether Pocketd is in English, where sentences put together from parts
    /// keep the shape they were written in.
    public static var isEnglish: Bool { current == "en" }

    /// The language as a locale, for what the system puts together: a list, a
    /// word in capitals. Not `Locale.current`, which follows the region and can
    /// be in another language than the words around it.
    public static var locale: Locale { Locale(identifier: current) }

    /// The marks this language writes with, for the few sentences code has to
    /// put together itself. Whole sentences carry their own in the catalogue.
    struct Marks: Equatable {
        /// Between a greeting and a name.
        var comma = ", "
        /// Between clauses, up to the last one, which "%@, and %@" joins.
        /// Japanese and Korean start a new sentence there, as that pair does.
        var clause = ", "
        /// The full stop. Thai has none.
        var stop = "."
        /// Between what was counted and the count.
        var colon = ": "
        /// Between two sentences.
        var gap = " "
    }

    static var marks: Marks {
        switch current {
        case "ja": Marks(comma: "、", clause: "。", stop: "。", colon: "：", gap: "")
        case "zh-Hans", "zh-Hant": Marks(comma: "，", clause: "，", stop: "。", colon: "：", gap: "")
        case "ko": Marks(clause: ". ")
        case "ar": Marks(comma: "، ", clause: "، ")
        case "fr": Marks(colon: "\u{00A0}: ")
        case "hi": Marks(stop: "।")
        case "th": Marks(comma: " ", clause: " ", stop: "")
        default: Marks()
        }
    }

    /// A language for a test to say the app is in. Set nowhere else: a process
    /// has one language, and it does not change while the app runs.
    @TaskLocal static var pretend: String?

    /// The languages somebody may type a question in: the app's, then the ones
    /// they told iOS they read. A phone set to English and Hindi asks in both.
    public static var spoken: [String] {
        var seen: Set<String> = []
        return ([current] + Locale.preferredLanguages.compactMap(code(for:))).filter { seen.insert($0).inserted }
    }

    /// Every localization, with its name in English and in itself.
    static let names: [String: (english: String, own: String)] = [
        "ar": ("Arabic", "العربية"), "ca": ("Catalan", "català"), "cs": ("Czech", "čeština"),
        "da": ("Danish", "dansk"), "de": ("German", "Deutsch"), "el": ("Greek", "Ελληνικά"),
        "en": ("English", "English"), "es": ("Spanish", "español"), "fi": ("Finnish", "suomi"),
        "fr": ("French", "français"), "he": ("Hebrew", "עברית"), "hi": ("Hindi", "हिन्दी"),
        "hr": ("Croatian", "hrvatski"), "hu": ("Hungarian", "magyar"), "id": ("Indonesian", "Bahasa Indonesia"),
        "it": ("Italian", "italiano"), "ja": ("Japanese", "日本語"), "ko": ("Korean", "한국어"),
        "ms": ("Malay", "Bahasa Melayu"), "nb": ("Norwegian", "norsk bokmål"), "nl": ("Dutch", "Nederlands"),
        "pl": ("Polish", "polski"), "pt-BR": ("Brazilian Portuguese", "português do Brasil"),
        "pt-PT": ("European Portuguese", "português de Portugal"), "ro": ("Romanian", "română"),
        "ru": ("Russian", "русский"), "sk": ("Slovak", "slovenčina"), "sv": ("Swedish", "svenska"),
        "th": ("Thai", "ไทย"), "tr": ("Turkish", "Türkçe"), "uk": ("Ukrainian", "українська"),
        "vi": ("Vietnamese", "Tiếng Việt"), "zh-Hans": ("Simplified Chinese", "简体中文"),
        "zh-Hant": ("Traditional Chinese", "繁體中文")
    ]

    /// The localization a language identifier belongs to — "de-AT" is "de",
    /// "zh-HK" is "zh-Hant" — or nil for a language Pocketd is not in.
    static func code(for identifier: String) -> String? {
        let language = Locale.Language(identifier: identifier)
        guard let base = language.languageCode?.identifier else { return nil }
        switch base {
        case "zh":
            let script = Locale.Language(identifier: language.maximalIdentifier).script?.identifier
            return script == "Hant" ? "zh-Hant" : "zh-Hans"
        case "pt":
            let region = language.region?.identifier
            return region == nil || region == "BR" ? "pt-BR" : "pt-PT"
        case "no", "nn": return "nb"
        case "iw": return "he"
        case "in": return "id"
        default: return names[base] == nil ? nil : base
        }
    }

    /// The line that brings an answer back in the app's language, or nil in
    /// English, whose prompts stay exactly as they were.
    ///
    /// Measured on Apple's model (macOS 27.2), with the day already read and
    /// English instructions around it: German, Japanese, French, Turkish and
    /// Korean each answered in their own language three times out of three, and
    /// as reliably when the question itself was in English. Without the line,
    /// an English question on a German or a Turkish phone was answered in
    /// English. The exception at the end is for "write it in English", which
    /// somebody may well ask for.
    public static func replyLine(_ language: String = current) -> String? {
        guard language != "en", let name = names[language] else { return nil }
        return "Answer in \(name.english) (\(name.own)), unless the question asks for another language."
    }

    /// The same messages with that line at the end of the system turn.
    ///
    /// Its own paragraph, so `PromptEcho` knows it for an instruction if a
    /// small brain reads it back.
    public static func askingForReply(in language: String = current, _ messages: [ChatMessage]) -> [ChatMessage] {
        guard let line = replyLine(language) else { return messages }
        guard let index = messages.firstIndex(where: { $0.role == .system }) else {
            return [.system(line)] + messages
        }
        var updated = messages
        updated[index].content += "\n\n" + line
        return updated
    }
}
