import Foundation
import Observation
import PocketdKit

/// The app's state, and the place it is put together.
@MainActor
@Observable
final class AppState {
    /// What the main window shows.
    enum Place: Hashable {
        case server, brains, requests, chat, today, routines
    }

    /// Something that needs Pocketd Pro, waiting for the sheet.
    struct ProRequest: Identifiable {
        let id = UUID()
        /// Nil when Pro itself was asked for.
        var feature: ProFeature?
        fileprivate(set) var action: @MainActor () -> Void
    }

    let usage: UsageData
    let brains: BrainLibrary
    let server: ServerModel
    let chat: ChatModel
    let day: PersonalDay
    let routines: Routines

    private var currentPlace: Place = .server
    var place: Place {
        get { currentPlace }
        set {
            guard currentPlace != newValue else { return }
            if currentPlace == .chat, !chat.leave() { return }
            currentPlace = newValue
            recordPlace()
        }
    }
    private(set) var needsWelcome: Bool
    private(set) var replaying = false
    var showWelcome: Bool { needsWelcome || replaying }
    @ObservationIgnored var openMain: (() -> Void)?
    @ObservationIgnored var powerFeedback: ((Bool) -> Void)?
    var hasShortcut = false
    var settingsTab: SettingsPage?
    private(set) var erasing = false
    var proRequest: ProRequest?
    private(set) var checkingPro = false
    var desk = false
    /// Set by the app once the App Store has been asked. Off until then, and never on by default.
    var isPro = false
    var releaseAfter: ReleaseDelay {
        didSet {
            guard releaseAfter != oldValue else { return }
            defaults.set(releaseAfter.rawValue, forKey: Keys.releaseAfter)
        }
    }

    @ObservationIgnored let defaults: UserDefaults
    @ObservationIgnored let modelsDirectory: URL
    /// Waits for the App Store's first answer, so a click in the first moments after launch isn't offered what it already has.
    @ObservationIgnored var settlePro: () async -> Void = {}
    @ObservationIgnored private let power = PowerWatch()
    @ObservationIgnored private let network = NetworkWatch()
    @ObservationIgnored private let awake = StayAwake()
    @ObservationIgnored private var idle: Task<Void, Never>?
    @ObservationIgnored private var isWatching = false

    init(_ dependencies: Dependencies) {
        let defaults = dependencies.defaults
        self.defaults = defaults
        modelsDirectory = dependencies.modelsDirectory

        let configurationStore = ServerConfigurationStore(defaults: defaults)
        if defaults.data(forKey: "pocketd.configuration") == nil {
            configurationStore.save(ServerModel.firstConfiguration(physicalMemoryBytes: dependencies.physicalMemoryBytes))
        }
        let configuration = configurationStore.load()

        let usage = UsageData(sink: dependencies.analytics, defaults: defaults)
        let budget = BrainLibrary.budget(
            physicalMemoryBytes: dependencies.physicalMemoryBytes, contextTokens: configuration.maxContextTokens, defaults: defaults
        )
        let store = ModelStore(directory: dependencies.modelsDirectory, budget: budget)
        let brains = BrainLibrary(
            store: store, engine: dependencies.makeEngine(store), builtIn: dependencies.builtIn, budget: budget,
            defaults: defaults, usage: usage
        )
        self.usage = usage
        self.brains = brains
        brains.assistant = dependencies.assistant?(brains.engine)
        server = ServerModel(
            configuration: configuration, configurationStore: configurationStore, brains: brains, usage: usage, dependencies: dependencies
        )
        chat = ChatModel(
            store: TranscriptFiles(dependencies.conversationsDirectory), brains: brains, usage: usage, defaults: defaults
        )
        day = PersonalDay(dependencies.daySource, defaults: defaults, brains: brains, chat: chat, usage: usage)
        routines = Routines(directory: dependencies.conversationsDirectory.deletingLastPathComponent().appendingPathComponent("ScheduledTasks"),
                            day: day, brains: brains, chat: chat, usage: usage)
        needsWelcome = !defaults.bool(forKey: Keys.completedWelcome)
        releaseAfter = ReleaseDelay.stored(in: defaults)

        chat.maximumTokens = { [server] in server.configuration.maxContextTokens }
        brains.onReady = { [weak chat] in chat?.sendWaiting() }
        brains.onSwitch = { [weak chat, weak day, weak routines] in
            chat?.stop(.brainChanged); chat?.stopWaiting(); day?.invalidate(); routines?.interrupt()
        }
        chat.onSubmit = { [weak routines, weak day] in
            routines?.interrupt()
            if day?.isWriting == true { day?.invalidate() }
        }
        chat.onCards = { [weak day] in Task { await day?.refresh() } }
        day.onDisconnect = { [weak routines] in routines?.interrupt() }
        routines.busy = { [weak server, weak day] in server?.isAnswering == true || day?.isWriting == true }
        chat.onActivity = { [weak self] in self?.keepAwake() }
        server.onActivity = { [weak self] in self?.keepAwake() }
    }

    /// Reads what is on disk and puts back what was on. Safe to call once.
    func start(isFirstLaunch: Bool) async {
        guard !isWatching else { return }
        isWatching = true
        server.observe()
        power.onChange = { [weak self] in self?.server.powerChanged($0) }
        power.start()
        server.powerChanged(power.reading)
        network.onChange = { [server] in Task { await server.networkChanged() } }
        network.start()
        await brains.configure(server.configuration)
        // The conversations first: they are quick, and the brains' files take a moment each to check.
        await chat.load()
        usage.record(.appOpened(isFirstLaunch: isFirstLaunch))
        if needsWelcome { usage.record(.screenViewed(screen: .onboarding)) } else { recordPlace() }
        await brains.loadLibrary()
        await routines.load()
        await day.refresh()
        if server.isWanted {
            await settlePro()
            if isPro, server.isWanted { await server.start() }
            else if !isPro { await server.stop() }
        }
        watchForIdle()
        await routines.runDue()
    }

    /// Everything on disk and nothing half done, within a few seconds. A download that is paused here offers to resume.
    func finish() async {
        routines.interrupt()
        day.invalidate()
        await chat.saveNow()
        await brains.pauseAll()
    }

    func tearDown() {
        idle?.cancel()
        idle = nil
        power.stop()
        network.stop()
        awake.set(.off)
        server.endObservation()
    }

    /// Run after the quit decision. Leave the persisted server switch alone: the
    /// listener should resume at next launch. llama.cpp's Metal resources have to
    /// be released before static C++ destructors tear down the device.
    func shutdown() async {
        tearDown()
        day.invalidate()
        routines.interrupt()
        chat.stop(.interrupted)
        await server.server.stop()
        await brains.assistant?.unload()
        await brains.freeMemory()
    }

    func ask(_ question: OfferedQuestion? = nil, in entry: ConversationEntry = .main) {
        guard chat.enter(entry, question: question) else {
            if chat.isReplying { place = .chat }
            return
        }
        place = .chat
    }

    // MARK: Welcome

    func finishWelcome(startInChat: Bool = false) {
        if replaying { replaying = false; return }
        needsWelcome = false
        defaults.set(true, forKey: Keys.completedWelcome)
        let personal = !day.connected.isEmpty
        if !hasShortcut { place = startInChat ? .chat : personal ? .today : .server }
        usage.record(.onboardingCompleted(via: .finished, destination: place == .chat ? .chat : personal ? .today : .server))
    }

    func replay() {
        guard !needsWelcome, proRequest == nil else { return }
        replaying = true
    }

    func claimIntroOffer(checked: Bool, idle: Bool) -> Bool {
        guard !replaying, needsWelcome, !hasShortcut, !isPro, checked, idle,
              !defaults.bool(forKey: Keys.introOffer) else { return false }
        defaults.set(true, forKey: Keys.introOffer)
        usage.record(.offer(.requested, .onboarding))
        return true
    }

    // MARK: Pocketd Pro

    /// Runs a Pro feature, or offers Pro and runs it once Pro is on.
    func withPro(_ feature: ProFeature, _ action: @escaping @MainActor () -> Void) {
        guard !isPro else { return action() }
        guard !checkingPro, proRequest == nil else { return }
        checkingPro = true
        Task {
            await settlePro()
            checkingPro = false
            if isPro { action() } else if proRequest == nil {
                usage.record(.offer(.blocked, feature == .laptop ? .laptop : feature == .routines ? .routines : .brains))
                usage.record(.offer(.requested, feature == .laptop ? .laptop : feature == .routines ? .routines : .brains))
                proRequest = ProRequest(feature: feature, action: action)
            }
        }
    }

    func offerPro() {
        guard !isPro, proRequest == nil else { return }
        usage.record(.offer(.requested, .pro))
        proRequest = ProRequest(feature: nil, action: {})
    }

    /// The sheet has gone. Does what it was asked for, if Pro came on in it.
    func proSheetClosed(_ request: ProRequest) {
        if isPro { request.action() }
    }

    func setServer(_ on: Bool) {
        guard !erasing else { return }
        let change: @MainActor () -> Void = { [weak self] in
            Task { [weak self] in
                guard let self else { return }
                let before = self.server.isRunning
                if on { await self.server.start() } else { await self.server.stop() }
                if before != on && self.server.isRunning == on { self.powerFeedback?(on) }
            }
        }
        if on { withPro(.laptop, change) } else { change() }
    }

    func get(_ record: ModelRecord) {
        guard !erasing else { return }
        if brains.needsPro(record) {
            withPro(.brains) { [brains] in brains.download(record) }
        } else {
            brains.download(record)
        }
    }

    /// The App Store has answered. A server left on from before goes off if the answer is no, and stays off.
    func proChecked(isPro: Bool) {
        self.isPro = isPro
        if !isPro { desk = false }
        if !isPro, server.isWanted { Task { await server.stop() } }
    }

    /// The privacy screen removes app-owned files. Keep purchases, user settings,
    /// the API key and the actual events/reminders in the system stores intact.
    var canErase: Bool {
        !erasing && !server.isAnswering && !chat.isReplying && !routines.isRunning
            && !brains.hasActiveDownloads && !brains.transfers.values.contains { $0.state == .stopping }
    }

    func eraseFiles() async -> Bool {
        guard canErase else { return false }
        erasing = true
        defer { erasing = false }
        if server.isWanted || server.isRunning { await server.stop() }
        day.invalidate()
        await chat.deleteAll()
        await routines.deleteAll()
        await server.clearRequests()
        for id in Array(brains.transfers.keys) { await brains.discard(id) }
        for model in brains.onThisMac { guard await brains.delete(model.id) else { return false } }
        guard await brains.store.downloadsInFlight().isEmpty else { return false }
        for file in StoredFile.listing(of: modelsDirectory) {
            switch ModelFileRole.of(fileNamed: file.name) {
            case .weights, .projector, .resumeBlob:
                do { try FileManager.default.removeItem(at: modelsDirectory.appendingPathComponent(file.name)) }
                catch { return false }
            case .manifest, .unrecognised: continue
            }
        }
        if defaults === UserDefaults.standard {
            URLCache.shared.removeAllCachedResponses()
            for cookie in HTTPCookieStorage.shared.cookies ?? [] { HTTPCookieStorage.shared.deleteCookie(cookie) }
            DiagnosticLog.clear()
        }
        return !chat.saveFailed && chat.summaries.isEmpty && routines.items.isEmpty && brains.onThisMac.isEmpty
    }

    // MARK: Awake, and letting go

    private func keepAwake() {
        awake.set(StayAwake.mode(
            isServing: server.isRunning,
            isWriting: chat.isReplying,
            keepsAwake: server.configuration.keepAwakeWhileServing,
            isPluggedIn: server.isPluggedIn
        ))
    }

    private func watchForIdle() {
        idle = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                guard let self else { return }
                await routines.runDue()
                await releaseIfIdle(now: Date())
            }
        }
    }

    func releaseIfIdle(now: Date) async {
        guard brains.residentID != nil, !day.isWriting, !routines.isRunning else { return }
        let uses = [chat.lastUse, server.lastUse, brains.lastLoad].compactMap { $0 }
        guard releaseAfter.isDue(lastUse: uses.max() ?? now, now: now, isBusy: chat.isReplying || server.isAnswering || brains.loadingID != nil)
        else { return }
        await brains.freeMemory()
    }

    // MARK: What is counted

    private func recordPlace() {
        switch place {
        case .today: usage.record(.screenViewed(screen: .today))
        case .routines: usage.record(.screenViewed(screen: .routines))
        case .server: usage.record(.screenViewed(screen: .devices))
        case .brains: usage.record(.screenViewed(screen: .brain))
        case .chat: usage.record(.screenViewed(screen: needsWelcome ? .onboarding : .ask))
        // Part of the server on the iPhone, and not counted there.
        case .requests: break
        }
    }
}
