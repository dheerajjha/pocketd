import Foundation

/// How one request in the log is said on the phone.
///
/// The log is the one place someone can check what another device has been
/// asking this phone for, so it has to be readable by whoever owns the phone —
/// not only by whoever wrote the client. "POST /api/chat · 503" is the wire's
/// account of it; "Question · Busy" is the same fact for the person holding
/// the phone. The raw path and status stay on the entry for anything that
/// wants them.
public extension RequestLogEntry {
    /// What the other device asked for, in a word or two.
    var requestKind: String {
        switch path {
        case "/v1/chat/completions", "/v1/completions", "/api/chat", "/api/generate":
            String(localized: "Question", bundle: .module, comment: "RequestLogPresentation")
        case "/pair":
            String(localized: "Pairing", bundle: .module, comment: "RequestLogPresentation")
        case "/", "/chat", "/setup":
            String(localized: "Chat page", bundle: .module, comment: "RequestLogPresentation")
        case "/health", "/api/version":
            String(localized: "Status check", bundle: .module, comment: "RequestLogPresentation")
        case "/api/pull", "/api/models/add":
            String(localized: "Brain download", bundle: .module, comment: "RequestLogPresentation")
        case "/api/search", "/api/search/files":
            String(localized: "Brain search", bundle: .module, comment: "RequestLogPresentation")
        case _ where path.hasPrefix("/v1/models") || ["/api/tags", "/api/ps", "/api/show", "/api/catalogue"].contains(path):
            String(localized: "Brain list", bundle: .module, comment: "RequestLogPresentation")
        case "/v1/embeddings", "/api/embed", "/api/embeddings":
            String(localized: "Unsupported request", bundle: .module, comment: "RequestLogPresentation")
        default:
            String(localized: "Other request", bundle: .module, comment: "RequestLogPresentation")
        }
    }

    /// How it went, in a word or two. `nil` while a reply is still streaming.
    var outcome: String? {
        switch statusCode {
        case 0: nil
        case 200..<300: path == "/pair" ? String(localized: "Paired", bundle: .module, comment: "Status, keep short · RequestLogPresentation") : String(localized: "Answered", bundle: .module, comment: "Status, keep short · RequestLogPresentation")
        case 400: String(localized: "Not understood", bundle: .module, comment: "Status, keep short · RequestLogPresentation")
        case 401: String(localized: "Wrong key", bundle: .module, comment: "Status, keep short · RequestLogPresentation")
        case 403: path == "/pair" ? String(localized: "Wrong code", bundle: .module, comment: "Status, keep short · RequestLogPresentation") : String(localized: "Refused", bundle: .module, comment: "Status, keep short · RequestLogPresentation")
        case 404: String(localized: "Not found", bundle: .module, comment: "Status, keep short · RequestLogPresentation")
        case 413: String(localized: "Too long", bundle: .module, comment: "Status, keep short · RequestLogPresentation")
        case InferenceServer.clientClosedRequest: String(localized: "Stopped early", bundle: .module, comment: "Status, keep short · RequestLogPresentation")
        case 501: String(localized: "Not supported", bundle: .module, comment: "Status, keep short · RequestLogPresentation")
        case 503: String(localized: "Busy or paused", bundle: .module, comment: "Status, keep short · RequestLogPresentation")
        default: String(localized: "Failed", bundle: .module, comment: "RequestLogPresentation")
        }
    }

    /// Whether the outcome is worth drawing the eye to: a refusal or a
    /// failure, as opposed to an answer, a reply still on its way, or a
    /// device that simply stopped listening.
    var outcomeIsTrouble: Bool {
        statusCode >= 400 && statusCode != InferenceServer.clientClosedRequest
    }
}
