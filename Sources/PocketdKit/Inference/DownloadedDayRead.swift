import Foundation

public extension SystemModelReads.Read {
    typealias Payload = [String: any Sendable]
    typealias Call = (name: String, arguments: Payload, body: @Sendable (RequestOrigin) async -> Payload)

    /// One descriptor for both engines: the range on the card is the same
    /// value that reached the store. None of these closures accepts a write.
    func call(
        calendar: @escaping @Sendable (CalendarRange, RequestOrigin) async -> Payload,
        reminders: @escaping @Sendable (ReminderFilter, RequestOrigin) async -> Payload,
        health: @escaping @Sendable (HealthFocus, RequestOrigin) async -> Payload
    ) -> Call? {
        switch self {
        case .calendar(let range):
            (PersonalDataToolNames.calendar, ["action": CalendarAction.list.rawValue, "range": range.rawValue], { await calendar(range, $0) })
        case .reminders(let filter):
            (PersonalDataToolNames.reminders, ["action": ReminderAction.list.rawValue, "filter": filter.rawValue], { await reminders(filter, $0) })
        case .health(let focus):
            (PersonalDataToolNames.health, ["focus": focus.rawValue], { await health(focus, $0) })
        case .switchedOff: nil
        }
    }
}

/// A whole list question can be answered by the phone even if a tool-capable
/// GGUF fails to spell the call. The Apple read planner also accepts vague
/// follow-ups; don't take those away from a model that can interpret them.
///
/// The questions are known in English and only in English. One in another
/// language arrives as the English it stands for (`ChatMessage.routed`), from
/// the chip that was tapped or from `AskReading`, and there the phone answers
/// one with more in it too: "Wann ist mein erster Termin morgen?" gets
/// tomorrow's card and its count. A small brain that calls a tool when asked in
/// English mostly does not when asked in Hungarian, and then it makes up the day.
public enum DownloadedDayRead {
    private static let questions: Set<String> = {
        let calendarOpeners = ["whats on", "whats on my calendar", "whats on my schedule", "show my calendar", "show me my calendar", "what do i have on my calendar"]
        let reminderOpeners = ["whats due", "anything due", "what reminders are due", "what reminders do i have due"]
        let lists = CalendarRange.allCases.flatMap { range in
            calendarOpeners.map { "\($0) \(range.rawValue.replacingOccurrences(of: "_", with: " "))" }
        } + ["today", "tomorrow", "this week"].flatMap { day in reminderOpeners.map { "\($0) \(day)" } }
        return Set(lists + ["whats on my calendar", "what does my day look like", "what does my week look like",
                            "anything overdue", "whats overdue", "any overdue reminders", "show my reminders", "show me my reminders",
                            "how did i sleep", "how did i sleep last night", "how active have i been", "whats my resting heart rate",
                            "show my recent workouts"])
    }()

    /// A modifier, second instruction, image or implicit reference needs the
    /// ordinary generation path and its conversation history.
    private static func plan(_ request: GenerationRequest, gate: ToolGate.Decision) -> SystemModelReads.Read? {
        guard request.origin == .onDeviceChat, gate.registersTools,
              let last = request.messages.last, last.role == .user,
              !request.messages.contains(where: { !$0.images.isEmpty }) else { return nil }
        let text = SystemModelPlan.withoutReasoningSwitch(last.routed)
            .replacingOccurrences(of: "’", with: "").replacingOccurrences(of: "'", with: "")
        let words = SystemModelPlan.words(in: text)
        let normalized = words.starts(with: ["what", "is"]) ? ["whats"] + words.dropFirst(2) : words
        // Identify the source independently of access. Admission is checked
        // before any lookup, so an unavailable source doesn't fall through to inference.
        guard questions.contains(normalized.joined(separator: " ")) || last.english?.isEmpty == false,
              let reads = SystemModelReads.plan(for: request, enabled: [.calendar, .reminders, .health]), reads.count == 1
        else { return nil }
        return reads.first
    }

    /// False means no read or stream event. A recognized turn never falls
    /// back to guessing, even if permission was refused or the read failed.
    public static func answer(
        _ request: GenerationRequest, gate: ToolGate.Decision,
        callFor: @Sendable (SystemModelReads.Read) -> SystemModelReads.Read.Call?,
        isAdmitted: @Sendable (String) async -> Bool,
        emit: @Sendable (GenerationEvent) -> Void
    ) async throws -> Bool {
        guard let read = plan(request, gate: gate) else { return false }
        let subject: String = switch read {
        case .calendar: PersonalDataEntity.calendar.name
        case .reminders: String(localized: "reminders", bundle: .module, comment: "DownloadedDayRead · FRAGMENT: joined with other words at runtime")
        case .health: String(localized: "health data", bundle: .module, comment: "DownloadedDayRead · FRAGMENT: joined with other words at runtime")
        case .switchedOff(let group): group.displayName.lowercased()
        }
        func finish(_ text: String, card: AnswerCard? = nil) throws -> Bool {
            try Task.checkCancellation()
            if let card { emit(.answerCard(card)) }
            emit(.token(text))
            emit(.finished(reason: .stop, usage: TokenUsage())) // no inference tokens
            return true
        }

        try Task.checkCancellation()
        let unavailable = String(localized: "Pocketd can't check your \(subject) in this chat right now.", bundle: .module, comment: "DownloadedDayRead")
        guard let call = callFor(read), await isAdmitted(call.name) else { return try finish(unavailable) }
        try Task.checkCancellation()
        emit(.toolCallStarted(name: call.name))
        let started = Date()
        let output = await ToolReadDeadline.value(within: ToolReadDeadline.standard) {
            await ToolResult.withCard(from: call.name, arguments: ToolResult.encode(call.arguments)) { await call.body(request.origin) }
        }
        try Task.checkCancellation()
        // A source may have been switched off while the OS read was in flight.
        guard await isAdmitted(call.name) else { return try finish(unavailable) }
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        guard let output, let card = output.card, let text = sentence(for: read, data: output.data, card: card) else {
            DiagnosticLog.record(.toolCall(name: call.name, outcome: .failed, milliseconds: ms))
            return try finish(String(localized: "Pocketd couldn't check your \(subject) this time.", bundle: .module, comment: "Explanatory text · DownloadedDayRead"))
        }
        DiagnosticLog.record(.toolCall(name: call.name, outcome: ToolResult.outcome(of: output.data), milliseconds: ms))
        return try finish(text, card: card)
    }

    private static func sentence(for read: SystemModelReads.Read, data: [String: any Sendable], card: AnswerCard) -> String? {
        // Includes the store's exact empty, denied and not-connected outcomes.
        if let text = data["text"] as? String, !text.isEmpty { return text }
        guard AppLanguage.isEnglish else { return count(for: read, data: data, card: card) }
        func counted(_ count: Int, _ noun: String, _ when: String = "") -> String {
            let head = data["note"] == nil ? String(localized: "You have", bundle: .module, comment: "DownloadedDayRead") : String(localized: "Showing the first", bundle: .module, comment: "DownloadedDayRead")
            return "\(head) \(AnswerCardBuilders.count(count, of: noun))\(when)."
        }
        switch read {
        case .calendar(let range):
            guard let rows = data["events"] as? [[String: any Sendable]] else { return nil }
            return counted(rows.count, "event", " " + AnswerCardBuilders.name(for: range).lowercased())
        case .reminders(let filter):
            guard let rows = data["reminders"] as? [[String: any Sendable]] else { return nil }
            switch filter {
            case .all_open: return counted(rows.count, "open reminder")
            case .overdue: return counted(rows.count, "overdue reminder")
            default: return counted(rows.count, "reminder", " " + AnswerCardBuilders.name(for: filter).lowercased())
            }
        case .health(.workouts):
            guard let rows = data["workouts"] as? [String] else { return nil }
            return counted(rows.count, "recent workout")
        case .health:
            // Health dates each reading. Don't call an older sample "last
            // night", or substitute a secondary metric for a missing one.
            if let note = data["note"] as? String { return note }
            return (data["readings"] as? [String])?.first.map { String(localized: "Latest available: \($0)", bundle: .module, comment: "Explanatory text · DownloadedDayRead") }
        case .switchedOff: return nil
        }
    }

    /// The same answer outside English: what was read, then how many. "You have
    /// 3 events today" is four pieces in an order only English puts them in;
    /// "Heute: 3 Termine." is two that stand in any language. The rows are on
    /// the card, which also says when there are more than it lists.
    private static func count(for read: SystemModelReads.Read, data: [String: any Sendable], card: AnswerCard) -> String? {
        func rows(_ key: String) -> Int? { (data[key] as? [Any])?.count }
        let marks = AppLanguage.marks
        switch read {
        case .calendar(let range):
            return rows("events").map { "\(AnswerCardBuilders.name(for: range))\(marks.colon)\(Format.counted($0, "event"))\(marks.stop)" }
        case .reminders(let filter):
            return rows("reminders").map { count in
                switch filter {
                case .all_open: "\(Format.counted(count, "open reminder"))\(marks.stop)"
                case .overdue: "\(Format.counted(count, "overdue reminder"))\(marks.stop)"
                default: "\(AnswerCardBuilders.name(for: filter))\(marks.colon)\(Format.counted(count, "reminder"))\(marks.stop)"
                }
            }
        case .health(.workouts):
            return rows("workouts").map { "\(Format.counted($0, "recent workout"))\(marks.stop)" }
        case .health: return AnswerCardBuilders.healthSentence(for: card)
        case .switchedOff: return nil
        }
    }
}

/// An OS read can outlive a cancelled task. Release the engine gate on timeout
/// or Stop; a late result has no consumer. Shared with the Apple tools.
public enum ToolReadDeadline {
    public static let standard: Duration = .seconds(12)

    public static func value<T: Sendable>(within deadline: Duration, _ operation: @escaping @Sendable () async -> T) async -> T? {
        guard !Task.isCancelled else { return nil }
        let (result, reply) = AsyncStream<T>.makeStream(bufferingPolicy: .bufferingOldest(1))
        let work = Task {
            guard !Task.isCancelled else { return }
            reply.yield(await operation())
            reply.finish()
        }
        let timer = Task {
            try await Task.sleep(for: deadline)
            reply.finish()
        }
        defer { reply.finish(); work.cancel(); timer.cancel() }
        var iterator = result.makeAsyncIterator()
        return await iterator.next()
    }
}
