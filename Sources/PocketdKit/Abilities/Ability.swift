import Foundation

/// One thing the assistant can be given, as the Abilities screen lists them.
///
/// The list exists because the differentiator was invisible. Reading your
/// calendar, your reminders and your health is the single thing this app does
/// that a local-chat app cannot, and all three lived as switches two thirds of
/// the way down Settings, defaulting off, under a header nobody scrolls to.
/// Naming them in one place, with their real state beside them, is the fix.
///
/// The order is the product's claim about what this is. Assistant first, server
/// second — the same ranking `OnboardingView` already makes, for the same
/// reason: "your iPhone is the server" is the developer's answer to a
/// developer's question and it only lands for someone who already owns a laptop
/// they want to point at this phone.
public enum Ability: String, Sendable, Equatable, CaseIterable, Identifiable, Codable {
    case calendar
    case reminders
    case health
    case localServer

    public var id: String { rawValue }

    /// The row's heading.
    public var title: String {
        switch self {
        case .calendar: String(localized: "Calendar", bundle: .module, comment: "Title · Ability")
        case .reminders: String(localized: "Reminders", bundle: .module, comment: "Ability")
        case .health: String(localized: "Health", bundle: .module, comment: "Ability")
        case .localServer: String(localized: "Serve on your network", bundle: .module, comment: "Ability")
        }
    }

    /// What the assistant can actually do with it, in one plain sentence.
    ///
    /// Phrased as things a person would type, not as a description of a
    /// capability. "Read calendar" — the Settings switch's label — tells a
    /// reader what the app will do and not one thing about what they get, and a
    /// switch whose payoff is unstated is a switch that stays off.
    ///
    /// Kept under `summaryLengthLimit`, because the row truncates. That is not
    /// a guess: rewriting these to mention writing took the calendar line to 90
    /// characters and the reminders line to 116, and the Abilities screen
    /// rendered "…have new events added when y…" with the sentence cut
    /// mid-word. The two that fitted before were 77 and 67. Health was 90 and
    /// had been clipping since before any of this.
    public var summary: String {
        switch self {
        case .calendar:
            String(localized: "Ask what is on today or whether Thursday is free, and add events by asking.", bundle: .module, comment: "Explanatory text · Ability")
        case .reminders:
            String(localized: "Ask what is due or overdue, set reminders that repeat, and tick them off.", bundle: .module, comment: "Ability")
        case .health:
            String(localized: "Ask how you slept, how active you have been, or where your heart rate sits.", bundle: .module, comment: "Ability")
        case .localServer:
            // No vendor names: none may appear in the app's words, and this
            // one is a sentence a screen could print.
            String(localized: "Use Pocketd from your laptop, with the chat apps you already have.", bundle: .module, comment: "Ability")
        }
    }

    /// The longest a `summary` may be before the Abilities row truncates it.
    ///
    /// Measured rather than chosen: 77 characters rendered in full on an
    /// iPhone 17 Pro and 90 did not. Enforced by `AbilitiesCopyTests` so the
    /// next person to improve one of these sentences finds out here rather
    /// than in a screenshot.
    public static let summaryLengthLimit = 80

    /// What the user calls the thing being read, for the sentences below.
    public var noun: String {
        switch self {
        case .calendar: String(localized: "your calendar", bundle: .module, comment: "Ability · FRAGMENT: joined with other words at runtime")
        case .reminders: String(localized: "your reminders", bundle: .module, comment: "Ability · FRAGMENT: joined with other words at runtime")
        case .health: String(localized: "your health data", bundle: .module, comment: "Ability · FRAGMENT: joined with other words at runtime")
        case .localServer: String(localized: "this phone's model", bundle: .module, comment: "Ability · FRAGMENT: joined with other words at runtime")
        }
    }

    /// SF Symbol for the row. A string rather than an `Image` so this file
    /// stays buildable on Linux with the rest of the package.
    public var symbolName: String {
        switch self {
        case .calendar: "calendar"
        case .reminders: "checklist"
        case .health: "heart.text.square"
        case .localServer: "network"
        }
    }

    /// Whether this one reads something of the user's off this device.
    ///
    /// The server does not — it serves weights, and `RequestOrigin` guarantees
    /// a network caller never reaches any of the three that do. That guarantee
    /// is the reason the two kinds of ability can share one screen at all.
    public var readsPersonalData: Bool { self != .localServer }

    /// The EventKit entity this ability is, when it is one.
    ///
    /// Existing so the two abilities that already have a vocabulary keep using
    /// it: `PersonalDataAuthorization.explanation(for:)` is what the tools hand
    /// the model when a read is refused, and the screen saying something
    /// different about the same refusal is how one problem grows two wordings.
    public var entity: PersonalDataEntity? {
        switch self {
        case .calendar: .calendar
        case .reminders: .reminders
        case .health, .localServer: nil
        }
    }

    /// Where the switch that actually governs this lives, in iOS.
    ///
    /// Every one of these is a corridor and not a destination, because no app
    /// can deep-link a user to another app's privacy pane —
    /// `UIApplication.openSettingsURLString` opens this app's own page and goes
    /// no further. So the sentence names the corridor and the button opens the
    /// front door, which between them is the most honest thing available.
    public var systemSettingsPath: String? {
        switch self {
        case .calendar, .reminders: entity?.settingsPath
        case .health: String(localized: "Settings › Privacy & Security › Health › Pocketd", bundle: .module, comment: "Ability")
        case .localServer: String(localized: "Settings › Privacy & Security › Local Network › Pocketd", bundle: .module, comment: "Ability")
        }
    }

    /// Whether iOS will ever say where this ability's read grant stands.
    ///
    /// False for Health and only for Health. `HKAuthorizationStatus` describes
    /// *write* access; HealthKit deliberately refuses to report read
    /// authorization so that an app cannot tell "you refused me" apart from
    /// "you have never recorded this", which is the whole point — an app that
    /// could tell would learn that you have a diagnosis from the shape of the
    /// silence. The cost is that any UI claiming a Health state is guessing,
    /// and `AbilityState.of` is where that guess is made impossible rather than
    /// merely discouraged.
    public var grantIsReportedByOS: Bool { self != .health }
}

/// The one fact about this screen that is true of every row on it, and the
/// reason the server can sit on the same list as the other three.
///
/// Kept here rather than typed into the view because it is a claim about
/// `RequestOrigin.mayReachPersonalData`, and a claim about code belongs next to
/// something that can be tested against it.
public let abilityNetworkExclusionNote =
    String(localized: "Requests that arrive over the network never reach your calendar, reminders or health data, and can never change them. Only the assistant on this phone can, and only while you are using it — scheduled tasks read but never write.", bundle: .module, comment: "Explanatory text · Ability")
