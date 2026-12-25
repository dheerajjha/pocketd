import PocketdKit

/// What the conversation says it is doing while a tool runs.
///
/// The questions it puts in somebody's mouth are `OfferedQuestion`, in
/// PocketdKit, where a test can hold each of them to the tool it is for.
enum AskChecking {
    /// Plain words for the three tools, and a plain fallback for anything else:
    /// a tool name is an implementation detail and "Running get_health_summary…"
    /// is the sentence this whole app exists not to show anybody.
    static func sentence(forTool name: String) -> String {
        switch name {
        case PersonalDataToolNames.calendar: String(localized: "Checking your calendar…", comment: "Title · AskChecking")
        case PersonalDataToolNames.reminders: String(localized: "Checking your reminders…", comment: "Title · AskChecking")
        case PersonalDataToolNames.health: String(localized: "Reading your health data…", comment: "Title · AskChecking")
        default: String(localized: "Looking that up…", comment: "Title · AskChecking")
        }
    }
}
