import Foundation
import Testing
@testable import PocketdKit

/// Checks on the one file that touches Apple's crash reports.
///
/// `CrashReporting` is in the app target, which has no unit tests, and its
/// input can't be made up: MetricKit's classes have no public initialisers. So
/// the rules live in `SystemReports.swift`, where they can be run, and these
/// tests read the source of what is left. They look at code and skip comments,
/// so a sentence about a mistake can't pass for the mistake or for its absence.
@Suite("Crash reporting source")
struct CrashReportingSourceTests {
    private func code(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
            .components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    private func matches(_ pattern: String, in text: String) -> [[String]] {
        let expression = try! NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators])
        let range = NSRange(text.startIndex..., in: text)
        return expression.matches(in: text, range: range).map { match in
            (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
        }
    }

    @Test("Apple's text is read only where its shape is checked")
    func appleText() throws {
        let code = try code("App/Sources/Analytics/CrashReporting.swift")
        // The controls first: the two pieces of text that are read, each in the
        // one place that reduces it.
        #expect(matches(#"terminationReason"#, in: code).count == 1)
        #expect(code.contains("CrashEnding(sentence: crash.terminationReason)"))
        #expect(matches(#"callStackTree"#, in: code).count == 1)
        #expect(code.contains("CrashStack(json: crash.callStackTree.jsonRepresentation(), ownBinary: ownBinary)"))
        // An exception's message can quote what the code was holding. A
        // description, or a payload's own JSON, carries every field at once.
        for banned in ["exceptionReason", "composedMessage", "virtualMemoryRegionInfo", "signpost",
                       "dictionaryRepresentation", "payload.jsonRepresentation", "String(describing", "debugDescription"] {
            #expect(!code.contains(banned), "\(banned) is read")
        }
    }

    @Test("both of MetricKit's callbacks are there, spelt as Apple spells them")
    func callbacks() throws {
        // Both are optional in Apple's protocol. A misspelt one compiles, and
        // is never called.
        let code = try code("App/Sources/Analytics/CrashReporting.swift")
        #expect(code.contains("NSObject, MXMetricManagerSubscriber"))
        #expect(code.contains("func didReceive(_ payloads: [MXDiagnosticPayload]) {"))
        #expect(code.contains("func didReceive(_ payloads: [MXMetricPayload]) {"))
    }

    @Test("a report is filed under the build and iOS it is about, not the ones running now")
    func sourceOfAReport() throws {
        let code = try code("App/Sources/Analytics/CrashReporting.swift")
        #expect(code.contains("build: metaData.applicationBuildVersion"))
        #expect(code.contains("system: metaData.osVersion"))
        // The binary's name is the same in every build, so it may come from
        // the running app. Nothing else about the app may.
        #expect(matches(#"Bundle\.main"#, in: code).count == 1)
        #expect(code.contains(#"Bundle.main.object(forInfoDictionaryKey: "CFBundleExecutable")"#))
        #expect(!code.contains("latestApplicationVersion") && !code.contains("UIDevice"))
    }

    @Test("every exit count Apple declares is sent, each under its own name", .enabled(if: ExitMetricHeader.text != nil))
    func everyExitCount() throws {
        // Against the SDK's own header, so a count added in a later Xcode fails
        // here until it is sent.
        let header = try #require(ExitMetricHeader.text)
        let code = try code("App/Sources/Analytics/CrashReporting.swift")
        func check(_ type: String, _ variable: String, _ cases: Int) {
            let body = matches("@interface \(type)\\b(.*?)@end", in: header).first?[1] ?? ""
            let declared = matches(#"\b(cumulative\w+)\s*;"#, in: body).map { $0[1] }
            let read = matches("\\.(\\w+): Int\\(\(variable)\\.(cumulative\\w+)\\)", in: code)
            #expect(!declared.isEmpty, "\(type) wasn't found in Apple's header, so this proves nothing")
            #expect(Set(read.map { $0[2] }) == Set(declared))
            #expect(Set(read.map { $0[1] }).count == declared.count, "two counts share a name")
            #expect(cases == declared.count)
        }
        check("MXForegroundExitData", "foreground", ExitReport.Foreground.allCases.count)
        check("MXBackgroundExitData", "background", ExitReport.Background.allCases.count)
    }

    @Test("crash reports follow the switch, from launch on, and a build that sends nothing doesn't listen")
    func followsTheSwitch() throws {
        let analytics = try code("App/Sources/State/AppModel+Analytics.swift")
        let model = try code("App/Sources/State/AppModel.swift")
        let consent = matches(#"func setAnalyticsConsent.*?\n    \}"#, in: analytics).first?[0] ?? ""
        #expect(consent.contains("listenForCrashReports()"))
        #expect(matches(#"listenForCrashReports\(\)"#, in: model).count == 1)
        let listen = matches(#"func listenForCrashReports.*?\n    \}"#, in: analytics).first?[0] ?? ""
        #expect(listen.contains("guard analyticsConsent.permitsSending, !(analytics is NoAnalytics) else {"))
        #expect(listen.contains("crashReporting?.stop()"))
        // The same door as every other event, so the same switch and the same
        // list of what may be sent.
        #expect(listen.contains("productAnalytics.receive(reports, consent: analyticsConsent)"))
        #expect(!(try code("App/Sources/Analytics/CrashReporting.swift")).contains("import Mixpanel"))
    }

    @Test("every way a reply can end reports it, and the reply is let go as it does")
    func repliesAreReported() throws {
        let chat = try code("App/Sources/State/AppModel+Chat.swift")
        #expect(matches(#"answerInFlight = AnswerTracker\("#, in: chat).count == 1)
        #expect(chat.contains("reportAnswer { $0.report(answered: answered) }"))
        #expect(chat.contains("reportAnswer { $0.report(stopped: reason) }"))
        let report = matches(#"func reportAnswer.*?\n    \}"#, in: try code("App/Sources/State/AppModel+Analytics.swift")).first?[0] ?? ""
        #expect(report.contains("answerInFlight = nil"))
        #expect(report.contains("since: answer.startedAt"))
    }
}

/// `MXAppExitMetric.h` from the iOS SDK of the Xcode in use, or nil where there
/// is none to read: on a phone, or with only the command line tools installed.
private enum ExitMetricHeader {
    static let text: String? = {
        #if os(macOS)
        let xcrun = Process()
        xcrun.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        xcrun.arguments = ["--sdk", "iphoneos", "--show-sdk-path"]
        let output = Pipe()
        xcrun.standardOutput = output
        xcrun.standardError = Pipe()
        guard (try? xcrun.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        xcrun.waitUntilExit()
        let sdk = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let header = sdk + "/System/Library/Frameworks/MetricKit.framework/Headers/MXAppExitMetric.h"
        return try? String(contentsOfFile: header, encoding: .utf8)
        #else
        return nil
        #endif
    }()
}
