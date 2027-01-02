#if DEBUG
import Foundation
import PocketdKit

/// The real server and chat with no window, no Dock icon and nothing on the network but this Mac, for checking them with
/// `curl` and `scripts/smoke.sh`.
///
///     Pocketd.app/Contents/MacOS/Pocketd -serve <folder> [-port 11534] [-brain smollm2-360m] [-pause 20] [-ask "A question"]
///
/// Downloads the brain into the folder the way the app does if it isn't there, pausing once and resuming at the percentage
/// `-pause` gives, prints the address, the key and a pairing code, answers `-ask` through the app's own chat, and serves
/// until it is killed. Everything it keeps is in the folder.
@MainActor
enum Headless {
    static var isRequested: Bool { CommandLine.arguments.contains("-serve") }

    private struct NoAdvertiser: ServerAdvertising {
        func start(port: UInt16, name: String, model: String?, requiresAuth: Bool) {}
        func stop() {}
    }

    private static func value(_ flag: String) -> String? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    static func run() -> Never {
        Task { @MainActor in
            await serve()
        }
        RunLoop.main.run()
        exit(0)
    }

    private static func say(_ line: String) {
        print(line)
        fflush(stdout)
    }

    private static func serve() async {
        guard let path = value("-serve") else { exit(64) }
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        let models = folder.appendingPathComponent("Models", isDirectory: true)
        let conversations = folder.appendingPathComponent("Conversations", isDirectory: true)
        for directory in [models, conversations] {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let suite = "pocketd.headless"
        guard let defaults = UserDefaults(suiteName: suite) else { exit(1) }
        defaults.removePersistentDomain(forName: suite)

        let app = AppState(Live.dependencies(models: models, conversations: conversations, defaults: defaults, advertiser: NoAdvertiser()))
        app.isPro = true
        app.releaseAfter = .never
        await app.server.change { $0.port = value("-port").flatMap(UInt16.init) ?? 11534 }
        await app.start(isFirstLaunch: true)

        let id = value("-brain") ?? "smollm2-360m"
        if !app.brains.isInstalled(id) {
            guard var record = ModelCatalog.model(withID: id) else { say("no brain called \(id)"); exit(64) }
            // Exercise the real resumable downloader with a cached catalogue file in a
            // local test fixture. ModelStore still verifies the original byte count.
            if let port = value("-mirror-port").flatMap(UInt16.init) {
                record.sourceURL = URL(string: "http://127.0.0.1:\(port)/")?.appendingPathComponent(record.filename)
            }
            say("downloading \(record.displayName), \(byteText(record.totalDownloadBytes))")
            app.brains.download(record)
            var shown = -1
            var pauseAt = value("-pause").flatMap(Int.init)
            while !app.brains.isInstalled(id) {
                try? await Task.sleep(for: .milliseconds(250))
                guard let transfer = app.brains.transfers[id] else {
                    if app.brains.isInstalled(id) { break }
                    say("download stopped"); exit(1)
                }
                switch transfer.state {
                case let .failed(reason), let .paused(reason): say("download stopped: \(reason)"); exit(1)
                default: break
                }
                let percent = Int(transfer.fraction * 100)
                if percent / 10 != shown / 10 { say("  \(percent)%"); shown = percent }
                if let at = pauseAt, percent >= at {
                    pauseAt = nil
                    await app.brains.pause(id)
                    if case let .paused(sentence)? = app.brains.transfers[id]?.state { say("  at \(percent)%: \(sentence)") }
                    app.brains.download(record)
                    while app.brains.transfers[id]?.state == .waiting { try? await Task.sleep(for: .milliseconds(20)) }
                    say("  resumed at \(Int((app.brains.transfers[id]?.fraction ?? 0) * 100))%")
                }
            }
        }
        app.brains.use(.downloaded(id: id))
        say("installed: \(app.brains.installed.map(\.id).joined(separator: ", "))")

        if let question = value("-ask") {
            app.chat.draft = question
            app.chat.send(anyway: true)
            while app.chat.isReplying { try? await Task.sleep(for: .milliseconds(50)) }
            say("asked: \(question)")
            say("answered: \(app.chat.messages.last?.content ?? "nothing")")
            if let speed = app.chat.speed(app.chat.messages.count - 1) {
                say("speed: \(speed.tokensPerSecond.formatted(.number.precision(.fractionLength(0)))) tokens/s in \(speed.seconds.formatted(.number.precision(.fractionLength(1)))) s")
            }
            if let failure = app.chat.failure { say("failed: \(failure.sentence)") }
        }

        await app.server.start()
        if let problem = app.server.problem { say("server: \(problem.sentence)"); exit(1) }
        await app.server.newPairingCode()
        try? await Task.sleep(for: .milliseconds(200))
        say("address: \(app.server.mainURL.absoluteString)")
        say("key: \(app.server.configuration.apiKey)")
        say("pairing code: \(app.server.pairing.code ?? "none")")
        say("ready")
    }
}
#endif
