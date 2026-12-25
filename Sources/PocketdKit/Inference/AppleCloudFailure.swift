import Foundation

/// Only these reasons cross from a PCC request to the screen. Apple's error
/// descriptions, refusal explanations and metadata can contain the prompt.
public enum AppleCloudFailure: Sendable, Equatable {
    case unavailable, notReady, network, serviceUnavailable
    case limitReached(reset: Date?)
    case busy, timedOut, refused, unsupportedLanguage, contextExceeded, other

    public init?(blocking status: AppleCloudStatus) {
        switch status {
        case .available, .approachingLimit: return nil
        case .unavailable: self = .unavailable
        case .notReady: self = .notReady
        case let .limitReached(reset): self = .limitReached(reset: reset)
        }
    }

    public var diagnosticCode: String {
        switch self {
        case .unavailable: "pcc.unavailable"
        case .notReady: "pcc.notReady"
        case .network: "pcc.network"
        case .serviceUnavailable: "pcc.serviceUnavailable"
        case .limitReached: "pcc.limitReached"
        case .busy: "pcc.busy"
        case .timedOut: "pcc.timedOut"
        case .refused: "pcc.refused"
        case .unsupportedLanguage: "pcc.unsupportedLanguage"
        case .contextExceeded: "pcc.contextExceeded"
        case .other: "pcc.other"
        }
    }

    func sentence(afterWrite: Bool) -> String {
        let cause: String
        let action: String
        switch self {
        case .unavailable:
            cause = String(localized: "Apple Private Cloud Compute isn't available here.", bundle: .module, comment: "Button label · AppleCloudFailure")
            action = String(localized: "Choose an on-device brain.", bundle: .module, comment: "Button label · AppleCloudFailure")
        case .notReady:
            cause = String(localized: "Apple Private Cloud Compute isn't ready on this iPhone yet.", bundle: .module, comment: "AppleCloudFailure")
            action = String(localized: "Try later or choose an on-device brain.", bundle: .module, comment: "AppleCloudFailure")
        case .serviceUnavailable:
            cause = String(localized: "Apple Private Cloud Compute is temporarily unavailable.", bundle: .module, comment: "AppleCloudFailure")
            action = String(localized: "Try later or choose an on-device brain.", bundle: .module, comment: "AppleCloudFailure")
        case .network:
            cause = String(localized: "Pocketd couldn't reach Apple Private Cloud Compute.", bundle: .module, comment: "AppleCloudFailure")
            action = String(localized: "Check your internet connection or choose an on-device brain.", bundle: .module, comment: "AppleCloudFailure")
        case let .limitReached(reset):
            cause = String(localized: "You've reached today's Apple Private Cloud Compute limit.", bundle: .module, comment: "AppleCloudFailure")
                + (reset.map { Format.closed(String(localized: " It resets \($0.formatted(date: .abbreviated, time: .shortened)).", bundle: .module, comment: "AppleCloudFailure · FRAGMENT: joined with other words at runtime")) } ?? "")
            action = String(localized: "Wait for it to reset or choose an on-device brain.", bundle: .module, comment: "AppleCloudFailure")
        case .busy:
            cause = String(localized: "Apple Private Cloud Compute is busy.", bundle: .module, comment: "AppleCloudFailure")
            action = String(localized: "Try later or choose an on-device brain.", bundle: .module, comment: "AppleCloudFailure")
        case .timedOut:
            cause = String(localized: "Apple Private Cloud Compute didn't answer in time.", bundle: .module, comment: "AppleCloudFailure")
            action = String(localized: "Try later or choose an on-device brain.", bundle: .module, comment: "AppleCloudFailure")
        case .refused:
            cause = String(localized: "Apple Private Cloud Compute declined this request.", bundle: .module, comment: "AppleCloudFailure")
            action = String(localized: "Try rephrasing your question.", bundle: .module, comment: "AppleCloudFailure")
        case .unsupportedLanguage:
            cause = String(localized: "Apple Private Cloud Compute can't answer in this language.", bundle: .module, comment: "AppleCloudFailure")
            action = String(localized: "Try another language or choose an on-device brain.", bundle: .module, comment: "AppleCloudFailure")
        case .contextExceeded:
            cause = String(localized: "This conversation got too long.", bundle: .module, comment: "AppleCloudFailure")
            action = String(localized: "Start a new chat to keep going.", bundle: .module, comment: "AppleCloudFailure")
        case .other:
            cause = String(localized: "Apple Private Cloud Compute couldn't finish this reply.", bundle: .module, comment: "AppleCloudFailure")
            action = String(localized: "Try later or choose an on-device brain.", bundle: .module, comment: "AppleCloudFailure")
        }
        // A failed narration does not roll back an EventKit write. In
        // particular, don't advise simply retrying a change after a disconnect.
        return cause + " " + (afterWrite ? String(localized: "Check your calendar or reminders before asking for the change again.", bundle: .module, comment: "AppleCloudFailure") : action)
    }
}
