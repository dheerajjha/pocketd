import Foundation
import PocketdKit

/// AppKit changes selection synchronously. Order edits, checkpoints and deletion on the same
/// queue so a failed save can veto *this* selection, and no queued edit can revive a deletion.
/// Same files and dates as ConversationStore, which reads them on every launch.
final class TranscriptFiles: Sendable {
    private let queue = DispatchQueue(label: "dev.pocketd.transcripts", qos: .userInitiated)
    let directory: URL

    init(_ directory: URL) { self.directory = directory }

    func all() async -> [Conversation] { await ConversationStore(directory: directory).all() }

    private func file(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".json") }

    private func persist(_ thread: Conversation) throws {
        let url = file(thread.id)
        if thread.isEmpty {
            guard FileManager.default.fileExists(atPath: url.path) else { return }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let old = try decoder.decode(Conversation.self, from: Data(contentsOf: url))
            if old.messages.isEmpty { try FileManager.default.removeItem(at: url) }
            return
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(thread).write(to: url, options: .atomic)
    }

    func schedule(_ thread: Conversation, completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        queue.async { [self] in
            let saved = (try? persist(thread)) != nil
            DispatchQueue.main.async { completion(saved) }
        }
    }

    func saveBeforeLeaving(_ thread: Conversation) throws { try queue.sync { try persist(thread) } }

    func delete(_ id: UUID) throws {
        try queue.sync {
            let url = file(id)
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        }
    }

    /// Include a transcript this version couldn't decode. Its filename is still
    /// the conversation ID. Never sweep the parent Application Support folder.
    func deleteAll() throws {
        try queue.sync {
            let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isRegularFileKey])
            for url in urls where url.pathExtension == "json" && UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil {
                if try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true { try FileManager.default.removeItem(at: url) }
            }
        }
    }
}
