import Foundation

/// How a reply in Ask ended, as the person holding the phone saw it.
public enum AnalyticsAnswerOutcome: String, Sendable, CaseIterable {
    case succeeded, failed, stopped
}

/// Why it ended that way.
///
/// A closed set, like every reason in this catalogue: an engine's own error
/// text can quote the question it failed on.
public enum AnalyticsAnswerReason: String, Sendable, CaseIterable {
    /// The reply reached its own end.
    case none
    /// The reply reached the most it may hold and was cut there.
    case lengthLimit = "length_limit"

    // Stopped.
    case stopButton = "stop_button"
    /// New chat, History or Delete took the conversation away mid-reply.
    case conversationClosed = "conversation_closed"
    /// Another brain was chosen, or this one was taken out of memory.
    case brainChanged = "brain_changed"
    /// The engine was told to stop, and not by the person reading.
    case interrupted

    // Failed.
    /// The engine finished without writing anything.
    case noWords = "no_words"
    /// The conversation no longer fits what the brain can hold.
    case tooLong = "too_long"
    case noBrain = "no_brain"
    /// The brain, or its safety filter, would not answer.
    case declined
    case unsupportedLanguage = "unsupported_language"
    case pictures
    case offline
    /// Apple Intelligence is switched off.
    case turnedOff = "turned_off"
    case unavailable
    case limitReached = "limit_reached"
    case busy
    case timedOut = "timed_out"
    /// The person left the app and the reply didn't survive it: iOS takes the
    /// graphics processor away from an app that isn't on screen.
    case leftApp = "left_app"
    case other
}

/// Which kind of tool a reply used. The kind only: never what was asked of it
/// and never what it found.
public enum AnalyticsAnswerTool: String, Sendable, CaseIterable {
    case none, calendar, reminders, health
    /// More than one of them in the same reply.
    case several
    case other

    init(toolName: String) {
        self = switch toolName {
        case PersonalDataToolNames.calendar: .calendar
        case PersonalDataToolNames.reminders: .reminders
        case PersonalDataToolNames.health: .health
        default: .other
        }
    }
}

/// Roughly how long a reply was, in characters.
///
/// A range rather than a count. The question is whether people get a line or
/// a page, and an exact length says more about one reply than that needs.
public enum AnalyticsAnswerLength: String, Sendable, CaseIterable {
    case none
    case short = "chars_1_99"
    case medium = "chars_100_499"
    case long = "chars_500_1999"
    case veryLong = "chars_2000_plus"

    public init(characters: Int) {
        self = switch characters {
        case ..<1: .none
        case ..<100: .short
        case ..<500: .medium
        case ..<2000: .long
        default: .veryLong
        }
    }
}

/// How one reply in Ask went.
public struct AnswerReport: Sendable, Equatable {
    public var modelID: String
    public var outcome: AnalyticsAnswerOutcome
    public var reason: AnalyticsAnswerReason
    public var tool: AnalyticsAnswerTool
    /// From Send to the first word. `nil` when no word arrived, and then it is
    /// left out of the event: a 0 would read as the fastest reply there is.
    public var firstWordMilliseconds: Int?
    /// From Send to the end, however it ended.
    public var totalMilliseconds: Int
    public var length: AnalyticsAnswerLength

    public init(
        modelID: String,
        outcome: AnalyticsAnswerOutcome,
        reason: AnalyticsAnswerReason,
        tool: AnalyticsAnswerTool,
        firstWordMilliseconds: Int?,
        totalMilliseconds: Int,
        length: AnalyticsAnswerLength
    ) {
        self.modelID = modelID
        self.outcome = outcome
        self.reason = reason
        self.tool = tool
        self.firstWordMilliseconds = firstWordMilliseconds
        self.totalMilliseconds = totalMilliseconds
        self.length = length
    }

    var properties: [String: AnalyticsValue] {
        var result: [String: AnalyticsValue] = [
            "model_id": .string(modelID),
            "outcome": .string(outcome.rawValue),
            "reason": .string(reason.rawValue),
            "tool": .string(tool.rawValue),
            "total_ms": .int(totalMilliseconds),
            "length": .string(length.rawValue)
        ]
        if let firstWordMilliseconds { result["first_word_ms"] = .int(firstWordMilliseconds) }
        return result
    }
}

/// Follows one reply from Send to its end.
///
/// It keeps times, a count of characters and the kinds of tool that ran. The
/// reply's text passes through `note` to be measured and is not kept, and the
/// question never reaches it at all.
public struct AnswerTracker: Sendable {
    /// When Send was tapped, for `ProductAnalytics.record(_:since:consent:)`.
    public let startedAt: Date

    private let modelID: String
    /// Monotonic beside the date above, because a clock correction during a
    /// reply would put a negative time in a column that cannot mean anything
    /// by it.
    private let started: ContinuousClock.Instant
    private var firstWord: ContinuousClock.Instant?
    private var characters = 0
    private var tools: Set<AnalyticsAnswerTool> = []
    private var reachedLimit = false
    private var leftApp = false
    private var cause: AnalyticsAnswerReason?

    public init(modelID: String, startedAt: Date = Date(), clock now: ContinuousClock.Instant = .now) {
        self.modelID = modelID
        self.startedAt = startedAt
        started = now
    }

    /// Measures one event of the reply as it arrives.
    public mutating func note(_ event: GenerationEvent, clock now: ContinuousClock.Instant = .now) {
        switch event {
        case let .token(text):
            characters += text.count
            // A model can open with a blank line. The wait ends at a word.
            if firstWord == nil, text.contains(where: { !$0.isWhitespace }) { firstWord = now }
        case let .toolCallStarted(name):
            tools.insert(AnalyticsAnswerTool(toolName: name))
        case .answerCard:
            break
        case let .finished(reason, _):
            switch reason {
            case .stop: break
            case .length: reachedLimit = true
            case .cancelled: cause = .interrupted
            }
        }
    }

    /// The app went to the background with the reply unfinished.
    public mutating func noteLeftApp() { leftApp = true }

    /// The reply was cut off: an error, or the engine being told to stop.
    public mutating func cutOff(_ reason: AnalyticsAnswerReason) {
        // An engine that loses the graphics processor reports an error with no
        // name of its own. Counted as that, people switching apps would look
        // like a brain that fails.
        cause = reason == .other && leftApp ? .leftApp : reason
    }

    /// The report for a reply whose engine has finished with it.
    ///
    /// - Parameter answered: Whether the person was left with an answer — words
    ///   or a card. A reply that ended normally with nothing to show is a
    ///   failure, because that is how the app presents it.
    public func report(answered: Bool, clock now: ContinuousClock.Instant = .now) -> AnswerReport {
        switch cause {
        case nil where answered: report(.succeeded, reachedLimit ? .lengthLimit : .none, now)
        case nil: report(.failed, .noWords, now)
        case .interrupted?: report(answered ? .stopped : .failed, .interrupted, now)
        case let cause?: report(.failed, cause, now)
        }
    }

    /// The report for a reply that somebody, or the app on their behalf, stopped.
    public func report(stopped reason: AnalyticsAnswerReason, clock now: ContinuousClock.Instant = .now) -> AnswerReport {
        report(.stopped, reason, now)
    }

    private func report(
        _ outcome: AnalyticsAnswerOutcome,
        _ reason: AnalyticsAnswerReason,
        _ now: ContinuousClock.Instant
    ) -> AnswerReport {
        func milliseconds(_ end: ContinuousClock.Instant) -> Int { Int(started.duration(to: end) / .milliseconds(1)) }
        return AnswerReport(
            modelID: modelID,
            outcome: outcome,
            reason: reason,
            tool: tools.count > 1 ? .several : tools.first ?? .none,
            firstWordMilliseconds: firstWord.map(milliseconds),
            totalMilliseconds: milliseconds(now),
            length: firstWord == nil ? .none : AnalyticsAnswerLength(characters: characters)
        )
    }
}
