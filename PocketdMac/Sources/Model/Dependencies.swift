import Foundation
import PocketdKit

enum SettingsPage: Hashable, CaseIterable { case general, server, chat, privacy, pro }

// What the app's state needs from outside itself. Everything in Model/ is written against these, so the tests and the
// screenshots can run it with an engine that has no weights, in folders of their own.

/// The engine behind the server, and behind the chat when a downloaded brain is in use. `LlamaEngine` in the app.
protocol ServingEngine: InferenceEngine {
    func updateDefaultSampling(_ parameters: SamplingParameters) async
    func updateContextTokens(_ tokens: Int) async
    func updateThinking(networkAllowed: Bool) async
}

/// Apple's on-device model. It answers the chat only: like the iPhone app, the server never lends it to anyone.
protocol BuiltInEngine: InferenceEngine {
    func availability() async -> BuiltInBrainAvailability
}

/// The shared Ask engine owns the personal tools and checks the submitted turn. Only
/// the underlying GGUF engine is passed to the listener, irrespective of this choice.
protocol PersonalEngine: InferenceEngine {
    func use(_ choice: BrainChoice?) async
    func connect(calendar: Bool, reminders: Bool) async
    func checkCloud() async -> AppleCloudStatus
    func generateWithoutTools(_ request: GenerationRequest) async throws -> AsyncThrowingStream<GenerationEvent, any Error>
    var toolGate: ToolGate.Decision { get async }
}

/// Puts the server's name on the local network.
protocol ServerAdvertising: Sendable {
    func start(port: UInt16, name: String, model: String?, requiresAuth: Bool)
    func stop()
}

@MainActor
struct Dependencies {
    var modelsDirectory: URL
    var conversationsDirectory: URL
    var defaults: UserDefaults
    var physicalMemoryBytes: Int64
    /// The engine finds a brain's files through the store that downloaded them.
    var makeEngine: (ModelStore) -> any ServingEngine
    var builtIn: any BuiltInEngine
    var analytics: any AnalyticsSink
    var advertiser: any ServerAdvertising
    /// What other devices see this Mac called.
    var computerName: String
    var isPortTaken: @Sendable (UInt16) async -> Bool
    var freePort: @Sendable (UInt16) async -> UInt16?
    var localAddress: @Sendable () -> String?
    var assistant: ((any ServingEngine) -> (any PersonalEngine)?)? = nil
    var daySource: (any DaySource)? = nil
}

/// The preference keys. Those the iPhone app also has keep its names.
enum Keys {
    static let serverShouldRun = "pocketd.serverShouldRun"
    static let instructions = "pocketd.systemPrompt"
    static let preferredDownload = "pocketd.loadedModel"
    static let analyticsConsent = "pocketd.analyticsConsent"
    static let completedWelcome = "pocketd.completedOnboarding"
    static let currentConversation = "pocketd.mainConversation"
    static let builtInAvailability = "pocketd.builtInAvailability"
    static let releaseAfter = "pocketd.idleOffloadSeconds"
    static let showsMenuBarItem = "pocketd.mac.showsMenuBarItem"
    static let switchSound = "pocketd.mac.switchSound"
    static let chatTextSize = "pocketd.mac.chatTextSize"
    static let calendar = "pocketd.calendarTools"
    static let reminders = "pocketd.reminderTools"
    static let name = "pocketd.firstName"
    static let introOffer = "pocketd.introOfferSeen"
}
