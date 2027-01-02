import Foundation
import Observation
import PocketdKit

/// The server: whether it is on, where it answers, who may use it, and what it has been asked.
@MainActor
@Observable
final class ServerModel {
    enum Problem: Equatable {
        case portTaken(UInt16, free: UInt16?)
        case couldNotStart(UInt16)

        var sentence: String {
            switch self {
            case let .portTaken(port, _):
                port == 11434
                    ? mac("Another app is using port 11434. Try another port.")
                    : mac("Another app is using port \(String(port)).")
            case let .couldNotStart(port):
                mac("The server couldn't start on port \(String(port)). Try another port.")
            }
        }

        /// For the count of errors shown. Local numbers, like the iPhone app's own.
        var code: Int {
            switch self {
            case .portTaken: Int(EADDRINUSE)
            case .couldNotStart: -1
            }
        }
    }

    // MARK: State

    private(set) var state: InferenceServer.State = .stopped
    private(set) var configuration: ServerConfiguration
    /// What was asked for, as against what the socket is doing.
    private(set) var isWanted: Bool
    private(set) var problem: Problem?
    private(set) var requests: [RequestLogEntry] = []
    var selectedRequest: UUID?
    private(set) var canUndoClear = false
    @ObservationIgnored private var cleared: [RequestLogEntry] = []
    @ObservationIgnored private var restored: [RequestLogEntry] = []
    @ObservationIgnored private var forgetClear: Task<Void, Never>?
    private(set) var pairing = PairingSession.Snapshot()
    private(set) var condition: ServeCondition = .ok
    private(set) var isPluggedIn = true
    let traffic = Traffic()

    @ObservationIgnored let server: InferenceServer
    @ObservationIgnored private let brains: BrainLibrary
    @ObservationIgnored private let usage: UsageData
    @ObservationIgnored private let advertiser: any ServerAdvertising
    @ObservationIgnored private let configurationStore: ServerConfigurationStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let computerName: String
    @ObservationIgnored private let isPortTaken: @Sendable (UInt16) async -> Bool
    @ObservationIgnored private let freePort: @Sendable (UInt16) async -> UInt16?
    @ObservationIgnored private let localAddress: @Sendable () -> String?
    @ObservationIgnored private var power = PowerWatch.Reading()
    @ObservationIgnored private(set) var servingSince: Date?
    @ObservationIgnored private var observers: [Task<Void, Never>] = []
    @ObservationIgnored private var advertised: Advertisement?
    @ObservationIgnored private var hasMoved = false
    /// Told when the log or the state changes, for the parts of the app that follow them.
    @ObservationIgnored var onActivity: (() -> Void)?

    private struct Advertisement: Equatable {
        var port: UInt16
        var model: String?
        var requiresAuth: Bool
    }

    init(configuration: ServerConfiguration, configurationStore: ServerConfigurationStore, brains: BrainLibrary,
         usage: UsageData, dependencies: Dependencies) {
        self.configuration = configuration
        self.configurationStore = configurationStore
        self.brains = brains
        self.usage = usage
        advertiser = dependencies.advertiser
        defaults = dependencies.defaults
        computerName = dependencies.computerName
        isPortTaken = dependencies.isPortTaken
        freePort = dependencies.freePort
        localAddress = dependencies.localAddress
        isWanted = dependencies.defaults.bool(forKey: Keys.serverShouldRun)
        server = InferenceServer(
            configuration: configuration,
            engine: brains.engine,
            models: { [brains] in await brains.served() },
            puller: { [brains] record in brains.pull(record) },
            deviceBudget: brains.budget
        )
    }

    /// A Mac's first settings.
    ///
    /// The iPhone app's, except where the machine is different: answering this Mac alone until someone says otherwise,
    /// twice the context where there is memory for it, and carrying on through ordinary heat, which macOS manages itself.
    static func firstConfiguration(physicalMemoryBytes: Int64) -> ServerConfiguration {
        var configuration = ServerConfiguration(
            binding: .loopback,
            maxContextTokens: physicalMemoryBytes >= 16 * 1_073_741_824 ? 8192 : 4096
        )
        configuration.thermalTolerance = .pausesOnlyWhenCritical
        return configuration
    }

    func observe() {
        guard observers.isEmpty else { return }
        observers = [
            Task { [weak self, server] in
                for await delivery in await server.log.deliveryStream {
                    guard let self else { return }
                    traffic.sent(delivery)
                }
            },
            Task { [weak self, server] in
                for await state in await server.stateStream() {
                    self?.state = state
                    self?.onActivity?()
                }
            },
            Task { [weak self, server] in
                for await snapshot in await server.pairing.stream() { self?.pairing = snapshot }
            },
            Task { [weak self, server] in
                for await entries in await server.log.stream() { await self?.received(entries) }
            }
        ]
    }

    func endObservation() {
        for task in observers { task.cancel() }
        observers.removeAll()
        advertiser.stop()
        traffic.clear()
        forgetUndo()
    }

    private func received(_ entries: [RequestLogEntry]) async {
        traffic.observe(entries)
        // An Undo restores only the visible history. Never replay requests through
        // the server, the delivery clock or usage accounting.
        restored = Array(restored.prefix(max(0, RequestLog.defaultCapacity - entries.count)))
        requests = entries + restored
        if let selectedRequest, !requests.contains(where: { $0.id == selectedRequest }) { self.selectedRequest = nil }
        usage.observe(entries)
        await brains.syncResident()
        advertise()
        if hasMoved, !isAnswering { await moveToNewAddress() }
        onActivity?()
    }

    // MARK: On and off

    func start() async {
        want(true)
        problem = nil
        await brains.configure(configuration)
        let port = configuration.port
        if !(await server.liveState().isRunning), port != 0, await isPortTaken(port) {
            let free = await freePort(port)
            if isWanted { fail(.portTaken(port, free: free)) }
            return
        }
        // Switched off again while the port was being looked at.
        guard isWanted else { return }
        do {
            try await server.apply(configuration)
            try await server.start()
        } catch {
            // Never the error: its text is a socket library's.
            DiagnosticLog.record(.failure(area: .server, code: "start_failed"))
            fail(.couldNotStart(port))
            return
        }
        state = await server.liveState()
        guard isWanted else { return await halt() }
        servingSince = Date()
        usage.record(.serverStarted)
        // A code is worth showing until one has been used; after that there is a button for the next device.
        if configuration.requiresAuth, await !server.pairing.snapshot().hasPaired { await server.openPairing() }
        advertise()
        onActivity?()
    }

    func stop() async {
        want(false)
        problem = nil
        await halt()
        await server.closePairing()
    }

    private func halt() async {
        traffic.clear()
        if let since = servingSince {
            usage.record(.serverStopped(servedSeconds: Date().timeIntervalSince(since)))
            servingSince = nil
        }
        await server.stop()
        state = await server.liveState()
        advertiser.stop()
        advertised = nil
        onActivity?()
    }

    private func want(_ on: Bool) {
        isWanted = on
        defaults.set(on, forKey: Keys.serverShouldRun)
    }

    private func fail(_ new: Problem) {
        problem = new
        usage.record(.errorShown(area: .server, code: new.code))
        onActivity?()
    }

    // MARK: Settings

    func apply(_ new: ServerConfiguration) async {
        let old = configuration
        guard new != old else { return }
        configuration = new
        configurationStore.save(new)
        if old.requiresAuth != new.requiresAuth {
            usage.record(.settingChanged(setting: .authentication, enabled: new.requiresAuth))
            await server.closePairing()
        }
        if old.reasoningEnabled != new.reasoningEnabled { usage.record(.settingChanged(setting: .reasoning, enabled: new.reasoningEnabled)) }
        if old.keepAwakeWhileServing != new.keepAwakeWhileServing {
            usage.record(.settingChanged(setting: .keepAwake, enabled: new.keepAwakeWhileServing))
        }
        guard new == configuration else { return }
        await brains.configure(new)
        guard new == configuration else { return }
        if new.port != old.port || new.binding != old.binding, isWanted {
            // Through the front door, so that a port somebody else has is noticed.
            await halt()
            guard isWanted, configuration == new else { return }
            await start()
        } else {
            try? await server.apply(new)
            advertise()
        }
        evaluate()
        onActivity?()
    }

    func change(_ edit: (inout ServerConfiguration) -> Void) async {
        var new = configuration
        edit(&new)
        await apply(new)
    }

    /// Every device and app that has the old key stops working until it has this one.
    func replaceKey() async {
        await server.closePairing()
        await change { $0.apiKey = ServerConfiguration.generateAPIKey() }
    }

    func newPairingCode() async {
        guard isRunning, configuration.requiresAuth else { return }
        await server.openPairing()
        pairing = await server.pairing.snapshot()
    }

    func clearRequests(allowUndo: Bool = false) async {
        if allowUndo && isAnswering { return }
        forgetUndo()
        if allowUndo, !requests.isEmpty {
            cleared = requests
            canUndoClear = true
            forgetClear = Task { [weak self] in
                guard (try? await Task.sleep(for: .seconds(12))) != nil else { return }
                self?.forgetUndo()
            }
        }
        restored = []
        selectedRequest = nil
        traffic.clear()
        requests = []
        await server.log.clear()
    }

    func undoClear() {
        guard canUndoClear else { return }
        let ids = Set(requests.map(\.id))
        restored = Array(cleared.filter { !ids.contains($0.id) }.prefix(max(0, RequestLog.defaultCapacity - requests.count)))
        requests += restored
        forgetUndo()
    }

    private func forgetUndo() {
        forgetClear?.cancel()
        forgetClear = nil
        canUndoClear = false
        cleared.removeAll()
    }

    // MARK: Addresses

    var isRunning: Bool { state.isRunning }

    /// Whether other devices may reach it, whether or not it is on.
    var allowsOtherDevices: Bool { configuration.binding == .localNetwork }

    private var port: UInt16 {
        if case let .running(_, port) = state { return port }
        return configuration.port
    }

    /// For apps on this Mac. The number rather than "localhost", which some clients look for on IPv6 first.
    var localURL: URL { URL(string: "http://127.0.0.1:\(port)")! }

    /// For other devices, when they are allowed and this Mac has an address.
    var networkURL: URL? {
        guard allowsOtherDevices, let host = networkHost else { return nil }
        return URL(string: "http://\(host):\(port)")
    }

    private var networkHost: String? {
        if case let .running(host, _) = state { return host == "0.0.0.0" || host == "127.0.0.1" ? nil : host }
        return localAddress()
    }

    /// The one to show first and copy.
    var mainURL: URL { networkURL ?? localURL }

    /// Called when this Mac joins, leaves or changes network. The address in use was read when the server started, and
    /// pairing hands it out, so the server is started again once nobody is waiting for an answer.
    func networkChanged() async {
        guard state.isRunning, allowsOtherDevices, networkHost != localAddress() else { return }
        hasMoved = true
        if !isAnswering { await moveToNewAddress() }
    }

    private func moveToNewAddress() async {
        hasMoved = false
        guard state.isRunning else { return }
        await server.stop()
        advertiser.stop()
        advertised = nil
        guard isWanted else { return }
        do { try await server.start() } catch { fail(.couldNotStart(configuration.port)) }
        guard isWanted else { await halt(); return }
        state = await server.liveState()
        advertise()
    }

    /// Shows this Mac on the network once the listener is up, so nothing is ever pointed at a port nobody answers.
    private func advertise() {
        guard case let .running(_, port) = state, allowsOtherDevices else {
            if advertised != nil { advertiser.stop(); advertised = nil }
            return
        }
        let new = Advertisement(port: port, model: brains.residentID ?? brains.preferredDownload?.id, requiresAuth: configuration.requiresAuth)
        guard new != advertised else { return }
        advertised = new
        advertiser.start(port: port, name: computerName, model: new.model, requiresAuth: new.requiresAuth)
    }

    // MARK: Requests

    /// The log knows the model at completion. While an answer is being
    /// written, its first delivery supplies the model that actually served it.
    func modelID(for entry: RequestLogEntry) -> String? {
        if entry.statusCode == 0, entry.id == traffic.request { return traffic.model ?? entry.model }
        return entry.model
    }

    /// Whether an answer is on its way to someone.
    var isAnswering: Bool { requests.contains { $0.statusCode == 0 } }

    /// When the server last did something for someone.
    var lastUse: Date? {
        requests.map { $0.date.addingTimeInterval($0.duration ?? 0) }.max()
    }

    // MARK: Heat and battery

    func powerChanged(_ reading: PowerWatch.Reading) {
        power = reading
        isPluggedIn = reading.isPluggedIn
        evaluate()
        onActivity?()
    }

    private func evaluate() {
        let next = ServeCondition.evaluate(
            thermal: power.thermal,
            tolerance: configuration.thermalTolerance,
            batteryLevel: power.batteryLevel,
            charging: power.isPluggedIn,
            floor: configuration.pauseBelowBatteryLevel,
            current: condition
        )
        guard next != condition else { return }
        condition = next
        Task { [server] in await server.setCondition(next) }
    }
}

#if DEBUG
extension ServerModel {
    /// Puts a state on screen without opening a port, for the screenshots.
    func stage(state: InferenceServer.State = .stopped, wanted: Bool? = nil, problem: Problem? = nil, requests: [RequestLogEntry] = [],
               pairing: PairingSession.Snapshot = .init(), condition: ServeCondition = .ok, configuration: ServerConfiguration? = nil) {
        self.state = state
        isWanted = wanted ?? state.isRunning
        self.problem = problem
        self.requests = requests
        self.pairing = pairing
        self.condition = condition
        if let configuration { self.configuration = configuration }
    }
}
#endif
