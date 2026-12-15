import Foundation
import MetricKit
import PocketdKit

/// Crash, hang and exit reports from iOS, passed on as usage events.
///
/// The reports are Apple's. iOS makes them for every app, and MetricKit hands
/// an app its own after a later launch. So there is no crash-reporting SDK in
/// here, nothing that watches the process, and nothing to install before a
/// crash can be seen.
///
/// This type only copies Apple's values into `SystemReport`. What may be sent
/// is decided there, and once-only delivery and the switch are
/// `ProductAnalytics`'s, because both can be tested in the package and nothing
/// in this target can. `CrashReportingSourceTests` reads this file to check
/// the part no test can run.
///
/// Apple marks these classes for a later deprecation in favour of
/// `MetricManager`, which needs iOS 27. They stay while the app supports
/// iOS 17.
final class CrashReporting: NSObject, MXMetricManagerSubscriber, Sendable {
    private let deliver: @MainActor @Sendable ([SystemReport]) -> Void

    /// Off the main thread, because joining MetricKit talks to a system service
    /// and nothing on screen waits for it. One queue for both directions, so a
    /// switch flicked off and on ends up on.
    private static let queue = DispatchQueue(label: "pocketd.crash-reports", qos: .utility)

    init(deliver: @escaping @MainActor @Sendable ([SystemReport]) -> Void) {
        self.deliver = deliver
    }

    func start() { Self.queue.async { MXMetricManager.shared.add(self) } }
    func stop() { Self.queue.async { MXMetricManager.shared.remove(self) } }

    // MARK: - MXMetricManagerSubscriber, called on a background queue

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let ownBinary = Bundle.main.object(forInfoDictionaryKey: "CFBundleExecutable") as? String
        var reports: [SystemReport] = []
        for payload in payloads {
            let period = ReportPeriod(start: payload.timeStampBegin, end: payload.timeStampEnd)
            for (index, crash) in (payload.crashDiagnostics ?? []).enumerated() {
                reports.append(.crash(CrashReport(
                    period: period,
                    source: Self.source(crash.metaData),
                    exceptionType: crash.exceptionType?.intValue,
                    exceptionCode: crash.exceptionCode?.intValue,
                    signal: crash.signal?.intValue,
                    ending: CrashEnding(sentence: crash.terminationReason),
                    stack: CrashStack(json: crash.callStackTree.jsonRepresentation(), ownBinary: ownBinary)
                ), index: index))
            }
            for (index, hang) in (payload.hangDiagnostics ?? []).enumerated() {
                reports.append(.hang(HangReport(
                    period: period,
                    source: Self.source(hang.metaData),
                    seconds: hang.hangDuration.converted(to: .seconds).value
                ), index: index))
            }
        }
        hand(over: reports)
    }

    func didReceive(_ payloads: [MXMetricPayload]) {
        hand(over: payloads.compactMap { payload in
            guard let exits = payload.applicationExitMetrics else { return nil }
            let foreground = exits.foregroundExitData
            let background = exits.backgroundExitData
            return .exits(ExitReport(
                period: ReportPeriod(start: payload.timeStampBegin, end: payload.timeStampEnd),
                // A day is worth sending even if iOS doesn't say whose it is.
                source: payload.metaData.map(Self.source) ?? ReportSource(build: "", system: "", isTestFlight: false),
                includesSeveralVersions: payload.includesMultipleApplicationVersions,
                foreground: [
                    .normal: Int(foreground.cumulativeNormalAppExitCount),
                    .memoryLimit: Int(foreground.cumulativeMemoryResourceLimitExitCount),
                    .badAccess: Int(foreground.cumulativeBadAccessExitCount),
                    .abnormal: Int(foreground.cumulativeAbnormalExitCount),
                    .illegalInstruction: Int(foreground.cumulativeIllegalInstructionExitCount),
                    .watchdog: Int(foreground.cumulativeAppWatchdogExitCount),
                ],
                background: [
                    .normal: Int(background.cumulativeNormalAppExitCount),
                    .memoryLimit: Int(background.cumulativeMemoryResourceLimitExitCount),
                    .cpuLimit: Int(background.cumulativeCPUResourceLimitExitCount),
                    .memoryPressure: Int(background.cumulativeMemoryPressureExitCount),
                    .badAccess: Int(background.cumulativeBadAccessExitCount),
                    .abnormal: Int(background.cumulativeAbnormalExitCount),
                    .illegalInstruction: Int(background.cumulativeIllegalInstructionExitCount),
                    .watchdog: Int(background.cumulativeAppWatchdogExitCount),
                    .fileLock: Int(background.cumulativeSuspendedWithLockedFileExitCount),
                    .taskTimeout: Int(background.cumulativeBackgroundTaskAssertionTimeoutExitCount),
                ]
            ))
        })
    }

    private static func source(_ metaData: MXMetaData) -> ReportSource {
        ReportSource(
            build: metaData.applicationBuildVersion,
            system: metaData.osVersion,
            isTestFlight: metaData.isTestFlightApp
        )
    }

    private func hand(over reports: [SystemReport]) {
        guard !reports.isEmpty else { return }
        Task { @MainActor [deliver] in deliver(reports) }
    }
}
