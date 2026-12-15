import Foundation

// What iOS says about how Pocketd ended: crashes, hangs, and how often it was
// closed in a day and why.
//
// iOS gathers these for every app and hands them over on a later launch,
// through MetricKit. `CrashReporting` in the app target only copies Apple's
// values into the types below. Everything that decides what may be sent is
// here, where the package's tests can run it without a device.
//
// Apple's own sentences are never passed on. The one that says why a process
// was ended names the scene and the process and can name a file, and an
// exception's message can quote whatever the code was holding. So each value
// below is a number, a flag, a date, a case from a closed set, or a short
// string whose shape is checked here.

/// One report from iOS, ready to be sent once.
public struct SystemReport: Sendable, Equatable {
    public let event: AnalyticsEvent
    /// When the period it covers began. Nothing that began before sharing was
    /// switched on is sent; see `ProductAnalytics.receive`.
    public let start: Date
    /// The same when iOS delivers the same report twice, and different for two
    /// reports that only look alike.
    let key: String
    /// Exit counts arrive every day, so they are remembered apart from crashes:
    /// in one list they would push a month's crashes out of it.
    let isDaily: Bool

    /// - Parameter index: The crash's place in the list iOS delivered it in.
    ///   Two crashes in one period can be identical in every other respect, and
    ///   without this the second would be taken for a repeat of the first.
    public static func crash(_ report: CrashReport, index: Int) -> SystemReport {
        let detail = "\(report.exceptionType),\(report.exceptionCode),\(report.signal),\(report.stack.frames.first ?? "")"
        return SystemReport(
            event: .appCrashed(report), start: report.period.start,
            key: "crash|\(report.period.stamp)|\(index)|\(detail)", isDaily: false
        )
    }

    public static func hang(_ report: HangReport, index: Int) -> SystemReport {
        SystemReport(
            event: .appHung(report), start: report.period.start,
            key: "hang|\(report.period.stamp)|\(index)|\(report.seconds)", isDaily: false
        )
    }

    public static func exits(_ report: ExitReport) -> SystemReport {
        SystemReport(event: .appExits(report), start: report.period.start, key: report.period.stamp, isDaily: true)
    }
}

/// The time a report covers.
public struct ReportPeriod: Sendable, Equatable {
    public var start: Date
    public var end: Date

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }

    var startStamp: String { start.formatted(.iso8601) }
    var endStamp: String { end.formatted(.iso8601) }
    /// Both ends: two overlapping periods can share a start.
    var stamp: String { "\(startStamp)..\(endStamp)" }
}

/// The build and the iOS version a report is about.
///
/// Taken from the report and never from the running app. A report can arrive
/// after an update, and the app's own version would then blame a crash on a
/// build that never crashed.
public struct ReportSource: Sendable, Equatable {
    static let unknown = "unknown"

    public let build: String
    public let system: String
    public let isTestFlight: Bool

    public init(build: String, system: String, isTestFlight: Bool) {
        self.build = build.wholeMatch(of: /[0-9][0-9.]{0,31}/).map { String($0.output) } ?? Self.unknown
        // "iPhone OS 26.7.2 (23H128)" becomes "26.7.2 (23H128)". The iOS build
        // is what matches a position in Apple's libraries to its symbols.
        self.system = system.firstMatch(of: /[0-9]{1,3}(\.[0-9]{1,3}){0,2}( \([0-9A-Za-z]{1,12}\))?/)
            .map { String($0.output.0) } ?? Self.unknown
        self.isTestFlight = isTestFlight
    }
}

// MARK: - Crashes

/// One crash.
public struct CrashReport: Sendable, Equatable {
    public var period: ReportPeriod
    public var source: ReportSource
    /// The Mach exception, its code and the Unix signal; 0 where iOS gave none.
    public var exceptionType: Int
    public var exceptionCode: Int
    public var signal: Int
    public var ending: CrashEnding
    public var stack: CrashStack

    public init(
        period: ReportPeriod,
        source: ReportSource,
        exceptionType: Int?,
        exceptionCode: Int?,
        signal: Int?,
        ending: CrashEnding,
        stack: CrashStack
    ) {
        self.period = period
        self.source = source
        self.exceptionType = exceptionType ?? 0
        self.exceptionCode = exceptionCode ?? 0
        self.signal = signal ?? 0
        self.ending = ending
        self.stack = stack
    }

    var properties: [String: AnalyticsValue] {
        [
            "exception_type": .int(exceptionType),
            "exception_code": .int(exceptionCode),
            "signal": .int(signal),
            "termination_cause": .string(ending.cause.rawValue),
            "termination_code": .string(ending.code),
            "crash_frames": .string(stack.joined),
            "crash_frame_top": .string(stack.frames.first ?? "none"),
            "crash_stack_depth": .int(stack.depth),
            "crash_binary_uuid": .string(stack.ownBinaryUUID),
            "app_build": .string(source.build),
            "os_version": .string(source.system),
            "is_testflight": .bool(source.isTestFlight),
            "payload_window_start": .string(period.startStamp)
        ]
    }
}

/// Why iOS ended the process, reduced from Apple's sentence about it.
///
/// The sentence reads like `<RBSTerminateContext| domain:10 code:0x8BADF00D
/// explanation:scene-update watchdog transgression: app<id(scene)>:pid
/// exhausted real (wall clock) time allowance of 10.00 seconds …>`. Two things
/// in it are worth having, and only they are kept: the code, and which of a
/// few known endings it describes.
public struct CrashEnding: Sendable, Equatable {
    public enum Cause: String, Sendable, CaseIterable {
        /// iOS gave no sentence.
        case none
        // The watchdog, by what took too long.
        case sceneCreate = "scene_create"
        case sceneUpdate = "scene_update"
        case processLaunch = "process_launch"
        case processExit = "process_exit"
        case watchdog
        /// Suspended while holding a lock on a file or a database.
        case fileLock = "file_lock"
        case signal
        /// A library the app needs could not be loaded.
        case library
        case codeSigning = "code_signing"
        /// Something private was read with no reason given in the app's Info.plist.
        case permission
        case other
    }

    public let cause: Cause
    /// Hexadecimal, as Apple's documentation lists them: `0x8badf00d`.
    public let code: String

    public init(sentence: String?) {
        guard let sentence = sentence?.lowercased(), !sentence.isEmpty else {
            cause = .none
            code = "none"
            return
        }
        // Read as a number and written back as one, so nothing but a number can
        // come out, whatever the sentence holds.
        let value: UInt64? = if let hex = sentence.firstMatch(of: /code[: ]\s*0x([0-9a-f]{1,16})/) {
            UInt64(hex.output.1, radix: 16)
        } else if let decimal = sentence.firstMatch(of: /code[: ]\s*([0-9]{1,19})/) {
            UInt64(decimal.output.1)
        } else {
            nil
        }
        code = value.map { "0x" + String($0, radix: 16) } ?? "none"
        let phrases: [(String, Cause)] = [
            ("scene-create", .sceneCreate), ("scene-update", .sceneUpdate), ("process-launch", .processLaunch),
            ("terminate gracefully", .processExit), ("process-exit", .processExit),
            ("namespace signal", .signal), ("namespace dyld", .library),
            ("namespace codesigning", .codeSigning), ("namespace tcc", .permission)
        ]
        if let known = phrases.first(where: { sentence.contains($0.0) }) {
            cause = known.1
        } else {
            cause = switch value {
            case 0xdead10cc: .fileLock
            case 0x8badf00d: .watchdog
            default: .other
            }
        }
    }
}

/// Where the app was when it crashed: positions in Pocketd's code and in the
/// iOS libraries it was calling.
///
/// `Pocketd+1905100` is a distance into a binary. It becomes a line of code
/// only next to the symbol file kept from that exact build, and it can't carry
/// a value the app was working with.
public struct CrashStack: Sendable, Equatable {
    /// Ten is about where a stack stops being the cause and becomes the run
    /// loop.
    static let frameLimit = 10
    /// Mixpanel cuts a longer string without saying so, and a cut list reads as
    /// a shallow stack. Only whole frames are added, from the crash outwards.
    static let characterLimit = 240
    /// A tree from another process is walked only so far.
    private static let walkLimit = 512

    /// `binary+offset`, the place it stopped first.
    public private(set) var frames: [String] = []
    /// How many frames there were before the limit, so a long stack that was
    /// shortened can be told from a short one.
    public private(set) var depth = 0
    /// Names the exact build of Pocketd's own binary, for finding its symbols.
    public private(set) var ownBinaryUUID = "none"

    /// Reads `MXCallStackTree.jsonRepresentation()`.
    ///
    /// The tree holds a stack for each thread. The one marked
    /// `threadAttributed` is the one that crashed, and it is the only one read
    /// (or the first, if a report marks none). A stack's root frame is where
    /// the thread stopped, and each level of `subFrames` is the caller of the
    /// one before it, ending at the thread's entry point. So the first frames
    /// on that walk are the ones that explain a crash, and the last ones are
    /// the same in every report.
    ///
    /// Every lookup is optional because the JSON comes from outside the app. A
    /// tree that can't be read gives an empty stack, which is sent as such: a
    /// run of them says the format has changed.
    public init(json: Data, ownBinary: String?) {
        guard let root = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any],
              let stacks = root["callStacks"] as? [[String: Any]],
              let crashed = stacks.first(where: { ($0["threadAttributed"] as? Bool) == true }) ?? stacks.first
        else { return }

        var next = (crashed["callStackRootFrames"] as? [[String: Any]])?.first
        while let frame = next, depth < Self.walkLimit {
            let name = Self.binaryName(frame["binaryName"])
            if depth < Self.frameLimit {
                let offset = (frame["offsetIntoBinaryTextSegment"] as? NSNumber).map { String($0.uint64Value) }
                frames.append("\(name)+\(offset ?? "?")")
            }
            if ownBinaryUUID == "none", let ownBinary, name == ownBinary,
               let uuid = (frame["binaryUUID"] as? String).flatMap(UUID.init(uuidString:)) {
                ownBinaryUUID = uuid.uuidString
            }
            depth += 1
            // Only a sampled tree branches, and a crash isn't sampled. If one
            // ever does, the busiest branch is followed, the same one each time.
            next = (frame["subFrames"] as? [[String: Any]])?.max {
                ($0["sampleCount"] as? Int ?? 0) < ($1["sampleCount"] as? Int ?? 0)
            }
        }
    }

    /// A library's name and nothing else. A path, a space or the list's own
    /// separator becomes an underscore.
    private static func binaryName(_ value: Any?) -> String {
        guard let name = value as? String, !name.isEmpty else { return ReportSource.unknown }
        return String(name.prefix(48).map { character in
            character.isASCII && (character.isLetter || character.isNumber || "._-+".contains(character)) ? character : "_"
        })
    }

    /// The frames as one value: `Pocketd+1905100;UIKitCore+290388`.
    var joined: String {
        var result = ""
        for frame in frames {
            let longer = result.isEmpty ? frame : result + ";" + frame
            guard longer.count <= Self.characterLimit else { break }
            result = longer
        }
        return result
    }
}

// MARK: - Hangs

/// One stretch in which the screen stopped responding.
///
/// With no frames, unlike a crash. A hang is sampled over its whole length, so
/// its tree has many leaves and any one of them would claim a precision the
/// report doesn't have.
public struct HangReport: Sendable, Equatable {
    public var period: ReportPeriod
    public var source: ReportSource
    /// To a tenth of a second.
    public let seconds: Double

    public init(period: ReportPeriod, source: ReportSource, seconds: Double) {
        self.period = period
        self.source = source
        self.seconds = seconds.isFinite ? (seconds * 10).rounded() / 10 : 0
    }

    var properties: [String: AnalyticsValue] {
        [
            "duration_seconds": .double(seconds),
            "app_build": .string(source.build),
            "os_version": .string(source.system),
            "is_testflight": .bool(source.isTestFlight),
            "payload_window_start": .string(period.startStamp)
        ]
    }
}

// MARK: - Exits

/// How many times iOS closed Pocketd in one day, by reason.
///
/// The only sign of the endings that leave no crash report. Using too much
/// memory is the one that matters here, because a brain that doesn't fit is how
/// this app most often dies, and the process is gone before it can say so.
///
/// One of these is one day of use and not one exit, and a day with nothing
/// wrong in it is sent too: "memory exits per day of use" needs the days that
/// had none. Zeros are sent for the same reason.
public struct ExitReport: Sendable, Equatable {
    /// While Pocketd was on screen.
    public enum Foreground: String, Sendable, CaseIterable {
        case normal
        case memoryLimit = "memory_limit"
        case badAccess = "bad_access"
        case abnormal
        case illegalInstruction = "illegal_instruction"
        case watchdog
    }

    /// While Pocketd was off screen.
    public enum Background: String, Sendable, CaseIterable {
        case normal
        case memoryLimit = "memory_limit"
        case cpuLimit = "cpu_limit"
        /// iOS taking a suspended app's memory for whatever is on screen.
        case memoryPressure = "memory_pressure"
        case badAccess = "bad_access"
        case abnormal
        case illegalInstruction = "illegal_instruction"
        case watchdog
        case fileLock = "file_lock"
        case taskTimeout = "task_timeout"
    }

    public var period: ReportPeriod
    public var source: ReportSource
    /// The day included an update, so its counts can mix two builds while
    /// `exit_build` names one.
    public var includesSeveralVersions: Bool
    public var foreground: [Foreground: Int]
    public var background: [Background: Int]

    public init(
        period: ReportPeriod,
        source: ReportSource,
        includesSeveralVersions: Bool,
        foreground: [Foreground: Int],
        background: [Background: Int]
    ) {
        self.period = period
        self.source = source
        self.includesSeveralVersions = includesSeveralVersions
        self.foreground = foreground
        self.background = background
    }

    /// Sent, and left out of the totals of exits that shouldn't have happened.
    /// Memory pressure is the ordinary fate of an app nobody is looking at.
    static let expectedForeground: Set<Foreground> = [.normal]
    static let expectedBackground: Set<Background> = [.normal, .memoryPressure]

    var abnormalForeground: Int {
        foreground.filter { !Self.expectedForeground.contains($0.key) }.values.reduce(0, +)
    }

    var abnormalBackground: Int {
        background.filter { !Self.expectedBackground.contains($0.key) }.values.reduce(0, +)
    }

    var properties: [String: AnalyticsValue] {
        var result: [String: AnalyticsValue] = [
            "exit_build": .string(source.build),
            "os_version": .string(source.system),
            "is_testflight": .bool(source.isTestFlight),
            "includes_multiple_versions": .bool(includesSeveralVersions),
            "payload_window_start": .string(period.startStamp),
            "payload_window_end": .string(period.endStamp),
            "fg_abnormal_total": .int(abnormalForeground),
            "bg_abnormal_total": .int(abnormalBackground)
        ]
        for reason in Foreground.allCases { result["fg_\(reason.rawValue)"] = .int(foreground[reason, default: 0]) }
        for reason in Background.allCases { result["bg_\(reason.rawValue)"] = .int(background[reason, default: 0]) }
        return result
    }
}
