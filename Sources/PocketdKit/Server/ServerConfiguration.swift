import Foundation

public struct ServerConfiguration: Sendable, Equatable, Codable {
    public enum Binding: String, Sendable, Codable, CaseIterable, Identifiable {
        /// 127.0.0.1 — reachable only from apps on this phone.
        case loopback
        /// 0.0.0.0 — reachable from every device on the Wi-Fi network.
        case localNetwork

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .loopback: String(localized: "This device only", bundle: .module, comment: "Title · ServerConfiguration")
            case .localNetwork: String(localized: "Local network", bundle: .module, comment: "ServerConfiguration")
            }
        }
    }

    /// Ollama's default port, chosen so that a client already pointed at a
    /// desktop Ollama needs only its host changed, not its port.
    public var port: UInt16
    public var binding: Binding
    /// Off is allowed but never the default. A model endpoint on an open port
    /// is a stranger's free GPU, and hotel Wi-Fi is not a trusted network.
    public var requiresAuth: Bool
    public var apiKey: String
    public var allowCORS: Bool
    /// A phone has one GPU and a thermal ceiling. Serving two generations at
    /// once makes both slower than serving them in turn.
    public var maxConcurrentRequests: Int
    /// Hard cap on prompt + completion, independent of what the weights claim
    /// to support. KV cache is the thing that actually exhausts the device.
    public var maxContextTokens: Int
    /// Keep the screen awake while listening. iOS suspends a backgrounded app
    /// and drops its listening socket, so a locked phone is an offline server.
    public var keepAwakeWhileServing: Bool
    /// Stop serving when the battery drops below this, so an overnight server
    /// does not leave the user with a dead phone.
    public var pauseBelowBatteryLevel: Double
    /// How long a connection may go quiet before the server drops it.
    ///
    /// FlyingFox defaults this to 15 seconds, which is right for a web server
    /// and catastrophic for an inference server: a non-streamed completion
    /// writes nothing until the last token, so on a phone at 5-25 tok/s every
    /// response longer than about 200 tokens is killed mid-generation and the
    /// client gets a 500 with an empty body. Streaming survived only because
    /// each token resets the clock. The default here is the wall-clock cost of
    /// a full context at a pessimistic three tokens a second.
    /// What a request inherits for every sampling field it does not send.
    ///
    /// Here rather than in the app because it is server state: a client that
    /// omits `temperature` is asking for the server's default, and until now
    /// that default was a literal buried in the engine that nobody could see
    /// or change.
    /// Note the repeat penalty: llama.cpp's own default is 1.0 and
    /// `SamplingParameters.default` says so, because that is the documented
    /// truth. What ships here is 1.1, which is what pocketd has always
    /// actually applied — it inherited LocalLLMClient's value by never setting
    /// the field. Every model in the catalogue is between 0.3B and 4B, and at
    /// 1.0 models that small fall into loops often enough that "correcting"
    /// this to the documented default would be a visible regression sold as a
    /// bug fix. It is a setting now, so anyone who disagrees can move it.
    /// Whether a reasoning model is asked to reason — for other devices.
    ///
    /// The phone's own chat, brief and routines never think, whatever this
    /// says (`ThinkingPolicy`). Qwen3 opens almost every answer with several
    /// hundred tokens of working before the first word; on a phone that is
    /// tens of seconds behind a collapsed disclosure, and the brief, capped at
    /// 160 tokens, ran out inside `<think>` and never got written at all. A
    /// laptop asking over the network is somebody else's software and may
    /// want the working, so the switch is theirs.
    ///
    /// Applied with Qwen's documented `/no_think` soft switch rather than the
    /// `enable_thinking` template flag, because the flag needs the renderer's
    /// `additionalContext`, which LocalLLMClient 0.5.0 exposes for its MLX
    /// backend only and marks `TODO: public API`. See `ThinkingSwitch` for the
    /// families it reaches and the ones it cannot.
    public var reasoningEnabled: Bool = true

    /// How hot this phone may get before it stops answering.
    ///
    /// Beside `pauseBelowBatteryLevel` because they are the same kind of
    /// decision: both trade the device's wellbeing against staying reachable,
    /// and only the person holding it knows which way that should go today.
    public var thermalTolerance: ThermalTolerance = .pausesWhenHot

    public var sampling: SamplingParameters = {
        var shipped = SamplingParameters.default
        shipped.repeatPenalty = 1.1
        return shipped
    }()

    public var connectionTimeout: TimeInterval

    public init(
        port: UInt16 = 11434,
        binding: Binding = .localNetwork,
        requiresAuth: Bool = true,
        apiKey: String = ServerConfiguration.generateAPIKey(),
        allowCORS: Bool = true,
        maxConcurrentRequests: Int = 1,
        maxContextTokens: Int = 4096,
        keepAwakeWhileServing: Bool = true,
        pauseBelowBatteryLevel: Double = 0.15,
        connectionTimeout: TimeInterval? = nil
    ) {
        self.port = port
        self.binding = binding
        self.requiresAuth = requiresAuth
        self.apiKey = apiKey
        self.allowCORS = allowCORS
        self.maxConcurrentRequests = maxConcurrentRequests
        self.maxContextTokens = maxContextTokens
        self.keepAwakeWhileServing = keepAwakeWhileServing
        self.pauseBelowBatteryLevel = pauseBelowBatteryLevel
        self.connectionTimeout = connectionTimeout ?? Self.timeout(forContext: maxContextTokens)
    }

    /// The wall-clock cost of generating a full context at three tokens a
    /// second — slower than any phone this runs on, which is the point.
    public static func timeout(forContext tokens: Int) -> TimeInterval {
        max(120, Double(tokens) / 3.0)
    }

    public static func generateAPIKey() -> String {
        "pk-" + (0..<32).map { _ in "abcdefghijklmnopqrstuvwxyz0123456789".randomElement()! }
                        .reduce(into: "") { $0.append($1) }
    }

    public func baseURL(host: String) -> URL {
        URL(string: "http://\(host):\(port)")!
    }
}
