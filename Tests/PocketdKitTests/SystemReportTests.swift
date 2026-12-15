import Foundation
import Testing
@testable import PocketdKit

/// One of each report, shaped like the ones iOS delivers.
enum SystemReportSamples {
    static let period = ReportPeriod(start: Date(timeIntervalSince1970: 1_797_000_000), end: Date(timeIntervalSince1970: 1_797_086_400))
    static let source = ReportSource(build: "1797150675", system: "iPhone OS 27.2.1 (24B156)", isTestFlight: false)

    /// A watchdog kill: two threads, and the second is the one that was stuck.
    static let tree = Data(#"""
    { "callStackPerThread": true, "callStacks": [
      { "threadAttributed": false, "callStackRootFrames": [
        { "binaryName": "libsystem_kernel.dylib", "binaryUUID": "00000000-0000-0000-0000-000000000001",
          "offsetIntoBinaryTextSegment": 9, "sampleCount": 1, "address": 7516192777 } ] },
      { "threadAttributed": true, "callStackRootFrames": [
        { "binaryName": "libsqlite3.dylib", "binaryUUID": "00000000-0000-0000-0000-000000000002",
          "offsetIntoBinaryTextSegment": 300, "sampleCount": 1, "address": 7516193068, "subFrames": [
          { "binaryName": "Pocketd", "binaryUUID": "F9F1B6AF-CEA5-3E18-AF49-33ADA771B9C9",
            "offsetIntoBinaryTextSegment": 1905100, "sampleCount": 1, "address": 4298000000, "subFrames": [
            { "binaryName": "dyld", "binaryUUID": "00000000-0000-0000-0000-000000000003",
              "offsetIntoBinaryTextSegment": 20008, "sampleCount": 1, "address": 7516192768 } ] } ] } ] }
    ] }
    """#.utf8)

    static let crash = CrashReport(
        period: period, source: source, exceptionType: 10, exceptionCode: 0, signal: 9,
        ending: CrashEnding(sentence: "<RBSTerminateContext| domain:10 code:0x8BADF00D explanation:scene-update watchdog transgression: app<dev.pocketd.app(9CA927D6-C59F-48A6-86BF-07B6050165EA)>:12938 exhausted real (wall clock) time allowance of 10.00 seconds>"),
        stack: CrashStack(json: tree, ownBinary: "Pocketd")
    )
    static let hang = HangReport(period: period, source: source, seconds: 2.34)
    static let exits = ExitReport(
        period: period, source: source, includesSeveralVersions: false,
        foreground: [.normal: 5, .memoryLimit: 2, .watchdog: 1],
        background: [.normal: 4, .memoryPressure: 7, .memoryLimit: 1, .taskTimeout: 2]
    )
}

private func strings(in event: AnalyticsEvent) -> [String] {
    event.properties(installEnvironment: .appStore).values.compactMap { if case let .string(text) = $0 { text } else { nil } }
}

@Suite("Reports from iOS: what is in them")
struct SystemReportContentTests {
    private func stack(_ json: String, ownBinary: String? = "Pocketd") -> CrashStack {
        CrashStack(json: Data(json.utf8), ownBinary: ownBinary)
    }

    @Test("the crashed thread is read, from the place it stopped outwards")
    func framesInOrder() {
        // The wrong way round, every report would start at the thread's entry
        // point and look the same.
        let stack = SystemReportSamples.crash.stack
        #expect(stack.frames == ["libsqlite3.dylib+300", "Pocketd+1905100", "dyld+20008"])
        #expect(stack.joined == "libsqlite3.dylib+300;Pocketd+1905100;dyld+20008")
        #expect(stack.depth == 3)
        #expect(stack.ownBinaryUUID == "F9F1B6AF-CEA5-3E18-AF49-33ADA771B9C9")
    }

    @Test("a long stack keeps the frames nearest the crash, and says how long it was")
    func deepStack() {
        var json = #"{"callStacks":[{"threadAttributed":true,"callStackRootFrames":["#
        for index in 1...25 { json += #"{"binaryName":"f\#(index)","offsetIntoBinaryTextSegment":\#(index),"subFrames":["# }
        json += String(repeating: "]}", count: 25) + "]}]}"
        let deep = stack(json)
        #expect(deep.frames == (1...CrashStack.frameLimit).map { "f\($0)+\($0)" })
        #expect(deep.depth == 25)
    }

    @Test("Pocketd's own binary is named even when its frames are past the limit")
    func ownBinaryBelowTheLimit() {
        var json = #"{"callStacks":[{"threadAttributed":true,"callStackRootFrames":["#
        for index in 1...12 { json += #"{"binaryName":"UIKitCore","offsetIntoBinaryTextSegment":\#(index),"subFrames":["# }
        json += #"{"binaryName":"Pocketd","binaryUUID":"F9F1B6AF-CEA5-3E18-AF49-33ADA771B9C9","offsetIntoBinaryTextSegment":1}"#
        json += String(repeating: "]}", count: 12) + "]}]}"
        let deep = stack(json)
        #expect(deep.frames.allSatisfy { $0.hasPrefix("UIKitCore+") })
        #expect(deep.ownBinaryUUID == "F9F1B6AF-CEA5-3E18-AF49-33ADA771B9C9")
    }

    @Test("the list of frames is cut between frames, never inside one")
    func wholeFramesOnly() {
        let name = String(repeating: "n", count: 40)
        var json = #"{"callStacks":[{"threadAttributed":true,"callStackRootFrames":["#
        for _ in 1...10 { json += #"{"binaryName":"\#(name)","offsetIntoBinaryTextSegment":123456789,"subFrames":["# }
        json += String(repeating: "]}", count: 10) + "]}]}"
        let joined = stack(json).joined
        #expect(joined.count <= CrashStack.characterLimit)
        #expect(joined.split(separator: ";").allSatisfy { $0 == "\(name)+123456789" })
        #expect(joined.split(separator: ";").count == 4, "240 characters hold four of these and not five")
    }

    @Test("at a branch the busiest way is followed, the same one each time")
    func branches() {
        let branched = stack(#"""
        { "callStacks": [ { "threadAttributed": true, "callStackRootFrames": [
          { "binaryName": "root", "offsetIntoBinaryTextSegment": 1, "subFrames": [
            { "binaryName": "light", "offsetIntoBinaryTextSegment": 2, "sampleCount": 1 },
            { "binaryName": "heavy", "offsetIntoBinaryTextSegment": 3, "sampleCount": 9 } ] } ] } ] }
        """#)
        #expect(branched.frames == ["root+1", "heavy+3"])
    }

    @Test("a tree that can't be read is an empty stack, not a guess", arguments: [
        "{ not json", "{}", "[]", #"{"callStacks":[]}"#, #"{"callStacks":[{"threadAttributed":true}]}"#,
    ])
    func unreadable(json: String) {
        let empty = stack(json)
        #expect(empty.frames.isEmpty && empty.depth == 0 && empty.joined.isEmpty && empty.ownBinaryUUID == "none")
    }

    @Test("the end of the process keeps its code and its kind", arguments: [
        // Sentences in the forms iOS writes them, with the app's own id.
        ("<RBSTerminateContext| domain:10 code:0x8BADF00D explanation:scene-create watchdog transgression: app<dev.pocketd.app(9CA927D6-C59F-48A6-86BF-07B6050165EA)>:2155 exhausted real (wall clock) time allowance of 19.97 seconds\nProcessVisibility: Foreground", CrashEnding.Cause.sceneCreate, "0x8badf00d"),
        ("<RBSTerminateContext| domain:10 code:0x8BADF00D explanation:scene-update watchdog transgression: app<dev.pocketd.app(9CA927D6-C59F-48A6-86BF-07B6050165EA)>:2155 exhausted real (wall clock) time allowance of 10.00 seconds", .sceneUpdate, "0x8badf00d"),
        ("<RBSTerminateContext| domain:10 code:0x8BADF00D explanation:[app<dev.pocketd.app>:20814] Failed to terminate gracefully after 5.0s\nProcessVisibility: Unknown\nProcessState: Running\nWatchdogEvent: process-exit", .processExit, "0x8badf00d"),
        ("<RBSTerminateContext| domain:15 code:0xDEAD10CC explanation:[app<dev.pocketd.app>:811] was suspended with locked system files:\n/private/var/mobile/Containers/Shared/AppGroup/4AB3/Library/brief.json", .fileLock, "0xdead10cc"),
        ("Namespace SIGNAL, Code 11 Segmentation fault: 11", .signal, "0xb"),
        ("Namespace SPRINGBOARD, Code 0x8badf00d", .watchdog, "0x8badf00d"),
        ("Namespace DYLD, Code 1 Library missing", .library, "0x1"),
        ("Namespace TCC, Code 0", .permission, "0x0"),
        ("Something iOS has not said before", .other, "none"),
        ("", .none, "none"),
    ])
    func processEnding(sentence: String, cause: CrashEnding.Cause, code: String) {
        let ending = CrashEnding(sentence: sentence)
        #expect(ending.cause == cause)
        #expect(ending.code == code)
    }

    @Test("no sentence at all is named, so it can be told from one nobody recognised")
    func noSentence() {
        #expect(CrashEnding(sentence: nil).cause == .none)
        #expect(CrashEnding(sentence: nil).code == "none")
    }

    @Test("a build and an iOS version are sent in their own shape or not at all")
    func sourceShapes() {
        #expect(SystemReportSamples.source.build == "1797150675")
        #expect(SystemReportSamples.source.system == "27.2.1 (24B156)")
        #expect(ReportSource(build: "1.2.3", system: "iPhone OS 17.6", isTestFlight: true).system == "17.6")
        for odd in ["", "beta of the big one", "192.168.1.44:11434/v1", "/Users/someone/build"] {
            #expect(ReportSource(build: odd, system: "", isTestFlight: false).build == "unknown", "\(odd)")
        }
        #expect(ReportSource(build: "1", system: "unreleased", isTestFlight: false).system == "unknown")
    }

    @Test("nothing a report could smuggle in comes out of it")
    func hostileReport() {
        // Every place in a report that iOS fills with text, filled with the
        // things this app promises never to send.
        let path = "/private/var/mobile/Containers/Data/Application/7C1E/Documents/Oncology follow-up.gguf"
        let crash = CrashReport(
            period: SystemReportSamples.period,
            source: ReportSource(build: path, system: "https://huggingface.co/secret?X-Amz-Signature=deadbeef", isTestFlight: false),
            exceptionType: nil, exceptionCode: nil, signal: nil,
            ending: CrashEnding(sentence: "code:0xdead10cc locked: \(path) while answering “what did Dr Achebe say?” for 192.168.1.44"),
            stack: stack(#"{"callStacks":[{"threadAttributed":true,"callStackRootFrames":[{"binaryName":"\#(path)","binaryUUID":"Dr Achebe","offsetIntoBinaryTextSegment":1}]}]}"#, ownBinary: path)
        )
        let sent = strings(in: .appCrashed(crash))
        for secret in ["/", " ", "Oncology follow-up", "huggingface", "http", "Achebe", "192.168", "X-Amz", "what did"] {
            #expect(sent.contains { $0.contains(secret) } == false, "\(secret) got through: \(sent)")
        }
        #expect(sent.allSatisfy { $0.count <= CrashStack.characterLimit })
    }

    @Test("a crash iOS says little about is still sent, with zeros for what is missing")
    func sparseCrash() {
        let crash = CrashReport(
            period: SystemReportSamples.period, source: SystemReportSamples.source,
            exceptionType: nil, exceptionCode: nil, signal: nil,
            ending: CrashEnding(sentence: nil), stack: CrashStack(json: Data(), ownBinary: nil)
        )
        let properties = AnalyticsEvent.appCrashed(crash).properties(installEnvironment: .appStore)
        #expect(Set(properties.keys) == AnalyticsSchema.allowedProperties["app_crashed"])
        #expect(properties["signal"] == .int(0))
        #expect(properties["crash_frames"] == .string(""))
        #expect(properties["crash_frame_top"] == .string("none"))
        #expect(properties["payload_window_start"] == .string("2026-12-11T14:40:00Z"))
    }

    @Test("exits are counted by reason, zeros included, and only the unexpected ones are totalled")
    func exits() {
        let sent = AnalyticsEvent.appExits(SystemReportSamples.exits).properties(installEnvironment: .appStore)
        #expect(sent["fg_memory_limit"] == .int(2))
        #expect(sent["fg_bad_access"] == .int(0), "a day with none is what a rate is divided by")
        #expect(sent["fg_abnormal_total"] == .int(3))
        // iOS reclaiming a suspended app's memory is sent and not totalled.
        #expect(sent["bg_memory_pressure"] == .int(7))
        #expect(sent["bg_abnormal_total"] == .int(3))
    }

    @Test("a hang is sent to a tenth of a second")
    func hang() {
        #expect(SystemReportSamples.hang.seconds == 2.3)
        #expect(HangReport(period: SystemReportSamples.period, source: SystemReportSamples.source, seconds: .nan).seconds == 0)
    }
}

@Suite("Reports from iOS: sent once, and only with the switch on", .serialized)
@MainActor
struct SystemReportDeliveryTests {
    private let day: TimeInterval = 86_400
    private let installed = Date(timeIntervalSince1970: 1_796_000_000)

    private func defaults() -> UserDefaults { UserDefaults(suiteName: "pocketd.tests.reports.\(UUID().uuidString)")! }

    private func crash(_ start: Date, index: Int = 0, signal: Int = 9) -> SystemReport {
        var report = SystemReportSamples.crash
        report.period = ReportPeriod(start: start, end: start.addingTimeInterval(60))
        report.signal = signal
        return .crash(report, index: index)
    }

    private func exits(_ start: Date) -> SystemReport {
        var report = SystemReportSamples.exits
        report.period = ReportPeriod(start: start, end: start.addingTimeInterval(day))
        return .exits(report)
    }

    @Test("a report delivered twice is sent once, across launches too")
    func once() {
        let store = defaults(), sink = RecordingAnalytics()
        let report = crash(installed + day)
        let analytics = ProductAnalytics(sink: sink, defaults: store, now: installed)
        analytics.receive([report], consent: .granted)
        analytics.receive([report], consent: .granted)
        ProductAnalytics(sink: sink, defaults: store).receive([report, exits(installed + day)], consent: .granted)
        #expect(sink.events.map(\.name) == ["app_crashed", "app_exits"])
    }

    @Test("two crashes that only look alike are two crashes")
    func lookalikes() {
        let sink = RecordingAnalytics()
        let analytics = ProductAnalytics(sink: sink, defaults: defaults(), now: installed)
        let when = installed + day
        // Same minute, same everything, different place in iOS's list. Then one
        // that differs only in its signal, and the same one a day later.
        analytics.receive([crash(when, index: 0), crash(when, index: 1)], consent: .granted)
        analytics.receive([crash(when, index: 0, signal: 11), crash(when + day, index: 0)], consent: .granted)
        #expect(sink.events.count == 4)
    }

    @Test("with the switch off nothing is sent, and nothing from that time is sent later")
    func switchOff() {
        let store = defaults(), sink = RecordingAnalytics()
        let analytics = ProductAnalytics(sink: sink, defaults: store, now: installed)
        analytics.consentChanged(now: installed + day)
        let during = [crash(installed + 1.5 * day), exits(installed + 1.5 * day)]
        analytics.receive(during, consent: .refused)
        analytics.consentChanged(now: installed + 2 * day)
        analytics.receive(during, consent: .granted)
        // iOS reports on a later launch, so the rule has to outlive this one.
        let relaunched = ProductAnalytics(sink: sink, defaults: store, now: installed + 3 * day)
        relaunched.receive(during, consent: .granted)
        #expect(sink.events.isEmpty)
        relaunched.receive([crash(installed + 2.5 * day)], consent: .granted)
        #expect(sink.events.count == 1, "what happens after it is back on is sent")
    }

    @Test("an update doesn't send what happened before it, and a new install has no before")
    func updatedInstall() {
        let store = defaults(), sink = RecordingAnalytics()
        store.set(installed, forKey: ProductAnalytics.installKey)
        let updated = installed + 10 * day
        let analytics = ProductAnalytics(sink: sink, defaults: store, now: updated)
        analytics.receive([crash(updated - 60)], consent: .granted)
        #expect(sink.events.isEmpty, "that version said it sent no crash reports")
        analytics.receive([crash(updated + 60)], consent: .granted)
        #expect(sink.events.count == 1)

        // The first day's counts start at midnight, before the install did.
        let fresh = RecordingAnalytics()
        ProductAnalytics(sink: fresh, defaults: defaults(), now: installed).receive([exits(installed - 3_600)], consent: .granted)
        #expect(fresh.events.count == 1)
    }

    @Test("an install from before there was a date for it counts as an update")
    func olderInstall() {
        let store = defaults(), sink = RecordingAnalytics()
        store.set(true, forKey: ProductAnalytics.launchedBeforeKey)
        ProductAnalytics(sink: sink, defaults: store, now: installed).receive([crash(installed - 60)], consent: .granted)
        #expect(sink.events.isEmpty)
    }

    @Test("a report is remembered only after it has been handed over")
    func rememberedLast() {
        let store = defaults()
        let sink = RememberedWhenSent(defaults: store)
        ProductAnalytics(sink: sink, defaults: store, now: installed).receive([crash(installed + day)], consent: .granted)
        #expect(sink.rememberedAtSend == [0], "dying in between must send it again, not lose it")
        #expect(store.stringArray(forKey: ProductAnalytics.sentReportsKey)?.count == 1)
    }

    @Test("what is remembered is bounded, oldest first, and days don't push out crashes")
    func bounded() {
        let store = defaults(), sink = RecordingAnalytics()
        let analytics = ProductAnalytics(sink: sink, defaults: store, now: installed)
        let kept = ProductAnalytics.rememberedReports
        analytics.receive([crash(installed + day)], consent: .granted)
        for index in 0..<(kept + 6) { analytics.receive([exits(installed + Double(index) * day)], consent: .granted) }
        let days = store.stringArray(forKey: ProductAnalytics.sentExitDaysKey) ?? []
        #expect(days.count == kept)
        #expect(days.last == exits(installed + Double(kept + 5) * day).key)
        #expect(store.stringArray(forKey: ProductAnalytics.sentReportsKey)?.count == 1)
    }

    @Test("a build that sends nothing remembers nothing as sent")
    func debugBuild() {
        let store = defaults()
        ProductAnalytics(sink: NoAnalytics(), defaults: store, now: installed).receive([crash(installed + day)], consent: .granted)
        #expect(store.stringArray(forKey: ProductAnalytics.sentReportsKey) == nil)
    }
}

/// Notes how many reports were on record each time one was handed over.
private final class RememberedWhenSent: AnalyticsSink, @unchecked Sendable {
    private let defaults: UserDefaults
    private(set) var rememberedAtSend: [Int] = []
    init(defaults: UserDefaults) { self.defaults = defaults }
    func record(_ event: AnalyticsEvent) {
        rememberedAtSend.append(defaults.stringArray(forKey: ProductAnalytics.sentReportsKey)?.count ?? 0)
    }
    func stopAndForget() {}
    func resume() {}
}
