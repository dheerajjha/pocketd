#if DEBUG
import Foundation
import PocketdKit

// Parts with nothing behind them, for the tests and the screenshots.

/// The package's engine that answers with the question. It has nothing to configure.
extension EchoEngine: ServingEngine {
    func updateDefaultSampling(_ parameters: SamplingParameters) {}
    func updateContextTokens(_ tokens: Int) {}
    func updateThinking(networkAllowed: Bool) {}
}

/// Apple's model, in whatever state is wanted.
actor StandInBuiltIn: BuiltInEngine {
    nonisolated var backendName: String { "stand-in" }
    private let state: BuiltInBrainAvailability
    private let echo = EchoEngine(model: .builtIn)

    init(_ state: BuiltInBrainAvailability = .notEligible) { self.state = state }

    func availability() -> BuiltInBrainAvailability { state }
    func loadedModel() async -> ModelRecord? { state == .available ? .builtIn : nil }
    func load(model: ModelRecord) throws {
        guard state == .available else { throw SystemModelFailure.unavailable(state) }
    }
    func unload() {}
    func generate(_ request: GenerationRequest) async throws -> AsyncThrowingStream<GenerationEvent, any Error> {
        try await echo.generate(request)
    }
}

/// Remembers what was put on the network instead of putting it there.
final class StandInAdvertiser: ServerAdvertising, @unchecked Sendable {
    private let lock = NSLock()
    private var shown: (port: UInt16, model: String?)?

    var advertised: (port: UInt16, model: String?)? { lock.withLock { shown } }

    func start(port: UInt16, name: String, model: String?, requiresAuth: Bool) { lock.withLock { shown = (port, model) } }
    func stop() { lock.withLock { shown = nil } }
}

extension Dependencies {
    /// Everything in one folder that can be thrown away, and nothing that leaves the process.
    static func standIns(
        folder: URL, defaults: UserDefaults, memory: Int64 = 24 * 1_073_741_824,
        engine: any ServingEngine = EchoEngine(model: nil), builtIn: BuiltInBrainAvailability = .notEligible,
        analytics: any AnalyticsSink = NoAnalytics(), advertiser: any ServerAdvertising = StandInAdvertiser(),
        isPortTaken: @escaping @Sendable (UInt16) async -> Bool = { _ in false },
        localAddress: @escaping @Sendable () -> String? = { "192.168.1.31" }
    ) -> Dependencies {
        let models = folder.appendingPathComponent("Models", isDirectory: true)
        let conversations = folder.appendingPathComponent("Conversations", isDirectory: true)
        for directory in [models, conversations] {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return Dependencies(
            modelsDirectory: models,
            conversationsDirectory: conversations,
            defaults: defaults, physicalMemoryBytes: memory, makeEngine: { _ in engine }, builtIn: StandInBuiltIn(builtIn),
            analytics: analytics, advertiser: advertiser, computerName: "Studio",
            isPortTaken: isPortTaken, freePort: { $0 + 1 }, localAddress: localAddress
        )
    }
}
#endif
