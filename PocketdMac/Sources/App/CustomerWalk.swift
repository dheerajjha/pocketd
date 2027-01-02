#if DEBUG
import AppKit
import PocketdKit
import SwiftUI

/// These are the accessibility nodes of this process's own parked window. Never send
/// clicks to the window server, activate another application, or touch the user's stores.
@objc private protocol WalkNode {
    @objc optional func accessibilityIdentifier() -> String?
    @objc optional func accessibilityChildren() -> [Any]?
    @objc optional func accessibilityPerformPress() -> Bool
}

@MainActor enum CustomerWalk {
    private struct Failure: Error, CustomStringConvertible { let description: String }

    static func screen() -> Snapshots.Screen {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "-walk"), args.indices.contains(index + 1),
              let facts = ProStage.facts, !facts.purchased, ProStage.offer == .unavailable else {
            fatalError("Use -walk <isolated Models folder> -pocketd.proOverride off -pocketd.proOffer unavailable")
        }
        let suite = "dev.pocketd.walk.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let conversations = root.appendingPathComponent("Conversations")
        try? FileManager.default.createDirectory(at: conversations, withIntermediateDirectories: true)
        var config = ServerModel.firstConfiguration(physicalMemoryBytes: Int64(ProcessInfo.processInfo.physicalMemory))
        config.port = 0
        ServerConfigurationStore(defaults: defaults).save(config)
        var deps = Live.dependencies(models: URL(fileURLWithPath: args[index + 1]), conversations: conversations,
                                     defaults: defaults, advertiser: StandInAdvertiser())
        // A ready local option lets us finish setup without a second model download. The
        // subsequent chat, model store, server, keys and pairing use the production paths.
        deps.builtIn = StandInBuiltIn(.available)
        let app = AppState(deps)
        let pro = ProStore(sample: .locked)
        var screen = Snapshots.Screen("walk") { MainWindow().environment(app).environment(pro) }
        let exercise: @MainActor (NSWindow) async throws -> Void = { window in
            let method = NSSelectorFromString("accessibilitySetValue:forAttribute:")
            if NSApp.responds(to: method) { NSApp.perform(method, with: NSNumber(value: true), with: "AXEnhancedUserInterface" as NSString) }
            await app.start(isFirstLaunch: true)
            let id = "smollm2-360m"
            let extended = args.contains("-extended")
            try check(app.brains.isInstalled(id), "verified SmolLM2 on disk")
            try await press("intro.next", window)
            try await press("intro.next", window)
            try await press("intro.next", window)
            try await press("intro.next", window)
            try await press("pro.close", window)
            try check(!app.needsWelcome && app.place == .server && !app.server.isRunning, "skip optional access and dismiss offer")
            try await press("server.power", window)
            try await press("pro.close", window)
            try check(!app.server.isWanted, "decline server upgrade")
            app.proChecked(isPro: true)
            app.brains.use(.downloaded(id: id))
            if extended {
                try Snapshots.switchSounds()
                try Snapshots.recordFrame(window, name: "switch-off")
                try await press("server.power", window, settle: .milliseconds(28))
                try await Snapshots.burst(window, name: "switch", count: 7, every: .milliseconds(50))
            } else { try await press("server.power", window) }
            try await wait("loopback listener") { app.server.isRunning && app.server.mainURL.host == "127.0.0.1" }
            let code = app.server.pairing.code
            try await press("server.code", window)
            try check(app.server.pairing.code != nil && app.server.pairing.code != code, "new pairing code")
            try await stream(app, in: window)
            if extended, let request = app.server.requests.first {
                try await press("request." + request.id.uuidString, window)
                try check(app.place == .requests && app.server.selectedRequest == request.id, "open the exact request")
                try Snapshots.recordFrame(window, name: "selected")
                try await press("requests.clear", window)
                try check(app.server.requests.isEmpty, "cleared request history")
                try await press("requests.undo", window)
                try check(app.server.requests.first?.id == request.id, "Undo restores the request")
                app.place = .server
            }
            try await press("server.power", window)
            try await wait("stop server") { !app.server.isRunning }
            try await press("server.openAsk", window)
            let text = "What is the capital of Japan? Answer in a short sentence."
            try type(text, in: window)
            try await wait("the text view updates the draft") { app.chat.draft == text && app.chat.canSend }
            try await Task.sleep(for: .milliseconds(370))
            try Snapshots.recordFrame(window, name: "editor")
            try await press("ask.send", window)
            try Snapshots.recordFrame(window, name: "after-send")
            try check(!app.chat.messages.isEmpty, "send accepted, ready=\(app.brains.readiness.canAnswer), waiting=\(app.chat.waitingID != nil)")
            try await wait("real chat reply", seconds: 60) { !app.chat.isReplying }
            try check(app.chat.messages.count == 2, "two turns, error: \(app.chat.failure?.sentence ?? "none")")
            try check(app.chat.messages.last?.content.isEmpty == false && app.chat.failure == nil, "SmolLM2 answered the editor")
            let thread = app.chat.currentID
            try type("Unfinished note", in: window)
            try await wait("typed another draft") { app.chat.draft == "Unfinished note" }
            try await press("ask.new", window)
            try check(app.chat.isBlank && app.chat.currentID != thread, "new chat")
            app.chat.open(thread)
            try check(app.chat.draft == "Unfinished note", "reopen draft")
            if extended { try await Self.conversations(app, in: window, returningTo: thread) }
            await app.finish()
            let relaunched = AppState(deps)
            await relaunched.start(isFirstLaunch: false)
            try check(!relaunched.needsWelcome && relaunched.chat.currentID == thread && relaunched.chat.draft == "Unfinished note", "restart")
            await relaunched.finish()
            relaunched.tearDown()
        }
        screen.exercise = { window in
            defer {
                defaults.removePersistentDomain(forName: suite)
                try? FileManager.default.removeItem(at: root)
            }
            do { try await exercise(window) } catch {
                try? Snapshots.recordFrame(window, name: "failure")
                await app.shutdown()
                throw error
            }
            await app.shutdown()
            try check(await app.brains.engine.loadedModel() == nil, "released model and Metal context")
        }
        return screen
    }

    private static func conversations(_ app: AppState, in window: NSWindow, returningTo original: UUID) async throws {
        let questions = ["What is the capital of France?", "What is the largest planet?", "Name three fruits.",
                         "Why is the sky blue?", "How many days are in a week?", "What is the opposite of cold?",
                         "What is the sum of 7 and 4?", "What is the capital of Canada?", "Name two cities in Japan."]
        for (index, question) in questions.enumerated() {
            try await press("ask.new", window)
            try type(question, in: window)
            try await wait("draft \(index + 2)") { app.chat.draft == question && app.chat.canSend }
            // The editor delegate updates the model synchronously; the Send
            // button's enabled state reaches accessibility on the next draw.
            try await Task.sleep(for: .milliseconds(270))
            if index.isMultiple(of: 2) {
                guard let field = find("ask.editor", in: window) as? NSTextView else { throw Failure(description: "no editor") }
                field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            } else {
                try await press("ask.send", window)
            }
            try await wait("accepted question \(index + 2)") { app.chat.messages.first?.content == question }
            try await wait("answer \(index + 2)", seconds: 60) { !app.chat.isReplying && app.chat.messages.count == 2 }
            try check(app.chat.failure == nil && app.chat.messages.last?.content.isEmpty == false, "nonempty local answer \(index + 2)")
        }
        try check(app.chat.summaries.count == 10, "ten distinct conversations")
        try Snapshots.recordFrame(window, name: "ten-chats")
        await app.chat.delete(app.chat.currentID)
        try await press("chat.undoDelete", window)
        try check(app.chat.summaries.count == 10 && !app.chat.isBlank, "Undo restores a deleted conversation")
        app.chat.open(original)
        try check(app.chat.draft == "Unfinished note", "the first draft survived nine conversations")
    }

    private static func stream(_ app: AppState, in window: NSWindow) async throws {
        let server = app.server
        var request = URLRequest(url: server.localURL.appendingPathComponent("api/chat"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + server.configuration.apiKey, forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": "smollm2-360m", "stream": true, "options": ["num_predict": 256],
            "messages": [["role": "user", "content": "Write a long story in ten paragraphs about an astronaut exploring a new planet."]]
        ])
        let answer = Task { try await URLSession.shared.data(for: request) }
        try await wait("server received an Ollama question", seconds: 25) { !server.requests.isEmpty }
        if CommandLine.arguments.contains("-extended") {
            try await Snapshots.burst(window, name: "inbound", count: 6, every: .milliseconds(60))
        } else { try Snapshots.recordFrame(window, name: "arrival") }
        try await wait("first live chunk", seconds: 40) { server.traffic.count > 0 }
        try await Snapshots.burst(window, name: "delivery", count: 6, every: .milliseconds(96))
        let (data, response) = try await answer.value
        let rows = data.split(separator: 10)
        let last = try JSONSerialization.jsonObject(with: Data(rows.last ?? Data.SubSequence())) as? [String: Any]
        try check((response as? HTTPURLResponse)?.statusCode == 200 && last?["done"] as? Bool == true && rows.count > 2,
                  "live stream finished")
        try await wait("menu bar parked") { server.traffic.flight.isStill && !server.isAnswering }
        try Snapshots.recordFrame(window, name: "idle")
    }

    private static func check(_ value: Bool, _ action: String) throws {
        guard value else { throw Failure(description: action) }
        print("ok: \(action)")
    }

    private static func wait(_ what: String, seconds: Int = 5, until done: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(seconds))
        while !done() {
            guard ContinuousClock.now < deadline else { throw Failure(description: what) }
            try await Task.sleep(for: .milliseconds(50))
        }
        try check(true, what)
    }

    private static func press(_ id: String, _ window: NSWindow, settle: Duration = .milliseconds(520)) async throws {
        try await wait(id) { find(id, in: window) != nil }
        _ = find(id, in: window)?.accessibilityPerformPress?()
        try await Task.sleep(for: settle)
    }

    private static func type(_ words: String, in window: NSWindow) throws {
        guard let view = find("ask.editor", in: window) as? NSTextView else { throw Failure(description: "no editor") }
        window.makeFirstResponder(view)
        view.insertText(words, replacementRange: NSRange(location: 0, length: (view.string as NSString).length))
    }

    private static func find(_ id: String, in window: NSWindow) -> WalkNode? {
        var sheet = window
        while let child = sheet.attachedSheet { sheet = child }
        guard let root = sheet.contentView?.superview else { return nil }
        var nodes = [unsafeBitCast(root as AnyObject, to: WalkNode.self)]
        var i = 0
        while i < min(5000, nodes.count) {
            let node = nodes[i]
            if node.accessibilityIdentifier?() == id { return node }
            nodes.append(contentsOf: (node.accessibilityChildren?() ?? []).map { unsafeBitCast($0 as AnyObject, to: WalkNode.self) })
            i += 1
        }
        return nil
    }
}
#endif
