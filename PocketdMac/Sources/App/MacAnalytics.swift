import Foundation
import Mixpanel
import OSLog
import PocketdKit
import Security

/// Where the Mac app's events go: the iPhone app's project, set up by its own code (`MixpanelAnalytics`), each event saying
/// it came from the Mac.
struct MacAnalytics: AnalyticsSink {
    private let shared = MixpanelAnalytics()

    /// A Mac receipt has the same name wherever the app came from, so TestFlight is told by who signed it.
    private static let environment: AnalyticsInstallEnvironment = isTestFlight ? .sandbox : .appStore

    func record(_ event: AnalyticsEvent) { send(event, context: nil) }
    func record(_ event: AnalyticsEvent, context: AnalyticsContext) { send(event, context: context) }
    func stopAndForget() { shared.stopAndForget() }
    func resume() { shared.resume() }

    private func send(_ event: AnalyticsEvent, context: AnalyticsContext?) {
        let values = MacEventProperties.values(for: event, environment: Self.environment, context: context)
        Mixpanel.mainInstance().track(event: event.name, properties: values.mapValues { value -> MixpanelType in
            switch value {
            case let .string(text): text
            case let .int(number): number
            case let .double(number): number
            case let .bool(flag): flag
            }
        })
    }

    private static var isTestFlight: Bool {
        var code: SecCode?
        var requirement: SecRequirement?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(
                "anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.25.1]" as CFString, [], &requirement
              ) == errSecSuccess
        else { return false }
        return SecCodeCheckValidity(code, [], requirement) == errSecSuccess
    }
}

/// What a Debug build has instead: a line in the log, and no code that could send anything.
struct LoggedAnalytics: AnalyticsSink {
    private static let log = Logger(subsystem: "dev.pocketd.app", category: "analytics")

    func record(_ event: AnalyticsEvent) { write(event, context: nil) }
    func record(_ event: AnalyticsEvent, context: AnalyticsContext) { write(event, context: context) }
    func stopAndForget() { Self.log.debug("sharing off") }
    func resume() { Self.log.debug("sharing on") }

    private func write(_ event: AnalyticsEvent, context: AnalyticsContext?) {
        let values = MacEventProperties.values(for: event, environment: .debug, context: context)
        let line = values.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
        Self.log.debug("\(event.name, privacy: .public) \(line, privacy: .public)")
    }
}
