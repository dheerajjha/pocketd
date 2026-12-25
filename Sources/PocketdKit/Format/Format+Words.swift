import Foundation

/// Words put together, in the app's language. Apart from `Format` because the
/// widget compiles that file by itself, without `AppLanguage`.
extension Format {

    /// `Calendar`, `Calendar and Reminders`, `Calendar, Reminders and Health`.
    ///
    /// English the way Pocketd writes it, without the comma `en_US` puts before
    /// "and". Every other language the way the system writes a list in it:
    /// "and" is a word like any other, and a list joined by hand is how a German
    /// notification came to say "and".
    public static func list(_ items: [String]) -> String {
        guard items.count > 1 else { return items.first ?? "" }
        guard AppLanguage.isEnglish else {
            return items.formatted(.list(type: .and, width: .standard).locale(AppLanguage.locale))
        }
        return items.dropLast().joined(separator: ", ") + " and " + items[items.count - 1]
    }

    /// A sentence with one full stop at its end, where a date that ends in one
    /// met the sentence's own: "für Sa. 26. Dez..", "a las 5:00 p.m..".
    public static func closed(_ sentence: String) -> String {
        sentence.hasSuffix("..") && !sentence.hasSuffix("...") ? String(sentence.dropLast()) : sentence
    }
}
