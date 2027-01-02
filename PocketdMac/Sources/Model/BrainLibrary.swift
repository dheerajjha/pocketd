import Foundation
import Observation
import PocketdKit

/// The brains: what is on this Mac, what is arriving, which one the chat uses, and what is in memory.
///
/// The iPhone app's rules, from PocketdKit: what fits, which one is recommended, what is free. A brain on disk counts as
/// ready here, because a Mac puts one in memory in a second or two when a question comes.
@MainActor
@Observable
final class BrainLibrary {
    struct LoadFailure: Equatable {
        var id: String
        var sentence: String
    }

    /// Whether the chat can answer, as every screen reads it.
    enum Readiness: Equatable {
        /// The files on disk are still being checked.
        case checking
        /// Nothing can answer and nothing is on its way.
        case none
        case arriving(name: String, fraction: Double?, secondsLeft: TimeInterval?)
        case loading(name: String)
        case ready(name: String)
        /// The brain chosen can't answer now, and why.
        case blocked(String)

        var canAnswer: Bool {
            switch self {
            case .loading, .ready: true
            case .checking, .none, .arriving, .blocked: false
            }
        }
    }

    // MARK: State

    private(set) var hasLoaded = false
    private(set) var installed: [ModelRecord] = []
    /// Saved, and their files don't match what was downloaded.
    private(set) var unavailable: [ModelRecord] = []
    private(set) var transfers: [String: ModelTransfer] = [:]
    /// The download in memory, whether for the chat or for another device.
    private(set) var residentID: String?
    private(set) var loadingID: String?
    private(set) var loadFailure: LoadFailure?
    private(set) var budget: DeviceBudget
    /// As it was chosen; nil until it has been. Read `effective` for the one that answers.
    private(set) var choice: BrainChoice?
    private(set) var builtInAvailability: BuiltInBrainAvailability
    private(set) var cloud: AppleCloudStatus = .unavailable
    private(set) var selection = UUID()
    private(set) var personalResident: String?
    private(set) var calendar = false
    private(set) var reminders = false
    private(set) var loadedGate: ToolGate.Decision?
    @ObservationIgnored var assistant: (any PersonalEngine)?

    @ObservationIgnored let store: ModelStore
    @ObservationIgnored let engine: any ServingEngine
    @ObservationIgnored private let builtIn: any BuiltInEngine
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let calibration: MemoryCalibration
    @ObservationIgnored private let usage: UsageData
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var revision = 0
    /// Devices that asked the server for a download, following one that is running.
    @ObservationIgnored private var followers: [String: [AsyncThrowingStream<DownloadProgress, any Error>.Continuation]] = [:]
    /// When a brain was last put in memory from here.
    @ObservationIgnored private(set) var lastLoad: Date?
    /// Told when a brain becomes able to answer, or a different one is chosen.
    @ObservationIgnored var onReady: (() -> Void)?
    @ObservationIgnored var onSwitch: (() -> Void)?

    init(store: ModelStore, engine: any ServingEngine, builtIn: any BuiltInEngine, budget: DeviceBudget,
         defaults: UserDefaults, usage: UsageData) {
        self.store = store
        self.engine = engine
        self.builtIn = builtIn
        self.budget = budget
        self.defaults = defaults
        self.calibration = MemoryCalibration(defaults: defaults)
        self.usage = usage
        choice = BrainChoice.load(from: defaults)
        // A previous launch cannot establish language, quota or availability for this launch.
        builtInAvailability = .notEligible
    }

    /// What Pocketd may hold on this Mac.
    ///
    /// The iPhone's arithmetic with the larger of its two shares, 58% of memory. macOS sets no such limit; the share is
    /// what leaves a Mac usable, and it stays under what Metal advises one process to hold.
    static func budget(physicalMemoryBytes: Int64, contextTokens: Int, defaults: UserDefaults) -> DeviceBudget {
        DeviceBudget(
            physicalMemoryBytes: physicalMemoryBytes,
            hasIncreasedMemoryLimit: true,
            servedContextTokens: contextTokens,
            environment: .device,
            provenLoadBytes: MemoryCalibration(defaults: defaults).largestSuccessfulLoadBytes
        )
    }

    /// Reads what is on disk. Every file is checked against its fingerprint, which takes a second or so per few gigabytes.
    func loadLibrary() async {
        await refreshBuiltIn()
        await store.load()
        await refreshLists()
        for record in await store.interruptedDownloads() where transfers[record.id] == nil {
            transfers[record.id] = ModelTransfer(record: record, state: .paused(String(localized: "An earlier download stopped. Resume tries to continue it.")))
        }
        hasLoaded = true
        if readiness.canAnswer { onReady?() }
    }

    func refreshBuiltIn() async {
        let before = effective
        let now = await builtIn.availability()
        let checked = await assistant?.checkCloud() ?? .unavailable
        guard now != builtInAvailability || checked != cloud else { return }
        builtInAvailability = now
        cloud = checked
        if before != effective || !readiness.canAnswer {
            selection = UUID()
            personalResident = nil
            onSwitch?()
        }
        if readiness.canAnswer { onReady?() }
    }

    func connect(calendar: Bool, reminders: Bool) async {
        guard self.calendar != calendar || self.reminders != reminders else { return }
        self.calendar = calendar
        self.reminders = reminders
        await assistant?.connect(calendar: calendar, reminders: reminders)
    }

    var readsDay: Bool {
        guard let effective else { return false }
        if effective.isAppleManaged { return true }
        return record(effective.modelID)?.dayAccess(resident: residentID == effective.modelID ? loadedGate : nil).readsYourDay == true
    }

    var dictationTarget: DictationHandoff.Destination {
        .resolve(chosen: choice, effective: effective, residentID: effective?.isAppleManaged == true ? personalResident : residentID,
                 canAnswer: readiness.canAnswer, cloud: cloud, selection: selection)
    }

    private func refreshLists() async {
        revision += 1
        let pass = revision
        let resident = await engine.loadedModel()?.id
        let missing = await store.unavailable()
        let here = await store.installed()
        guard pass == revision else { return }
        residentID = resident
        unavailable = missing
        installed = here
    }

    /// Looks again at files that had gone missing, on a disk that is back or a folder that was restored.
    func checkFiles() async {
        await store.load()
        await refreshLists()
    }

    // MARK: Lists

    var recommended: ModelRecord? { BrainRecommendation.recommended(for: budget) }

    func isInstalled(_ id: String) -> Bool { installed.contains { $0.id == id } }

    func record(_ id: String) -> ModelRecord? {
        (installed + unavailable).first { $0.id == id } ?? transfers[id]?.record ?? ModelCatalog.model(withID: id)
    }

    /// A brain's name for a screen: never its id unless nothing better is known.
    func name(of id: String) -> String {
        if id == ModelRecord.builtInID { return BuiltInWords.title }
        if id == ModelRecord.privateCloudComputeID { return AppleCloudStatus.title }
        return record(id)?.displayName ?? id
    }

    /// Everything here, the one in use first.
    var onThisMac: [ModelRecord] {
        let used = preferredDownload?.id
        let all = installed + unavailable
        return all.filter { $0.id == used } + all.filter { $0.id != used }
    }

    /// Everything else worth listing: arriving first, then the recommendation, then smallest first.
    var toDownload: [ModelRecord] {
        let here = Set(onThisMac.map(\.id))
        let pick = recommended?.id
        return ModelCatalog.listing(installed: [], transferring: transfers.values.map(\.record).sorted { $0.displayName < $1.displayName })
            .filter { !here.contains($0.id) }
            .sorted { a, b in
                let (first, second) = (rank(a, pick), rank(b, pick))
                return first == second ? a.totalDownloadBytes < b.totalDownloadBytes : first < second
            }
    }

    private func rank(_ record: ModelRecord, _ pick: String?) -> Int {
        if let transfer = transfers[record.id] { return transfer.isActive ? 0 : 1 }
        return record.id == pick ? 2 : 3
    }

    func fit(_ record: ModelRecord) -> DeviceBudget.Fit { budget.fit(for: record) }

    func memoryNeeded(_ record: ModelRecord) -> Int64 {
        record.memoryEstimate(atContext: min(record.contextLength, budget.servedContextTokens)).totalBytes
    }

    /// Whether getting it is part of Pocketd Pro: anything but the recommendation and what is already here, wholly or in part.
    func needsPro(_ record: ModelRecord) -> Bool {
        ProAccess.brainNeedsPro(
            id: record.id, recommendedID: recommended?.id,
            onPhone: Set((installed + unavailable).map(\.id)).union(transfers.keys)
        )
    }

    // MARK: Which one answers

    /// The downloaded brain to use where one is needed: the one last chosen, else the recommendation, else any.
    var preferredDownload: ModelRecord? {
        if case let .downloaded(id)? = choice, let record = installed.first(where: { $0.id == id }) { return record }
        let remembered = defaults.string(forKey: Keys.preferredDownload)
        return installed.first { $0.id == remembered }
            ?? installed.first { $0.id == recommended?.id }
            ?? installed.first
    }

    /// The brain that answers the chat.
    var effective: BrainChoice? {
        var order = installed.map(\.id)
        if let first = preferredDownload?.id { order.removeAll { $0 == first }; order.insert(first, at: 0) }
        return BrainChoice.effective(chosen: choice, builtIn: builtInAvailability, installed: order, cloud: cloud)
    }

    var seesPictures: Bool {
        guard case let .downloaded(id)? = effective else { return false }
        return record(id)?.declaredCapabilities.vision.isYes ?? false
    }

    var readiness: Readiness {
        if effective == .privateCloudCompute {
            return cloud.canChoose ? .ready(name: AppleCloudStatus.title) : .blocked(cloud.statusLine)
        }
        // Apple's model needs nothing from the disk, so it doesn't wait for the check.
        if effective == .builtIn {
            switch builtInAvailability {
            case .available: return .ready(name: BuiltInWords.title)
            case .gettingReady, .turnedOff, .unsupportedLanguage, .notEligible:
                return .blocked(BuiltInWords.detail(for: builtInAvailability))
            }
        }
        guard hasLoaded else { return .checking }
        if case let .downloaded(id)? = effective {
            let name = name(of: id)
            if loadingID == id { return .loading(name: name) }
            if let failure = loadFailure, failure.id == id { return .blocked(mac("\(name) didn't start. \(failure.sentence)")) }
            return .ready(name: name)
        }
        if let transfer = transfers.values.filter(\.isActive).min(by: { $0.record.displayName < $1.record.displayName }) {
            return .arriving(name: transfer.record.displayName, fraction: transfer.progress?.fraction,
                             secondsLeft: transfer.progress?.secondsRemaining)
        }
        return .none
    }

    /// What the server offers other apps. The first is what a request that names no brain gets.
    func served() -> [ModelRecord] {
        let first = preferredDownload?.id
        return installed.filter { $0.id == first } + installed.filter { $0.id != first }
    }

    func use(_ new: BrainChoice) {
        guard new != .privateCloudCompute || (cloud.canChoose && assistant != nil) else { return }
        let before = effective
        if case let .downloaded(id) = new { defaults.set(id, forKey: Keys.preferredDownload) }
        loadFailure = nil
        guard new != choice else { return }
        selection = UUID()
        personalResident = nil
        choice = new
        new.save(to: defaults)
        if effective != before { onSwitch?() }
        if readiness.canAnswer { onReady?() }
    }

    // MARK: Memory

    /// The engine for a choice, with its brain in memory.
    func prepare(_ choice: BrainChoice) async throws -> any InferenceEngine {
        let expected = selection
        guard effective == choice else { throw InferenceError.noModelLoaded }
        if let assistant { await assistant.use(choice) }
        try Task.checkCancellation()
        guard expected == selection, effective == choice else { throw InferenceError.cancelled }
        switch choice {
        case .builtIn:
            guard await builtIn.availability() == .available else { throw SystemModelFailure.unavailable(await builtIn.availability()) }
            try await builtIn.load(model: .builtIn)
        case let .downloaded(id):
            if await engine.loadedModel()?.id != id {
                guard let record = installed.first(where: { $0.id == id }) else { throw InferenceError.modelNotFound(id) }
                try await load(record)
            }
        case .privateCloudCompute:
            guard self.choice == choice, let assistant else { throw InferenceError.noModelLoaded }
            cloud = await assistant.checkCloud()
            guard expected == selection, cloud.canChoose else { throw InferenceError.noModelLoaded }
            try await assistant.load(model: .privateCloudCompute)
        }
        guard expected == selection, effective == choice, !Task.isCancelled else { throw InferenceError.cancelled }
        if choice.isAppleManaged { personalResident = choice.modelID }
        if let assistant {
            if !choice.isAppleManaged { loadedGate = await assistant.toolGate }
            return assistant
        }
        if choice == .builtIn { return builtIn }
        return engine
    }

    private func load(_ record: ModelRecord) async throws {
        loadingID = record.id
        loadFailure = nil
        let memory = AnalyticsMapping.ramClass(bytes: budget.physicalMemoryBytes)
        let started = ContinuousClock.now
        do {
            try await engine.load(model: record)
            usage.record(.modelLoadSucceeded(
                modelID: record.id, ramClass: memory, loadMilliseconds: Int(started.duration(to: .now) / .milliseconds(1))
            ))
            budget.recordSuccessfulLoad(of: record, calibration: calibration)
            await store.updateBudget(budget)
        } catch {
            let reason = AnalyticsMapping.loadReason(for: error)
            usage.record(.modelLoadFailed(modelID: record.id, ramClass: memory, reason: reason))
            loadFailure = LoadFailure(id: record.id, sentence: reason.sentence)
            loadingID = nil
            residentID = await engine.loadedModel()?.id
            throw error
        }
        loadingID = nil
        lastLoad = Date()
        residentID = await engine.loadedModel()?.id
    }

    /// Lets go of the brain in memory. Its file stays, and the next question loads it again.
    func freeMemory() async {
        await engine.unload()
        loadedGate = nil
        residentID = nil
    }

    /// The server puts brains in memory by itself when another device names one.
    func syncResident() async {
        let id = await engine.loadedModel()?.id
        if id != residentID { loadedGate = nil; residentID = id }
    }

    var residentBytes: Int64? {
        residentID.flatMap(record).map(memoryNeeded)
    }

    func configure(_ configuration: ServerConfiguration) async {
        await engine.updateDefaultSampling(configuration.sampling)
        await engine.updateContextTokens(configuration.maxContextTokens)
        await engine.updateThinking(networkAllowed: configuration.reasoningEnabled)
        guard budget.servedContextTokens != configuration.maxContextTokens else { return }
        // A longer context is a bigger cache, so what fits is worked out again.
        budget.servedContextTokens = configuration.maxContextTokens
        await store.updateBudget(budget)
    }

    // MARK: Downloads

    func download(_ record: ModelRecord) {
        begin(record, restarting: false, follower: nil)
    }

    /// Fetches a brain whose files went bad again, from where it first came.
    func downloadAgain(_ record: ModelRecord) {
        begin(record, restarting: true, follower: nil)
    }

    /// A download another device asked the server for. It is this Mac's download from then on: it shows up here, and the
    /// device hanging up doesn't stop it.
    nonisolated func pull(_ record: ModelRecord) -> AsyncThrowingStream<DownloadProgress, any Error> {
        let (stream, continuation) = AsyncThrowingStream<DownloadProgress, any Error>.makeStream()
        Task { @MainActor in self.begin(record, restarting: false, follower: continuation) }
        return stream
    }

    private func begin(_ record: ModelRecord, restarting: Bool,
                       follower: AsyncThrowingStream<DownloadProgress, any Error>.Continuation?) {
        let id = record.id
        if let follower { followers[id, default: []].append(follower) }
        guard tasks[id] == nil, transfers[id]?.state != .stopping else { return }
        usage.record(.modelDownloadStarted(modelID: id, sizeBytes: record.totalDownloadBytes))
        // A resume starts from the bytes already here, so the bar does too.
        transfers[id] = ModelTransfer(record: record, state: .waiting, lastProgress: restarting ? nil : transfers[id]?.lastProgress)
        if loadFailure?.id == id { loadFailure = nil }
        let started = ContinuousClock.now
        tasks[id] = Task { [store] in
            do {
                for try await progress in await store.download(record, restarting: restarting) {
                    transfers[id]?.advance(to: .running(progress))
                    followers[id]?.forEach { $0.yield(progress) }
                }
                // A cancelled download ends like a finished one. The store's own list is the only proof of an arrival.
                // Publish the verified installation and retire the transfer in
                // one main-actor turn. A waiter can observe any suspension.
                let here = await store.installed()
                if let ready = here.first(where: { $0.id == id }) {
                    revision += 1
                    unavailable.removeAll { $0.id == id }
                    installed = (installed.filter { $0.id != id } + [ready]).sorted { $0.displayName < $1.displayName }
                    arrived(id, seconds: started.duration(to: .now) / .seconds(1))
                } else {
                    ended(id, with: CancellationError())
                }
            } catch {
                ended(id, with: error)
            }
        }
    }

    private func arrived(_ id: String, seconds: Double) {
        tasks[id] = nil
        transfers[id] = nil
        usage.record(.modelDownloadCompleted(modelID: id, durationSeconds: seconds))
        followers.removeValue(forKey: id)?.forEach { $0.finish() }
        if readiness.canAnswer { onReady?() }
    }

    private func ended(_ id: String, with error: any Error) {
        tasks[id] = nil
        followers.removeValue(forKey: id)?.forEach { $0.finish(throwing: error) }
        // Pausing has already said so, and is waiting to hear whether the bytes were kept.
        guard transfers[id]?.isActive == true else { return }
        usage.record(.modelDownloadFailed(modelID: id, reason: AnalyticsMapping.downloadReason(for: error)))
        if let interruption = DownloadInterruption.from(error) {
            transfers[id]?.advance(to: .paused(interruption.sentence))
        } else {
            // Only sentences written for a person. A URL error's own description carries the signed address.
            transfers[id]?.advance(to: .failed((error as? ModelStoreError)?.errorDescription ?? String(localized: "The download failed.")))
        }
    }

    func pause(_ id: String) async {
        guard let transfer = transfers[id], transfer.isActive else { return }
        let kept = transfer.bytesSoFar?.receivedBytes ?? 0
        usage.record(.modelDownloadCancelled(modelID: id, percentComplete: Int(transfer.fraction * 100)))
        transfers[id]?.advance(to: .stopping)
        tasks[id]?.cancel()
        guard kept > 0 else {
            transfers[id] = nil
            return
        }
        // Whether the bytes can be used again is known seconds after the cancel, and nothing says when.
        let resumable = await store.awaitResumeData(for: transfer.record)
        guard transfers[id]?.state == .stopping else { return }
        transfers[id]?.advance(to: .paused(
            resumable ? mac("Paused. \(byteText(kept)) kept.") : String(localized: "Stopped. This one cannot be continued, so Resume starts it again.")
        ))
    }

    /// Before quitting: a download left to the system would finish with nobody here to file it.
    func pauseAll() async {
        let active = transfers.values.filter(\.isActive).map(\.id)
        await withTaskGroup(of: Void.self) { group in
            for id in active { group.addTask { await self.pause(id) } }
        }
    }

    var hasActiveDownloads: Bool { transfers.values.contains(where: \.isActive) }

    /// Throws away a download that stopped, and what it had fetched.
    func discard(_ id: String) async {
        guard let transfer = transfers[id], !transfer.isActive, transfer.state != .stopping else { return }
        await store.discardPartial(transfer.record)
        transfers[id] = nil
    }

    /// Removes a brain from this Mac. Returns false when it couldn't be, which leaves it listed.
    @discardableResult
    func delete(_ id: String) async -> Bool {
        guard let record = (installed + unavailable).first(where: { $0.id == id }) else { return false }
        if await engine.loadedModel()?.id == id { await freeMemory() }
        let before = effective
        do { try await store.delete(record) } catch { return false }
        revision += 1
        installed.removeAll { $0.id == id }
        unavailable.removeAll { $0.id == id }
        if effective != before { onSwitch?() }
        if loadFailure?.id == id { loadFailure = nil }
        return !(installed + unavailable).contains { $0.id == id }
    }
}

#if DEBUG
extension BrainLibrary {
    /// Puts a state on screen without a disk, a network or an engine, for the screenshots.
    func stage(installed: [ModelRecord] = [], transfers: [ModelTransfer] = [], resident: String? = nil, choice: BrainChoice? = nil,
               builtIn: BuiltInBrainAvailability = .notEligible, failure: LoadFailure? = nil) {
        self.installed = installed
        self.transfers = Dictionary(uniqueKeysWithValues: transfers.map { ($0.id, $0) })
        residentID = resident
        self.choice = choice
        builtInAvailability = builtIn
        loadFailure = failure
        hasLoaded = true
    }
}
#endif
