import Foundation

/// A change asked for in a language other than English, made by the phone.
///
/// In English a brain fills in the title and the time and `ModelWriteIntent`
/// checks them against the sentence. That check needs an English grammar on one
/// side and a brain that copies words exactly on the other, and asked in
/// Japanese it has neither. So nothing is left to a brain here: `AskCommand`
/// has already read the whole of the change out of the sentence, and this makes
/// it — the same body, the same duplicate check, the same receipt and the same
/// card as a brain's call, for all three brains, and with nothing sent to Apple
/// when Private Cloud Compute is the one chosen.
///
/// A sentence that asks for a change and could not be read whole gets the reply
/// that says how to ask, straight away. A brain asked about it instead says
/// "Done!", in a language nobody here can check.
public enum PhoneChange {
    /// The write body for a change, from the app: it owns EventKit.
    public typealias Body = @Sendable (AskCommand) async -> ModelWriteTurn.Payload

    /// The stream that answers this request, or nil when it is for a brain.
    ///
    /// The words are `ModelWriteTurn.reporting`'s to add, as they are for every
    /// other change: the receipt when something was tried, and otherwise how to
    /// ask for it. A switched-off ability is not tried.
    public static func answer(
        _ request: GenerationRequest, enabled: Set<CapabilityGroup>, body: @escaping Body
    ) -> AsyncThrowingStream<GenerationEvent, any Error>? {
        guard let turn = request.modelWriteTurn, turn.unread != nil || turn.intent?.command != nil else { return nil }
        return AsyncThrowingStream { output in
            let work = Task {
                if let command = turn.intent?.command, enabled.contains(group(for: command.change)) {
                    let call = toolCall(for: command)
                    output.yield(.toolCallStarted(name: call.name))
                    let started = Date()
                    let result = await ToolResult.withCard(from: call.name, arguments: call.arguments) {
                        await ToolContext.$origin.withValue(request.origin) {
                            await ModelWriteTurn.$current.withValue(turn) { await body(command) }
                        }
                    }
                    DiagnosticLog.record(.toolCall(
                        name: call.name,
                        outcome: ToolResult.outcome(of: result.data),
                        milliseconds: Int(Date().timeIntervalSince(started) * 1000)
                    ))
                    if let card = result.card { output.yield(.answerCard(card)) }
                }
                output.yield(.finished(reason: Task.isCancelled ? .cancelled : .stop, usage: TokenUsage()))
                output.finish()
            }
            output.onTermination = { _ in work.cancel() }
        }
    }

    static func group(for change: SystemToolPolicy.Change) -> CapabilityGroup {
        change == .addEvent ? .calendar : .reminders
    }

    /// The change as the tool call a brain would have made for it: what the
    /// card reads its heading and its Undo from.
    static func toolCall(for command: AskCommand) -> (name: String, arguments: String) {
        var arguments: [String: any Sendable] = ["title": command.title]
        switch command.change {
        case .addEvent:
            arguments["action"] = CalendarAction.create.rawValue
            arguments["start"] = command.when
            return (PersonalDataToolNames.calendar, ToolResult.encode(arguments))
        case .addReminder, .tickOff:
            arguments["action"] = (command.change == .tickOff ? ReminderAction.complete : .create).rawValue
            arguments["when"] = command.when
            return (PersonalDataToolNames.reminders, ToolResult.encode(arguments))
        }
    }
}
