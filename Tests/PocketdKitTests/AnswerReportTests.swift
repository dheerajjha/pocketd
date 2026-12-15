import Foundation
import Testing
@testable import PocketdKit

/// How one reply in Ask is summed up, from the events the engines emit.
@Suite("Answer reports")
struct AnswerReportTests {
    private let start = ContinuousClock.now
    private func at(_ milliseconds: Int) -> ContinuousClock.Instant { start + .milliseconds(milliseconds) }
    private func tracker() -> AnswerTracker { AnswerTracker(modelID: "qwen3-1.7b", clock: start) }
    private func finished(_ reason: FinishReason) -> GenerationEvent { .finished(reason: reason, usage: TokenUsage()) }

    @Test("a reply is timed to its first word and to its end, and only its length is kept")
    func timesAndLength() {
        var answer = tracker()
        // A blank line first is common, and it isn't the end of the wait.
        answer.note(.token("\n\n"), clock: at(400))
        answer.note(.token("You have two events tomorrow."), clock: at(900))
        answer.note(.token(String(repeating: "x", count: 120)), clock: at(1_500))
        answer.note(finished(.stop), clock: at(2_000))
        #expect(answer.report(answered: true, clock: at(2_100)) == AnswerReport(
            modelID: "qwen3-1.7b", outcome: .succeeded, reason: .none, tool: .none,
            firstWordMilliseconds: 900, totalMilliseconds: 2_100, length: .medium
        ))
    }

    @Test("the kind of tool is kept and nothing else about it", arguments: [
        (["calendar"], AnalyticsAnswerTool.calendar),
        (["reminders"], .reminders),
        (["get_health_summary"], .health),
        (["calendar", "calendar"], .calendar),
        (["calendar", "reminders"], .several),
        (["a tool named after the Oncology follow-up"], .other),
        ([], .none),
    ])
    func toolKinds(names: [String], expected: AnalyticsAnswerTool) {
        var answer = tracker()
        for name in names { answer.note(.toolCallStarted(name: name), clock: at(100)) }
        #expect(answer.report(answered: true, clock: at(200)).tool == expected)
    }

    @Test("a card with no words is an answer, with no first word to time")
    func cardAlone() {
        var answer = tracker()
        answer.note(.toolCallStarted(name: "calendar"), clock: at(100))
        answer.note(finished(.stop), clock: at(300))
        let report = answer.report(answered: true, clock: at(310))
        #expect(report.outcome == .succeeded)
        #expect(report.firstWordMilliseconds == nil)
        #expect(report.length == .none)
        #expect(AnalyticsEvent.answerFinished(report).properties(installEnvironment: .appStore)["first_word_ms"] == nil,
                "a 0 would be counted as the fastest reply there is")
    }

    @Test("how it ended is what the person saw, and the reason is why")
    func endings() {
        func ending(_ answered: Bool, _ change: (inout AnswerTracker) -> Void) -> [String] {
            var answer = tracker()
            change(&answer)
            let report = answer.report(answered: answered, clock: at(1_000))
            return [report.outcome.rawValue, report.reason.rawValue]
        }
        #expect(ending(true) { $0.note(finished(.stop)) } == ["succeeded", "none"])
        #expect(ending(true) { $0.note(finished(.length)) } == ["succeeded", "length_limit"])
        // Ended normally with nothing to show. The app says "That one didn't
        // work", so it counts as a failure.
        #expect(ending(false) { $0.note(finished(.stop)) } == ["failed", "no_words"])
        #expect(ending(true) { $0.note(finished(.cancelled)) } == ["stopped", "interrupted"])
        #expect(ending(false) { $0.note(finished(.cancelled)) } == ["failed", "interrupted"])
        // Words that arrived before an error stay on screen under the notice.
        #expect(ending(true) { $0.cutOff(.timedOut) } == ["failed", "timed_out"])
        // Leaving the app takes the graphics processor away, and the engine
        // has no name for that. Any failure it can name keeps its name.
        #expect(ending(true) { $0.noteLeftApp(); $0.cutOff(.other) } == ["failed", "left_app"])
        #expect(ending(true) { $0.noteLeftApp(); $0.cutOff(.tooLong) } == ["failed", "too_long"])
        #expect(ending(true) { $0.noteLeftApp(); $0.note(finished(.stop)) } == ["succeeded", "none"])
        #expect(tracker().report(stopped: .stopButton, clock: at(500)).outcome == .stopped)
        #expect(tracker().report(stopped: .stopButton, clock: at(500)).reason == .stopButton)
    }

    @Test("length is a range with no gaps and no overlap")
    func lengthRanges() {
        let expected: [(Int, AnalyticsAnswerLength)] = [
            (0, .none), (1, .short), (99, .short), (100, .medium), (499, .medium),
            (500, .long), (1_999, .long), (2_000, .veryLong), (90_000, .veryLong),
        ]
        for (characters, length) in expected {
            #expect(AnalyticsAnswerLength(characters: characters) == length, "\(characters)")
        }
    }

    @Test("every failure an engine reports has a reason, and no error's own words are used")
    func failureReasons() {
        let expected: [(InferenceError, AnalyticsAnswerReason)] = [
            (.noModelLoaded, .noBrain), (.modelNotFound("a"), .noBrain),
            (.modelMismatch(requested: "a", loaded: "b"), .brainChanged),
            (.contextExhausted, .tooLong), (.cancelled, .interrupted),
            (.backend("llama_decode failed on: what did the biopsy say?"), .other),
            (.privateCloud(.network), .offline), (.privateCloud(.limitReached(reset: nil)), .limitReached),
            (.privateCloud(.busy), .busy), (.privateCloud(.timedOut), .timedOut),
            (.privateCloud(.refused), .declined), (.privateCloud(.unsupportedLanguage), .unsupportedLanguage),
            (.privateCloud(.contextExceeded), .tooLong), (.privateCloud(.unavailable), .unavailable),
            (.privateCloud(.notReady), .unavailable), (.privateCloud(.serviceUnavailable), .unavailable),
            (.privateCloud(.other), .other),
            (SystemModelFailure.guardrail.error, .declined), (SystemModelFailure.refusal.error, .declined),
            (SystemModelFailure.unsupportedLanguage.error, .unsupportedLanguage),
            (SystemModelFailure.rateLimited.error, .busy), (SystemModelFailure.busy.error, .busy),
            (SystemModelFailure.assetsUnavailable.error, .unavailable), (SystemModelFailure.gettingReady.error, .unavailable),
            (SystemModelFailure.timedOut.error, .timedOut), (SystemModelFailure.turnedOff.error, .turnedOff),
            (SystemModelFailure.pictures.error, .pictures), (SystemModelFailure.contextExceeded.error, .tooLong),
            (SystemModelFailure.other.error, .other),
        ]
        for (error, reason) in expected {
            #expect(AnalyticsMapping.answerReason(for: error) == reason, "\(error)")
        }
        struct Surprise: Error { let detail = "user typed this" }
        #expect(AnalyticsMapping.answerReason(for: Surprise()) == .other)
    }

    @Test("a reply that began while sharing was off is never sent, whenever it ends")
    @MainActor func consentDuringAReply() {
        let defaults = UserDefaults(suiteName: "pocketd.tests.answers.\(UUID().uuidString)")!
        let sink = RecordingAnalytics()
        let sent = Date(timeIntervalSince1970: 100_000)
        let analytics = ProductAnalytics(sink: sink, defaults: defaults, now: sent)
        let report = AnalyticsEvent.answerFinished(tracker().report(answered: true, clock: at(10)))
        analytics.consentChanged(now: sent.addingTimeInterval(5))
        analytics.record(report, since: sent, consent: .granted, now: sent.addingTimeInterval(9))
        #expect(sink.events.isEmpty)
        analytics.record(report, since: sent.addingTimeInterval(6), consent: .refused, now: sent.addingTimeInterval(9))
        #expect(sink.events.isEmpty)
        analytics.record(report, since: sent.addingTimeInterval(6), consent: .granted, now: sent.addingTimeInterval(9))
        #expect(sink.events == [report])
    }
}
