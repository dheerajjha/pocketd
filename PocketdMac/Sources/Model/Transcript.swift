import Foundation
import PocketdKit

/// The sidebar's grouping: roughly when a conversation happened, which is what people remember about one.
enum ChatDays {
    struct Group: Identifiable, Equatable {
        var title: String
        var chats: [ChatModel.Summary]
        var id: String { title }
    }

    static func group(_ chats: [ChatModel.Summary], now: Date = Date(), calendar: Calendar = .current) -> [Group] {
        var groups = [String(localized: "Today"), String(localized: "Yesterday"), String(localized: "This week"), String(localized: "This month"), String(localized: "Older")].map { Group(title: $0, chats: []) }
        for chat in chats {
            let days = Format.dayGap(from: chat.updatedAt, to: now, calendar: calendar)
            let index = switch days {
            case ...0: 0
            case 1: 1
            case 2..<7: 2
            case 7..<31: 3
            default: 4
            }
            groups[index].chats.append(chat)
        }
        return groups.filter { !$0.chats.isEmpty }
    }
}

/// A conversation as Markdown, for a file or the clipboard.
enum TranscriptText {
    static func markdown(_ conversation: Conversation, brain: String?, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        var style = Date.FormatStyle(date: .long, time: .shortened, locale: locale)
        style.timeZone = timeZone
        var lines = ["# \(conversation.displayTitle)", ""]
        lines.append([conversation.createdAt.formatted(style), brain].compactMap { $0 }.joined(separator: " · "))
        for message in conversation.messages where message.role != .system {
            lines.append("")
            lines.append(message.role == .user ? "**You**" : "**Pocketd**")
            lines.append("")
            if !message.images.isEmpty { lines.append("_\(Format.counted(message.images.count, "picture"))_") }
            if !message.content.isEmpty { lines.append(message.content) }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// A file name from a title: nothing a disk or a shell trips over, and never empty.
    static func fileName(for conversation: Conversation) -> String {
        let kept = conversation.displayTitle
            .components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|\n").union(.controlCharacters))
            .joined(separator: " ")
            .split(separator: " ").joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". …"))
        return (kept.isEmpty ? String(localized: "Conversation") : String(kept.prefix(60)))
    }
}

/// One request in the log, in the columns the Mac shows.
extension RequestLogEntry {
    /// "192.168.1.9", or this Mac by name rather than by its loopback address.
    var source: String {
        guard let clientAddress else { return mac("Unknown") }
        return AnalyticsMapping.isExternal(clientAddress: clientAddress) ? clientAddress : mac("This Mac")
    }

    var outcomeText: String { outcome ?? String(localized: "Answering…") }

    var speedText: String? {
        guard let rate = tokensPerSecond, rate > 0, (completionTokens ?? 0) > 0 else { return nil }
        return rate.formatted(.number.precision(.fractionLength(rate < 10 ? 1 : 0)))
    }

    var durationText: String? {
        guard let duration, duration > 0 else { return nil }
        return duration < 60
            ? "\(duration.formatted(.number.precision(.fractionLength(1)))) s"
            : Format.duration(duration)
    }

    var tokenText: String? {
        guard let promptTokens, let completionTokens, promptTokens + completionTokens > 0 else { return nil }
        return mac("\(Format.count(promptTokens)) in, \(Format.count(completionTokens)) out")
    }
}
