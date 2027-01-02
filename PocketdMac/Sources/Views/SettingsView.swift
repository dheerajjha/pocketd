import PocketdKit
import ServiceManagement
import SwiftUI

private extension SettingsPage {
    var label: String {
        switch self {
        case .general: mac("General")
        case .server: mac("Server")
        case .chat: mac("Chat")
        case .privacy: String(localized: "Privacy")
        case .pro: ProCopy.name
        }
    }
    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .server: "antenna.radiowaves.left.and.right"
        case .chat: "bubble.left.and.bubble.right"
        case .privacy: "lock"
        case .pro: ProCopy.symbolName
        }
    }
}

/// The Settings window. Everything takes effect as it is changed.
struct SettingsView: View {
    typealias Tab = SettingsPage
    @Environment(AppState.self) private var app
    @State private var tab: Tab

    init(tab: Tab = .general) { _tab = State(initialValue: tab) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 3) {
                ForEach(Tab.allCases, id: \.self) { item in
                    Button { tab = item } label: {
                        VStack(spacing: 5) {
                            Image(systemName: item.symbol).font(.system(size: 17, weight: .medium))
                            Text(item.label).font(.callout).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.86)
                        }
                        .frame(maxWidth: .infinity, minHeight: 58).padding(.vertical, 2)
                        .foregroundStyle(tab == item ? Color.pd.accent : .pd.inkSecondary)
                        .background(tab == item ? Color.pd.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                    }.buttonStyle(PressStyle()).accessibilityAddTraits(tab == item ? .isSelected : [])
                }
            }.padding(9).background(Color.pd.card)
            Hairline()
            switch tab {
            case .general: GeneralSettings()
            case .server: ServerSettings()
            case .chat: ChatSettings()
            case .privacy: PrivacySettings()
            case .pro: ProSettings()
            }
        }
        .frame(width: 578)
        .tint(Color.pd.accent)
        .navigationTitle(tab.label)
        .onAppear { if let requested = app.settingsTab { tab = requested; app.settingsTab = nil } }
        .onChange(of: app.settingsTab) { _, requested in if let requested { tab = requested; app.settingsTab = nil } }
        .onChange(of: tab, initial: true) { _, tab in
            app.usage.record(.screenViewed(screen: tab == .privacy ? .privacy : .settings))
        }
    }
}

// MARK: - General

private struct GeneralSettings: View {
    @Environment(AppState.self) private var app
    @AppStorage(Keys.showsMenuBarItem) private var showsMenuBarItem = true
    @AppStorage(Keys.switchSound) private var switchSound = true
    @State private var opensAtLogin = false
    @State private var needsApproval = false
    @State private var loginFailed = false

    var body: some View {
        @Bindable var app = app
        @Bindable var day = app.day
        Form {
            Section { TextField(String(localized: "Your name"), text: $day.name) }
            Section {
                Toggle(mac("Open Pocketd when you log in"), isOn: Binding(get: { opensAtLogin }, set: openAtLogin))
                if needsApproval {
                    LabeledContent(mac("macOS is waiting for you to turn this on.")) {
                        Button(mac("Open Login Items")) { SystemSettings.open(.loginItems) }
                    }
                }
                Toggle(mac("Show Pocketd in the menu bar"), isOn: $showsMenuBarItem)
                Toggle(mac("Server switch sound"), isOn: $switchSound)
                ReplayButton()
            } footer: {
                footer(mac("If the server was on when Pocketd closed, it comes back on by itself."))
            }
            Section {
                Picker(mac("Free a brain's memory after"), selection: $app.releaseAfter) {
                    ForEach(ReleaseDelay.allCases) { Text($0.title).tag($0) }
                }
            } footer: {
                footer(mac("After the last request. The next question loads the model again."))
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear(perform: readLogin)
        .alert(String(localized: "That didn't work."), isPresented: $loginFailed) {
            Button(mac("Open Login Items")) { SystemSettings.open(.loginItems) }
            Button(String(localized: "Cancel"), role: .cancel) {}
        }
    }

    private func readLogin() {
        opensAtLogin = SMAppService.mainApp.status == .enabled
        needsApproval = SMAppService.mainApp.status == .requiresApproval
    }

    private func openAtLogin(_ on: Bool) {
        do { try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
        catch { loginFailed = true }
        readLogin()
    }
}

// MARK: - Server

private struct ServerSettings: View {
    @Environment(AppState.self) private var app
    @State private var port = ""
    @State private var previousSampling: SamplingParameters?
    @State private var networkPrimer = false
    @FocusState private var isEditingPort: Bool
    private var server: ServerModel { app.server }
    private var settings: ServerConfiguration { server.configuration }

    /// What ships, which isn't llama.cpp's own set: small brains repeat themselves without the 1.1 penalty.
    private static let standardSampling = ServerConfiguration().sampling
    private static let contexts = [2048, 4096, 8192, 16_384, 32_768, 65_536, 131_072]

    var body: some View {
        Form {
            Section {
                TextField(String(localized: "Port"), text: $port, prompt: Text("11434"))
                    .monospacedDigit()
                    .focused($isEditingPort)
                    .onSubmit(applyPort)
                    .onChange(of: isEditingPort) { _, editing in if !editing { applyPort() } }
                if let problem = portProblem {
                    Text(problem).font(.callout).foregroundStyle(Color.pd.caution)
                }
                Picker(mac("Who can connect"), selection: Binding(get: { settings.binding }, set: { target in
                    if target == .localNetwork { networkPrimer = true } else { change { $0.binding = target } }
                })) {
                    Text(mac("Only this Mac")).tag(ServerConfiguration.Binding.loopback)
                    Text(mac("This Mac and local network")).tag(ServerConfiguration.Binding.localNetwork)
                }
                RequireKey()
                Toggle(String(localized: "Allow browser requests (CORS)"), isOn: binding(\.allowCORS))
            } header: { Text(String(localized: "Network")) } footer: {
                footer(mac("Most apps expect port 11434. Changing it disconnects the ones using it now."))
            }

            Section {
                Picker(String(localized: "Context limit"), selection: binding(\.maxContextTokens)) {
                    ForEach(contexts, id: \.self) { Text(String(localized: "\(Format.count($0)) tokens")).tag($0) }
                }
                Picker(String(localized: "Requests at once"), selection: binding(\.maxConcurrentRequests)) {
                    ForEach(1...4, id: \.self) { Text("\($0)").tag($0) }
                }
                Toggle(String(localized: "Think before answering"), isOn: binding(\.reasoningEnabled))
            } header: { Text(String(localized: "Answers")) } footer: {
                footer(mac("A longer context uses more memory. Thinking applies only to server requests."))
            }

            Section {
                Toggle(mac("Keep this Mac awake while the server is on"), isOn: binding(\.keepAwakeWhileServing))
                Picker(String(localized: "Pause when hot"), selection: binding(\.thermalTolerance)) {
                    ForEach(ThermalTolerance.allCases) { Text($0.macTitle).tag($0) }
                }
                Picker(String(localized: "Pause below battery"), selection: binding(\.pauseBelowBatteryLevel)) {
                    ForEach(floors, id: \.self) { Text($0 <= 0 ? String(localized: "Never") : $0.formatted(.percent.precision(.fractionLength(0)))).tag($0) }
                }
            } header: { Text(mac("This Mac")) } footer: {
                footer(mac("On battery power, the Mac can sleep as usual."))
            }

            Section {
                amount(String(localized: "Temperature"), \.sampling.temperature, 0...2, 0.05)
                amount(String(localized: "Top-p"), \.sampling.topP, 0...1, 0.01)
                LabeledContent(String(localized: "Top-k")) {
                    HStack(spacing: PDSpacing.xs) {
                        Text("\(settings.sampling.topK)").monospacedDigit()
                        Stepper(String(localized: "Top-k"), value: binding(\.sampling.topK), in: 0...200).labelsHidden()
                    }
                }
                amount(String(localized: "Repeat penalty"), \.sampling.repeatPenalty, 1...2, 0.01)
                Toggle(String(localized: "Fixed seed"), isOn: Binding(
                    get: { settings.sampling.seed != nil },
                    set: { on in change { $0.sampling.seed = on ? 0 : nil } }
                ))
                if let seed = settings.sampling.seed {
                    TextField(String(localized: "Seed"), value: Binding(get: { seed }, set: { new in change { $0.sampling.seed = new } }), format: .number.grouping(.never))
                        .monospacedDigit()
                }
                HStack {
                    Button(String(localized: "Put the defaults back")) {
                        previousSampling = settings.sampling
                        change { $0.sampling = Self.standardSampling }
                    }.disabled(settings.sampling == Self.standardSampling)
                    if let previousSampling, settings.sampling == Self.standardSampling {
                        Button(String(localized: "Undo")) {
                            change { $0.sampling = previousSampling }
                            self.previousSampling = nil
                        }.buttonStyle(.borderless)
                    }
                }
            } header: { Text(String(localized: "Sampling")) } footer: {
                footer(mac("Clients can override these defaults."))
            }
        }
        .formStyle(.grouped)
        .frame(height: 474)
        .confirmationDialog(String(localized: "Local network"), isPresented: $networkPrimer, titleVisibility: .visible) {
            Button(String(localized: "Continue")) { change { $0.binding = .localNetwork } }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(NetworkWarning.message(requiresAuth: settings.requiresAuth))
        }
        .onAppear { port = String(settings.port) }
        .onChange(of: settings.port) { _, new in port = String(new) }
    }

    /// The tiers, and whatever is set if it isn't one of them.
    private var contexts: [Int] { Array(Set(Self.contexts + [settings.maxContextTokens])).sorted() }
    private var floors: [Double] { Array(Set([0, 0.1, 0.15, 0.2, 0.3, 0.5, settings.pauseBelowBatteryLevel])).sorted() }

    private var portProblem: String? {
        guard !port.isEmpty else { return String(localized: "Enter a port.") }
        guard let number = Int(port), (1...65_535).contains(number) else { return String(localized: "Port must be between 1 and 65535.") }
        if case let .portTaken(taken, _)? = server.problem, Int(taken) == number { return mac("Another app is using this port.") }
        return nil
    }

    private func applyPort() {
        guard let number = UInt16(port), number > 0 else {
            if !isEditingPort { port = String(settings.port) }
            return
        }
        change { $0.port = number }
    }

    private func change(_ edit: @escaping @MainActor (inout ServerConfiguration) -> Void) {
        Task { await server.change(edit) }
    }

    private func binding<Value: Sendable>(_ path: WritableKeyPath<ServerConfiguration, Value> & Sendable) -> Binding<Value> {
        Binding(get: { settings[keyPath: path] }, set: { new in change { $0[keyPath: path] = new } })
    }

    private func amount(_ title: String, _ path: WritableKeyPath<ServerConfiguration, Double> & Sendable,
                        _ range: ClosedRange<Double>, _ step: Double) -> some View {
        // Rounded here rather than by the slider, which draws a mark for every step and there are up to two hundred.
        let rounded = Binding<Double>(
            get: { settings[keyPath: path] },
            set: { new in change { $0[keyPath: path] = ((new / step).rounded() * step * 100).rounded() / 100 } }
        )
        return LabeledContent(title) {
            HStack(spacing: PDSpacing.s) {
                Slider(value: rounded, in: range) { Text(title) }
                    .labelsHidden()
                    .frame(width: 200)
                Text(settings[keyPath: path], format: .number.precision(.fractionLength(2)))
                    .monospacedDigit()
                    .frame(width: 38, alignment: .trailing)
            }
        }
    }
}

// MARK: - Chat

private struct ChatSettings: View {
    @Environment(AppState.self) private var app
    @State private var custom: String?

    var body: some View {
        @Bindable var chat = app.chat
        Form {
            Section {
                HStack(spacing: 12) {
                    Text(mac("Chat")).font(.system(size: CGFloat(chat.textSize), weight: .medium))
                    Spacer()
                    Button(mac("Smaller Text"), systemImage: "textformat.size.smaller") { chat.setTextSize(chat.textSize - 1) }
                        .labelStyle(.iconOnly).help(mac("Smaller Text") + "  ⌘−").disabled(chat.textSize == ChatModel.sizes.lowerBound)
                    Button { chat.setTextSize(ChatModel.usualSize) } label: {
                        Text(Format.count(chat.textSize)).monospacedDigit().frame(minWidth: 26)
                    }.help(mac("Default Text Size") + "  ⌘0")
                    Button(mac("Larger Text"), systemImage: "textformat.size.larger") { chat.setTextSize(chat.textSize + 1) }
                        .labelStyle(.iconOnly).help(mac("Larger Text") + "  ⌘+").disabled(chat.textSize == ChatModel.sizes.upperBound)
                }
            }
            Section {
                TextEditor(text: $chat.instructions)
                    .font(.system(size: CGFloat(chat.textSize)))
                    .scrollContentBackground(.hidden)
                    .frame(height: 130)
                    .accessibilityLabel(String(localized: "Assistant instructions"))
                HStack {
                    Button(String(localized: "Use the standard one")) {
                        custom = chat.instructions
                        chat.instructions = ChatModel.standardInstructions
                    }.disabled(chat.instructions == ChatModel.standardInstructions)
                    if let custom, chat.instructions == ChatModel.standardInstructions {
                        Button(String(localized: "Undo")) { chat.instructions = custom; self.custom = nil }.buttonStyle(.borderless)
                    }
                }
            } header: { Text(String(localized: "Assistant instructions")) } footer: {
                footer(mac("Used in every conversation. Other apps send their own instructions."))
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Privacy

private struct PrivacySettings: View {
    @Environment(AppState.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var isDeleting = false
    @State private var eraseAll = false
    @State private var outcome: String?

    var body: some View {
        Form {
            Section {
                Toggle(String(localized: "Share Usage Data"), isOn: Binding(get: { app.usage.consent.permitsSending }, set: { app.usage.share($0) }))
            } footer: {
                footer(mac("Includes an installation ID, features used and reply outcomes. Questions and answers are excluded."))
            }
            Section(mac("On this Mac")) {
                LabeledContent(String(localized: "Conversations"), value: app.chat.summaries.isEmpty ? String(localized: "None yet") : Format.count(app.chat.summaries.count))
                LabeledContent(mac("Brains"), value: app.brains.installed.isEmpty
                               ? String(localized: "None yet") : "\(app.brains.installed.count), \(byteText(app.brains.installed.reduce(0) { $0 + $1.totalDownloadBytes }))")
                LabeledContent(String(localized: "Routines"), value: Format.count(app.routines.items.count))
                HStack {
                    Button(String(localized: "Delete conversations"), role: .destructive) { isDeleting = true }
                        .disabled(app.chat.summaries.isEmpty)
                    Spacer()
                    Button(mac("Show Files in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([app.modelsDirectory]) }
                }
                Button(String(localized: "Delete everything Pocketd stores"), role: .destructive) { eraseAll = true }
                    .disabled(!app.canErase)
                if let outcome { Text(outcome).font(.callout) }
            }
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    fact("huggingface.co", mac("when you search for a brain or download one"))
                    fact("api.mixpanel.com", mac("for usage data, while it's shared"))
                    fact("Apple", mac("for Pocketd Pro, bought or restored"))
                }
                Button(String(localized: "Privacy policy")) { openURL(Links.privacy) }
            } header: { Text(mac("What this app connects to")) } footer: {
                footer(app.brains.effective == .privateCloudCompute ? AppleCloudStatus.detail : mac("Local answers stay on this Mac."))
            }
        }
        .formStyle(.grouped)
        .frame(height: 495)
        .confirmationDialog(String(localized: "Delete everything Pocketd stores?"), isPresented: $eraseAll, titleVisibility: .visible) {
            Button(String(localized: "Delete everything"), role: .destructive) {
                Task {
                    outcome = await app.eraseFiles() ? String(localized: "Cleared") : String(localized: "That didn't work.")
                }
            }
        } message: {
            Text(Format.list([DeletionPlan.EntryName.models, DeletionPlan.EntryName.conversations, DeletionPlan.EntryName.scheduledTasks,
                              DeletionPlan.EntryName.partialDownloads, DeletionPlan.EntryName.networkCache]) + " · " + mac("This can't be undone."))
        }
        .confirmationDialog(String(localized: "Delete every conversation?"), isPresented: $isDeleting) {
            Button(mac("Delete All"), role: .destructive) { Task { await app.chat.deleteAll() } }
        } message: {
            Text(mac("\(Format.counted(app.chat.summaries.count, "conversation")) will be removed from this Mac. This can't be undone."))
        }
    }

    private func fact(_ name: String, _ why: String) -> some View {
        Text("\(Text(name).fontWeight(.medium)) \(Text(why).foregroundStyle(.secondary))")
    }
}

// MARK: - Pocketd Pro

private struct ProSettings: View {
    @Environment(AppState.self) private var app
    @Environment(ProStore.self) private var pro: ProStore?
    @Environment(\.openWindow) private var openWindow
    @State private var note: String?

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    if app.isPro { Tag(String(localized: "On"), .good, symbol: "checkmark") } else {
                        Button(ProCopy.rowState(.locked)) {
                            openWindow(id: "main")
                            app.offerPro()
                        }
                    }
                } label: {
                    HStack(spacing: 14) {
                        ArcLight(level: 1).frame(width: 104, height: 56).background { NightSurface() }
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(ProCopy.name).font(.headline)
                            Text(status).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if !app.isPro, let pro {
                    LabeledContent(mac("Bought it before?")) {
                        Button(pro.isRestoring ? ProCopy.restoring : ProCopy.restore) { restore(pro) }.disabled(pro.isRestoring)
                    }
                }
                if let note { Text(note).font(.callout).foregroundStyle(.secondary) }
            } footer: {
                footer(mac("One purchase covers Pocketd on your Mac and your iPhone."))
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var status: String {
        guard app.isPro else { return ProCopy.tagline }
        return pro?.entitlement == .earlySupporter ? mac("Thanks for being early.") : ProCopy.tagline
    }

    private func restore(_ pro: ProStore) {
        note = nil
        Task {
            switch await pro.restore() {
            case .restored: note = ProCopy.unlocked
            case .nothingToRestore: note = ProCopy.nothingToRestore
            case let .failed(failure): note = failure.macSentence
            case .cancelled: break
            }
        }
    }
}

private struct ReplayButton: View {
    @Environment(AppState.self) private var app
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button(String(localized: "Replay intro")) { openWindow(id: "main"); app.replay() }
            .disabled(app.showWelcome)
    }
}

/// The grey sentence under a group of settings.
private func footer(_ text: String) -> some View {
    Text(text)
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
}
