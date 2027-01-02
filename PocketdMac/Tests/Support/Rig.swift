import Foundation
import Testing
@testable import PocketdKit

/// The whole of the app's state on stand-in parts, in a folder and a preferences file of its own.
///
/// The server in it is the real one, on 127.0.0.1 and a port the system picks. What stands in is the engine, Apple's
/// model, Bonjour, the App Store's answer and where events go.
@MainActor
final class Rig {
    static let gigabyte: Int64 = 1_073_741_824

    let folder: URL
    let defaults: UserDefaults
    let analytics = RecordingAnalytics()
    let advertiser = StandInAdvertiser()
    let app: AppState
    private let suite: String

    var brains: BrainLibrary { app.brains }
    var chat: ChatModel { app.chat }
    var server: ServerModel { app.server }

    /// - Parameter after: The app this one is a relaunch of. It opens the same folder and the same preferences.
    init(
        brains ids: [String] = [], memory: Int64 = 24 * gigabyte, engine: any ServingEngine = EchoEngine(model: nil),
        builtIn: BuiltInBrainAvailability = .notEligible, after earlier: Rig? = nil,
        isPortTaken: @escaping @Sendable (UInt16) async -> Bool = { _ in false },
        localAddress: @escaping @Sendable () -> String? = { "192.168.1.31" }, day: (any DaySource)? = nil
    ) throws {
        let name = "pocketd.tests.\(UUID().uuidString)"
        suite = earlier?.suite ?? name
        folder = earlier?.folder ?? FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        defaults = try #require(UserDefaults(suiteName: suite))
        var dependencies = Dependencies.standIns(
            folder: folder, defaults: defaults, memory: memory, engine: engine, builtIn: builtIn,
            analytics: analytics, advertiser: advertiser, isPortTaken: isPortTaken, localAddress: localAddress
        )
        dependencies.daySource = day
        if earlier == nil {
            var configuration = ServerModel.firstConfiguration(physicalMemoryBytes: memory)
            configuration.port = 0
            ServerConfigurationStore(defaults: defaults).save(configuration)
            try Self.put(ids, in: dependencies.modelsDirectory)
        }
        app = AppState(dependencies)
        app.isPro = true
    }

    /// Everything a launch does, except that nothing here waits for a window.
    func start() async { await app.start(isFirstLaunch: false) }

    func remove() async {
        await server.stop()
        app.tearDown()
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }

    deinit {
        let owner = app
        Task { @MainActor in owner.tearDown() }
    }

    /// Small files that pass for downloaded brains: the store checks names, sizes and fingerprints, not weights.
    static func put(_ ids: [String], in directory: URL) throws {
        var manifest: [String: ModelRecord] = [:]
        for id in ids {
            var record = try #require(ModelCatalog.model(withID: id))
            let weights = Data("weights of \(id)".utf8)
            record.sizeBytes = Int64(weights.count)
            try weights.write(to: directory.appendingPathComponent("\(id).gguf"))
            if record.projectorFilename != nil {
                record.projectorSizeBytes = Int64(weights.count)
                try weights.write(to: directory.appendingPathComponent("\(id).mmproj.gguf"))
            }
            manifest[id] = record
        }
        guard !manifest.isEmpty else { return }
        try JSONEncoder().encode(manifest).write(to: directory.appendingPathComponent("manifest.json"))
    }

    // MARK: Asking over HTTP

    struct Reply {
        var status: Int
        var body: Data
        var text: String { String(decoding: body, as: UTF8.self) }
        var json: [String: Any] { (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:] }
    }

    /// As another app on this Mac would, with the key unless told otherwise.
    func ask(_ path: String, _ body: [String: Any]? = nil, key: String? = nil, anonymous: Bool = false) async throws -> Reply {
        var request = URLRequest(url: server.localURL.appendingPathComponent(path))
        if !anonymous { request.setValue("Bearer \(key ?? server.configuration.apiKey)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        return Reply(status: (response as? HTTPURLResponse)?.statusCode ?? 0, body: data)
    }
}

/// Waits for something that happens on another task, and fails with what it was if it never does.
@MainActor
func eventually(
    _ what: Comment, within limit: Duration = .seconds(10), sourceLocation: SourceLocation = #_sourceLocation,
    _ condition: () -> Bool
) async {
    let deadline = ContinuousClock.now.advanced(by: limit)
    while !condition() {
        guard ContinuousClock.now < deadline else {
            Issue.record("never happened: \(what)", sourceLocation: sourceLocation)
            return
        }
        try? await Task.sleep(for: .milliseconds(10))
    }
}

/// An engine that does what a test says: fails to load, fails to answer, or answers slowly enough to be stopped.
actor ScriptedEngine: ServingEngine {
    nonisolated var backendName: String { "scripted" }
    private var model: ModelRecord?
    private var loadFailure: (any Error)?
    /// Thrown one a question, oldest first. After the last, it answers.
    private var failures: [any Error]
    private let words: [String]
    private let pause: Duration
    private(set) var asked: [GenerationRequest] = []
    private(set) var loads = 0
    private(set) var contextTokens: Int?

    init(_ words: [String] = ["Fine."], pause: Duration = .zero, loadFailure: (any Error)? = nil, failures: [any Error] = []) {
        self.words = words
        self.pause = pause
        self.loadFailure = loadFailure
        self.failures = failures
    }

    func loadedModel() -> ModelRecord? { model }
    func load(model: ModelRecord) throws {
        loads += 1
        if let loadFailure { throw loadFailure }
        self.model = model
    }
    func unload() { model = nil }
    func mend() { loadFailure = nil }
    func updateDefaultSampling(_ parameters: SamplingParameters) {}
    func updateContextTokens(_ tokens: Int) { contextTokens = tokens }
    func updateThinking(networkAllowed: Bool) {}

    func generate(_ request: GenerationRequest) throws -> AsyncThrowingStream<GenerationEvent, any Error> {
        asked.append(request)
        if !failures.isEmpty { throw failures.removeFirst() }
        let (words, pause) = (words, pause)
        return AsyncThrowingStream { continuation in
            let task = Task {
                for word in words {
                    if pause > .zero { try? await Task.sleep(for: pause) }
                    if Task.isCancelled { return continuation.finish(throwing: InferenceError.cancelled) }
                    continuation.yield(.token(word))
                }
                continuation.yield(.finished(reason: .stop, usage: TokenUsage(promptTokens: 10, completionTokens: words.count)))
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
