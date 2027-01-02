import PocketdKit
import SwiftUI

/// Whether the server is on, where it answers, and everything another app or device needs to use it.
struct ServerView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var server: ServerModel { app.server }

    var body: some View {
        Group {
            if app.desk { desk } else { dashboard }
        }
        .background(Color.pd.canvas)
        .navigationTitle("Pocketd")
        .toolbar { ServerToolbar() }
    }

    private var desk: some View {
        GeometryReader { box in
            ScrollView {
                VStack(spacing: 14) {
                    let showCode = server.isRunning && server.configuration.requiresAuth
                    ServerLamp(height: max(212, box.size.height - (showCode ? 366 : 213)), width: box.size.width - 44)
                    notices
                    if showCode {
                        PairingCard().frame(maxWidth: 610)
                    }
                }
                .padding(22).frame(minHeight: box.size.height)
            }
        }
        .onExitCommand { app.desk = false }
    }

    private var dashboard: some View {
        GeometryReader { viewport in
            let inset = min(36, max(16, viewport.size.width * 0.027))
            let width = max(1, viewport.size.width - 2 * inset)
            let height = max(203, min(width * (width > 1000 ? 0.29 : 0.27), viewport.size.height * 0.38))
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ServerLamp(height: height, width: width)
                    notices
                    if !server.isRunning, server.problem == nil { openAsk }
                    if width >= 1030 {
                        HStack(alignment: .top, spacing: 16) {
                            PairingCard()
                            KeyCard()
                            AddressesCard()
                        }.fixedSize(horizontal: false, vertical: true)
                    } else if width >= 620 {
                        HStack(alignment: .top, spacing: 16) { PairingCard(); KeyCard() }
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        PairingCard()
                        KeyCard()
                    }
                    if !server.requests.isEmpty {
                        RecentRequests(limit: viewport.size.height > 860 ? 5 : 3, width: width)
                    }
                }
                .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.1), value: server.isRunning)
                .padding(.horizontal, inset).padding(.vertical, 17)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var openAsk: some View {
        Button { app.ask() } label: {
            HStack(spacing: 12) {
                Image(systemName: "bubble.left.and.text.bubble.right").font(.title2)
                Text(mac("You can chat here even when the server is off."))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Text("⌘4").font(.callout.monospacedDigit())
                Image(systemName: "arrow.forward")
            }
            .foregroundStyle(Color.pd.accent).padding(16)
            .background(Color.pd.accentSoft, in: RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(PressStyle()).accessibilityIdentifier("server.openAsk")
    }

    @ViewBuilder
    private var notices: some View {
        if let problem = server.problem {
            Notice(kind: .caution, symbol: "exclamationmark.triangle", text: problem.sentence) { ProblemActions(problem: problem) }
        } else if server.isRunning, let sentence = server.condition.macSentence {
            Notice(kind: .caution, symbol: server.condition == .thermal ? "thermometer.high" : "battery.25percent", text: sentence)
        }
        if app.brains.hasLoaded, app.brains.installed.isEmpty { NoBrainNotice() }
    }
}

/// What to do about a server that couldn't start.
struct ProblemActions: View {
    @Environment(AppState.self) private var app
    let problem: ServerModel.Problem

    var body: some View {
        if case let .portTaken(_, free?) = problem {
            Button(String(localized: "Use \(String(free))")) { Task { await app.server.change { $0.port = free } } }
        }
        Button(String(localized: "Try again")) { app.setServer(true) }
    }
}

/// The server answers with a downloaded brain, never Apple's, so a Mac without one has nothing to serve.
private struct NoBrainNotice: View {
    @Environment(AppState.self) private var app

    var body: some View {
        if let transfer = app.brains.transfers.values.first(where: \.isActive) {
            Notice(kind: .info, symbol: "arrow.down.circle",
                   text: mac("\(transfer.record.displayName) is downloading. The server can answer once it's here.")) {
                Button(String(localized: "Show")) { app.place = .brains }
            }
        } else if let transfer = app.brains.toDownload.compactMap({ app.brains.transfers[$0.id] }).first {
            switch transfer.state {
            case let .paused(reason), let .failed(reason):
                Notice(kind: .info, symbol: "pause.circle", text: transfer.record.displayName + " · " + reason) {
                    Button(String(localized: "Resume")) { app.get(transfer.record) }
                }
            case .stopping:
                Notice(kind: .info, symbol: "pause.circle", text: mac("Pausing…"))
            default: EmptyView()
            }
        } else if let record = app.brains.recommended {
            Notice(kind: .info, symbol: "brain",
                   text: mac("Only downloaded models can answer other devices.")) {
                Button(mac("Get \(record.displayName)")) { app.get(record) }
                    .help(mac("Downloads \(byteText(record.totalDownloadBytes))"))
            }
        }
    }
}

// MARK: - Address

private struct ServerLamp: View {
    @Environment(AppState.self) private var app
    @Environment(\.openURL) private var openURL
    @Environment(\.openSettings) private var openSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var hovering = false
    @State private var networkPrimer = false
    let height: CGFloat
    let width: CGFloat
    private var server: ServerModel { app.server }
    private var lit: Bool { server.isRunning && server.condition == .ok }
    private var large: Bool { width >= 1020 || app.desk }
    private var willStart: Bool { !server.isWanted || server.problem != nil }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 9) {
                        Circle().fill(lit ? Color.current : .white.opacity(0.46)).frame(width: 9, height: 9)
                            .shadow(color: lit ? .current : .clear, radius: 6)
                        Text(heading).font(.system(size: large ? 31 : 25, weight: .semibold)).accessibilityAddTraits(.isHeader)
                            .contentTransition(.identity)
                        if !app.isPro { ProTag() }
                    }
                    scope
                }
                Spacer(minLength: 8)
                power
            }
            .padding(.horizontal, large ? 32 : 24).padding(.top, large ? 23 : 18)
            TimelineView(.periodic(from: .now, by: 30)) { tick in
                let clients = RecentClients(lit ? server.requests : [], since: server.servingSince, now: tick.date, sending: server.traffic.request)
                diagram(clients)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { address; Spacer(minLength: 4); buttons }
                HStack(spacing: 10) { address; Spacer(minLength: 0); buttons.labelStyle(.iconOnly) }
                VStack(alignment: .leading, spacing: 12) { address; buttons.labelStyle(.iconOnly) }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, large ? 32 : 22).padding(.vertical, large ? 22 : 15)
            .background(.white.opacity(0.057))
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.13)).frame(height: 1) }
        }
        .foregroundStyle(.white)
        .background { NightSurface(lit: lit) }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.13)))
        .shadow(color: .black.opacity(0.13), radius: 12, y: 5)
        .animation(reduceMotion ? nil : .spring(duration: 0.66, bounce: 0.16), value: lit)
        .confirmationDialog(String(localized: "Local network"), isPresented: $networkPrimer, titleVisibility: .visible) {
            Button(String(localized: "Continue")) { Task { await server.change { $0.binding = .localNetwork } } }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(NetworkWarning.message(requiresAuth: server.configuration.requiresAuth))
        }
    }

    private var heading: String {
        if server.problem != nil { return String(localized: "Couldn't start") }
        if server.state == .starting { return String(localized: "Starting…") }
        if server.isRunning && !lit { return mac("Server paused") }
        return lit ? mac("Server on") : mac("Server off")
    }

    private var scope: some View {
        Menu {
            Picker(mac("Who can connect"), selection: Binding(get: { server.configuration.binding }, set: { binding in
                if binding == .localNetwork { networkPrimer = true }
                else { Task { await server.change { $0.binding = .loopback } } }
            })) {
                Text(mac("Only this Mac")).tag(ServerConfiguration.Binding.loopback)
                Text(mac("This Mac and local network")).tag(ServerConfiguration.Binding.localNetwork)
            }.pickerStyle(.inline)
        } label: {
            HStack(spacing: 5) {
                Text(server.allowsOtherDevices ? mac("This Mac and local network") : mac("Only this Mac"))
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(.white.opacity(0.74)).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize(horizontal: false, vertical: true)
        .font(.system(size: large ? 15 : 13))
        .help(mac("Who can connect"))
    }

    private var power: some View {
        Button { app.setServer(willStart) } label: {
            ZStack {
                if app.checkingPro || server.state == .starting { ProgressView().controlSize(.small).environment(\.colorScheme, .dark) }
                else { Image(systemName: "power").font(.system(size: large ? 29 : 23, weight: .semibold)) }
            }
                .foregroundStyle(lit ? Color.obsidian : .current)
                .frame(width: large ? 64 : 50, height: large ? 64 : 50)
                .background(lit ? Color.current : Color.current.opacity(0.12), in: Circle())
                .overlay(Circle().strokeBorder(Color.current.opacity(0.64)))
                .background(Circle().fill(Color.current.opacity(lit ? 0.19 : 0.05)).padding(hovering ? -9 : -5))
                .shadow(color: .current.opacity(lit ? 0.52 : hovering ? 0.36 : 0), radius: 16)
        }.buttonStyle(PressStyle()).onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .spring(duration: 0.25), value: hovering)
            .accessibilityLabel(willStart ? mac("Turn Server On") : mac("Turn Server Off"))
            .help((willStart ? mac("Turn Server On") : mac("Turn Server Off")) + "  ⌥⌘S")
            .accessibilityIdentifier("server.power")
    }

    private func diagram(_ clients: RecentClients) -> some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height - (large ? 47 : 39)
            let client = clients.primary
            let extras = clients.entries.dropFirst().prefix(width >= 1160 ? 3 : width >= 860 ? 2 : width >= 640 ? 1 : 0)
            let reach = Span.reach(width: width, neighbours: extras.count)
            let terminalWidth = (0.5 - reach) * width * 2
            let base = height * 0.825
            let local = client?.isLocal ?? (server.networkURL == nil)
            let modelID = (client?.statusCode == 0 && client?.id == server.traffic.request ? server.traffic.model : nil)
                ?? (client?.statusCode == 0 ? client?.model : nil) ?? app.brains.preferredDownload?.id
            let model = modelID.map(app.brains.name)
            ArcLight(level: lit ? 1 : 0, flight: server.traffic.flight, endpoints: false, reach: reach, neighbours: extras.count)
                .frame(width: width, height: height)
                .scaleEffect(x: layoutDirection == .rightToLeft ? -1 : 1)
            HStack(alignment: .top, spacing: 0) {
                terminal("desktopcomputer", model ?? String(localized: "No model"), width: terminalWidth, at: 0) { app.place = .brains }
                Spacer(minLength: 0)
                terminal(local ? "macwindow.on.rectangle" : "network",
                         client?.source ?? (local ? mac("Local apps") : String(localized: "Local network")),
                         width: terminalWidth, at: 1) { open(client) }
            }
            .offset(y: base - (large ? 29 : 23))
            ForEach(Array(extras.enumerated()), id: \.element.id) { i, entry in
                Button { open(entry) } label: {
                    Image(systemName: entry.isLocal ? "macwindow.on.rectangle" : "network")
                        .font(.system(size: large ? 16 : 13)).foregroundStyle(Color.current.opacity(0.84))
                        .frame(width: large ? 36 : 29, height: large ? 36 : 29)
                        .background(Color.obsidian, in: Circle()).overlay(Circle().strokeBorder(Color.current.opacity(0.44)))
                }.buttonStyle(PressStyle()).help(entry.source + " · " + entry.wire).accessibilityLabel(entry.source)
                    .position(x: width - terminalWidth / 2 - Span.gap(width: width, index: i + 1), y: base)
                    .transition(reduceMotion ? .identity : .scale.combined(with: .opacity))
            }
            readout(client, model: model).frame(width: width * 0.39, height: large ? 100 : 72)
                .transaction { $0.animation = nil }
                .position(x: width / 2, y: height * 0.76)
        }
        .frame(height: height)
        .padding(.top, -14)
        .animation(reduceMotion ? nil : .spring(duration: 0.53, bounce: 0.12), value: clients.entries.count)
    }

    private func open(_ entry: RequestLogEntry?) {
        server.selectedRequest = entry?.id
        app.place = .requests
    }

    private func terminal(_ symbol: String, _ name: String, width: CGFloat, at end: Double, action: @escaping () -> Void) -> some View {
        let energy = lit && !reduceMotion ? server.traffic.flight.energy(at: end) : 0
        let size: CGFloat = large ? 58 : 46
        return Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: large ? 26 : 21, weight: .medium))
                    .frame(width: size, height: size)
                    .background(Color.obsidian, in: Circle())
                    .background(Circle().fill(Color.current.opacity(lit ? 0.4 + energy * 0.44 : 0)).padding(-6 * energy).blur(radius: 17))
                    .background(Circle().stroke(Color.current.opacity(energy * 0.45)).padding(-6 - 5 * energy))
                    .overlay(Circle().strokeBorder(lit ? Color.current.opacity(0.82) : .white.opacity(0.35)))
                Text(name).lineLimit(1).truncationMode(.middle).monospacedDigit().font(.system(size: large ? 16 : 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9)).padding(.horizontal, 8)
                    .contentTransition(.identity)
            }
            .frame(width: width).contentShape(Rectangle())
        }.buttonStyle(PressStyle()).help(name)
    }

    private func readout(_ client: RequestLogEntry?, model: String?) -> some View {
        VStack(spacing: 3) {
            if lit, let active = client, active.statusCode == 0 {
                if server.traffic.count > 0 && (server.traffic.request == nil || server.traffic.request == active.id) {
                    Text(Format.count(server.traffic.count)).font(.system(size: large ? 54 : 36, weight: .medium, design: .rounded))
                        .monospacedDigit().contentTransition(.identity)
                    Text(active.wire + " · " + mac("chunks sent")).font(large ? .title3 : .callout).foregroundStyle(Color.current)
                } else {
                    Text(String(localized: "Answering…")).font(.headline)
                    Text(active.wire).foregroundStyle(Color.current)
                }
            } else if lit, model != nil, let client, let rate = client.speedText {
                Text(String(localized: "\(rate) tokens/s")).font(.system(size: large ? 33 : 22, weight: .medium, design: .rounded)).monospacedDigit()
                Text(mac("Last reply") + " · " + client.wire).font(large ? .title3 : .callout).foregroundStyle(Color.current)
            } else if server.state == .starting || app.checkingPro {
                ProgressView().controlSize(.small).environment(\.colorScheme, .dark)
            } else if server.problem != nil {
                Button(String(localized: "Server settings")) { app.settingsTab = .server; openSettings() }.buttonStyle(LampButtonStyle())
                Button(String(localized: "Cancel")) { app.setServer(false) }.buttonStyle(.plain).foregroundStyle(Color.current)
            } else if lit, model == nil {
                Button(mac("Choose a brain")) { app.place = .brains }.buttonStyle(LampButtonStyle())
            } else if !lit, server.problem == nil, !server.isRunning {
                Button { app.setServer(true) } label: {
                    Label(mac("Turn Server On"), systemImage: "power")
                }.buttonStyle(LampButtonStyle())
                Text(verbatim: "Ollama  ·  OpenAI").font(.callout).foregroundStyle(.white.opacity(0.7))
            } else {
                Text(lit ? Intro.Copy.ready : heading)
                    .font(.system(size: 18, weight: .medium))
                Text(verbatim: "Ollama  ·  OpenAI").font(.callout).foregroundStyle(.white.opacity(0.7))
            }
        }.multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
    }

    private var address: some View {
        Text(server.mainURL.absoluteString)
            .contentTransition(.identity)
            .font(.system(size: max(20, min(app.desk ? 55 : 42, width * (app.desk ? 0.045 : 0.033))), weight: .medium, design: .rounded))
            .monospacedDigit().tracking(-0.4)
            .foregroundStyle(.white.opacity(server.isRunning ? 1 : 0.69))
            .environment(\.layoutDirection, .leftToRight)
            .textSelection(.enabled).lineLimit(1).fixedSize()
            .accessibilityLabel(String(localized: "Address, \(server.mainURL.absoluteString)"))
            .contextMenu { EndpointMenu() }
    }

    private var buttons: some View {
        HStack(spacing: PDSpacing.xs) {
            CopyButton(title: String(localized: "Copy"), help: mac("Copy Address") + "  ⌥⌘C") {
                server.mainURL.absoluteString
            } copied: {
                app.usage.record(.shareUsed(kind: .address))
            }
            .contextMenu { EndpointMenu() }
            Button { openURL(server.localURL.appendingPathComponent("chat")) } label: {
                Label(mac("Web chat"), systemImage: "safari").frame(height: MacMetric.buttonLabel)
            }
            .help(String(localized: "Private chat in your browser"))
            .disabled(!server.isRunning)
            if !app.desk { ExamplesButton() }
        }
        .buttonStyle(LampButtonStyle(large: large)).fixedSize()
    }
}

struct LampButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var large = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: large ? 14 : 12, weight: .medium)).foregroundStyle(.white)
            .padding(.horizontal, large ? 16 : 12).padding(.vertical, large ? 11 : 8)
            .background(.white.opacity(configuration.isPressed ? 0.26 : 0.115), in: Capsule())
            .opacity(enabled ? 1 : 0.52)
    }
}

struct RecentRequests: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var hover: UUID?
    let limit: Int
    let width: CGFloat

    var body: some View {
        VStack(spacing: 8) {
            Button { app.server.selectedRequest = nil; app.place = .requests } label: {
                HStack(spacing: 8) {
                    Label(String(localized: "Recent requests"), systemImage: "waveform.path.ecg").font(.headline)
                    Spacer()
                    Text(Format.count(app.server.requests.count)).monospacedDigit()
                    Image(systemName: "chevron.forward").font(.caption.bold())
                }.foregroundStyle(Color.pd.accent).contentShape(Rectangle()).padding(.horizontal, 5)
            }.buttonStyle(.plain)
            VStack(spacing: 0) {
                ForEach(app.server.requests.prefix(limit)) { entry in
                    request(entry)
                        .transition(reduced ? .identity : .move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(reduced ? nil : .spring(duration: 0.34, bounce: 0.08), value: app.server.requests.first?.id)
            .background(Color.pd.card).clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.pd.cardStroke))
        }
    }

    private func request(_ entry: RequestLogEntry) -> some View {
        let active = entry.statusCode == 0
        return Button {
            app.server.selectedRequest = entry.id
            app.place = .requests
        } label: {
            HStack(spacing: 12) {
                Image(systemName: active ? "waveform" : entry.outcomeIsTrouble ? "exclamationmark.circle" : "checkmark.circle")
                    .foregroundStyle(entry.outcomeIsTrouble ? Color.pd.caution : .pd.accent).frame(width: 22)
                Text(entry.source).fontWeight(.medium).monospacedDigit().lineLimit(1).truncationMode(.middle)
                    .frame(width: min(185, width * 0.21), alignment: .leading)
                Text(entry.requestLabel).foregroundStyle(Color.pd.inkSecondary).lineLimit(1)
                    .frame(width: min(150, width * 0.17), alignment: .leading)
                if width > 710, let model = app.server.modelID(for: entry) {
                    BrainPortrait(id: model, size: 21)
                    Text(app.brains.name(of: model)).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 0)
                if let rate = entry.speedText { Text(String(localized: "\(rate) tokens/s")).monospacedDigit() }
                else { Text(entry.outcomeText).foregroundStyle(entry.outcomeIsTrouble ? Color.pd.caution : .pd.accent) }
                Text(entry.date, format: .dateTime.hour().minute().second()).foregroundStyle(Color.pd.inkSecondary)
                    .monospacedDigit().frame(minWidth: 86, alignment: .trailing)
            }
            .font(.system(size: width > 1050 ? 14 : 13)).padding(.horizontal, 16).frame(minHeight: 41)
            .contentShape(Rectangle()).background(Color.pd.accentSoft.opacity(hover == entry.id ? 0.9 : active ? 0.52 : 0))
        }
        .buttonStyle(.plain).onHover { hover = $0 ? entry.id : nil }
        .accessibilityIdentifier("request." + entry.id.uuidString)
        .help(entry.source + " · " + entry.path)
    }
}

// MARK: - Pairing

private struct PairingCard: View {
    @Environment(AppState.self) private var app
    private var server: ServerModel { app.server }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: PDSpacing.s) {
                Label(String(localized: "Pairing code"), systemImage: "link").font(.headline)
                TimelineView(.periodic(from: .now, by: 1)) { tick in PairingCode(now: tick.date) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

/// The six digits that a browser trades for the key, or why there are none, and the button for the next.
struct PairingCode: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduced
    let now: Date
    private var server: ServerModel { app.server }

    var body: some View {
        let pairing = server.pairing
        let live = server.isRunning && server.configuration.requiresAuth && pairing.isLive(at: now)
        VStack(alignment: .leading, spacing: PDSpacing.xs) {
            HStack(alignment: .center, spacing: PDSpacing.s) {
                if live, let code = pairing.code {
                    Text(verbatim: "\(code.prefix(3)) \(code.suffix(3))")
                        .font(.system(size: app.desk ? 40 : 28, weight: .semibold, design: .rounded).monospacedDigit())
                        .tracking(app.desk ? 3 : 1.1)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(Color.pd.ink)
                        .environment(\.layoutDirection, .leftToRight)
                        .textSelection(.enabled)
                        .accessibilityLabel(String(localized: "Pairing code, \(code.map(String.init).joined(separator: " "))"))
                } else {
                    Text(absence(pairing))
                        .font(Font.pd.body)
                        .foregroundStyle(pairing.ending == .tooManyTries ? Color.pd.caution : Color.pd.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button(String(localized: "New code")) { Task { await server.newPairingCode() } }
                    .accessibilityIdentifier("server.code")
                    .disabled(!server.isRunning || !server.configuration.requiresAuth)
            }.animation(reduced ? nil : .spring(duration: 0.3), value: pairing.code)
            if live, let expires = pairing.expires {
                HStack(spacing: 8) {
                    Text(mac("Enter this code in your browser."))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Label { Text(timerInterval: now...max(now, expires), countsDown: true).monospacedDigit().frame(width: 44) }
                    icon: { Image(systemName: "timer") }
                    .foregroundStyle(Color.pd.accent)
                }.font(Font.pd.secondary).foregroundStyle(Color.pd.inkSecondary)
            }
        }
    }

    private func absence(_ pairing: PairingSession.Snapshot) -> String {
        guard server.isRunning else {
            return server.isWanted ? mac("There's a code here once the server is running.") : mac("Turn the server on to get a code.")
        }
        guard server.configuration.requiresAuth else { return mac("No key is needed, so nothing has to pair.") }
        if pairing.isOpen { return String(localized: "That code ran out of time.") }
        switch pairing.ending {
        case .paired: return mac("Paired. Another browser needs a new code.")
        case .tooManyTries: return String(localized: "Too many wrong tries, so that code stopped working.")
        case .expired: return String(localized: "That code ran out of time.")
        case nil: return pairing.hasPaired ? mac("Paired browsers reconnect by themselves.") : mac("Get a code to pair a browser.")
        }
    }
}

// MARK: - Key

enum NetworkWarning {
    static let openAccess = mac("Anything on your network can use this Mac's brains. Only do this on a network you trust.")
    static func message(requiresAuth: Bool) -> String {
        let primer = mac("Only share on a trusted network. HTTP is unencrypted. macOS may ask about your local network; any answer is fine.")
        return requiresAuth ? primer : openAccess + "\n\n" + primer
    }
}

/// Require a second, deliberate action before opening an already shared
/// listener to everyone on the network. Restoring authentication is immediate.
struct RequireKey: View {
    @Environment(AppState.self) private var app
    @State private var confirming = false
    var short = false

    var body: some View {
        let server = app.server
        Toggle(short ? mac("Required") : String(localized: "Require a key"), isOn: Binding(
            get: { server.configuration.requiresAuth },
            set: { on in
                if !on && server.allowsOtherDevices { confirming = true }
                else { Task { await server.change { $0.requiresAuth = on } } }
            }
        ))
        .confirmationDialog(mac("Who can connect"), isPresented: $confirming, titleVisibility: .visible) {
            Button(String(localized: "Continue"), role: .destructive) { Task { await server.change { $0.requiresAuth = false } } }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: { Text(NetworkWarning.openAccess) }
    }
}

private struct KeyCard: View {
    @Environment(AppState.self) private var app
    @State private var shows = false
    @State private var isReplacing = false
    private var server: ServerModel { app.server }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: PDSpacing.s) {
                HStack {
                    Label(mac("API key"), systemImage: "key.horizontal").font(.headline)
                    Spacer(minLength: 0)
                    RequireKey(short: true)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(Font.pd.secondary)
                    .foregroundStyle(Color.pd.inkSecondary)
                }
                if server.configuration.requiresAuth {
                    HStack(spacing: PDSpacing.xs) {
                        Text(shows ? server.configuration.apiKey : Self.masked(server.configuration.apiKey))
                            .environment(\.layoutDirection, .leftToRight)
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(Color.pd.ink)
                            .textSelection(.enabled)
                            .lineLimit(shows ? nil : 1)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel(shows ? mac("API key, \(server.configuration.apiKey)") : mac("API key, hidden"))
                        Spacer(minLength: 0)
                        Button(shows ? String(localized: "Hide") : String(localized: "Show"), systemImage: shows ? "eye.slash" : "eye") { shows.toggle() }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .foregroundStyle(Color.pd.inkSecondary)
                            .help(shows ? mac("Hide the key") : mac("Show the key"))
                        CopyButton(help: String(localized: "Copy the key")) { server.configuration.apiKey }
                            .buttonStyle(.borderless)
                    }
                    .frame(minHeight: 22)
                    HStack(alignment: .firstTextBaseline) {
                        Text(verbatim: "Authorization: Bearer")
                            .font(Font.pd.secondary)
                            .foregroundStyle(Color.pd.inkSecondary)
                        Spacer(minLength: PDSpacing.xs)
                        Button(mac("New Key…")) { isReplacing = true }
                    }
                } else {
                    Text(server.allowsOtherDevices
                         ? NetworkWarning.openAccess
                         : mac("Any app on this Mac can use it."))
                        .font(Font.pd.body)
                        .foregroundStyle(server.allowsOtherDevices ? Color.pd.caution : Color.pd.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .onChange(of: server.configuration.apiKey) { _, _ in shows = false }
        .onChange(of: server.configuration.requiresAuth) { _, _ in shows = false }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in shows = false }
        .confirmationDialog(String(localized: "Make a new key?"), isPresented: $isReplacing) {
            Button(String(localized: "Make a new key"), role: .destructive) { Task { await server.replaceKey() } }
        } message: {
            Text(mac("Every app and browser that has the old one stops working until it has the new one."))
        }
    }

    /// Enough of it to tell one key from another, and no more: this page is often open on a shared screen.
    static func masked(_ key: String) -> String {
        guard key.count > 10 else { return String(repeating: "•", count: 12) }
        return "\(key.prefix(3))••••••••••••\(key.suffix(4))"
    }
}

// MARK: - Using it

private struct EndpointMenu: View {
    @Environment(AppState.self) private var app

    var body: some View {
        ForEach(["Ollama", "OpenAI"], id: \.self) { dialect in
            let base = app.server.mainURL.absoluteString + (dialect == "OpenAI" ? "/v1" : "")
            Button(String(localized: "Copy") + " · " + dialect + "   " + base) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(base, forType: .string)
                app.usage.record(.shareUsed(kind: .address))
            }
        }
    }
}

private struct AddressesCard: View {
    @Environment(AppState.self) private var app

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Label(mac("Connect an app"), systemImage: "macwindow.on.rectangle").font(.headline)
                ForEach(["Ollama", "OpenAI"], id: \.self) { dialect in
                    let base = app.server.mainURL.absoluteString + (dialect == "OpenAI" ? "/v1" : "")
                    HStack(spacing: 7) {
                        Text(verbatim: dialect).font(.callout.weight(.medium)).frame(minWidth: 50, alignment: .leading)
                        Text(verbatim: base).monospacedDigit().font(.callout).foregroundStyle(Color.pd.inkSecondary)
                            .lineLimit(1).minimumScaleFactor(0.81).environment(\.layoutDirection, .leftToRight)
                        Spacer(minLength: 0)
                        CopyButton(help: mac("Copy Address") + " · " + dialect) { base } copied: {
                            app.usage.record(.shareUsed(kind: .address))
                        }.buttonStyle(.borderless)
                    }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

struct ExamplesButton: View {
    @State private var showing = false

    var body: some View {
        Button { showing.toggle() } label: {
            Label(mac("Connect an app"), systemImage: "square.on.square").frame(height: MacMetric.buttonLabel)
        }
        .help(mac("Connect an app"))
        .popover(isPresented: $showing) {
            ConnectCard().frame(width: 510).padding(8).background(Color.pd.canvas)
                .labelStyle(.automatic).buttonStyle(.automatic)
        }
    }
}

private struct ConnectCard: View {
    @Environment(AppState.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var chosen = "curl"
    private var server: ServerModel { app.server }

    private var snippets: [ClientSnippet] {
        ClientSnippets.all(
            baseURL: server.mainURL,
            apiKey: server.configuration.requiresAuth ? server.configuration.apiKey : nil,
            model: app.brains.preferredDownload?.id ?? app.brains.recommended?.id ?? "your-model"
        )
    }

    private var snippet: ClientSnippet? { snippets.first { $0.id == chosen } }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: PDSpacing.s) {
                HStack(spacing: PDSpacing.s) {
                    Text(mac("Connect an app")).font(.headline)
                    Spacer(minLength: 0)
                    Picker(mac("Example"), selection: $chosen) {
                        ForEach(snippets) { Text($0.title).tag($0.id) }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                }
                if let snippet {
                    // The key is in the text that is copied and never in the text on screen.
                    CodeBlock(text: server.configuration.requiresAuth
                              ? snippet.body.replacingOccurrences(of: server.configuration.apiKey, with: KeyCard.masked(server.configuration.apiKey))
                               : snippet.body)
                        .environment(\.layoutDirection, .leftToRight)
                        .overlay(alignment: .topTrailing) {
                            CopyButton(help: mac("Copy, with your key in it")) { snippet.body }
                                .buttonStyle(.borderless)
                                .padding(PDSpacing.xs)
                                .background(Color.pd.chip, in: RoundedRectangle(cornerRadius: 6))
                                .padding(3)
                        }
                }
                HStack(alignment: .firstTextBaseline, spacing: PDSpacing.m) {
                    Text(snippet?.note ?? "OpenAI: \(server.mainURL.absoluteString)/v1\nOllama: \(server.mainURL.absoluteString)")
                        .font(Font.pd.secondary)
                        .foregroundStyle(Color.pd.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button(mac("More apps")) { openURL(Links.clients) }
                        .buttonStyle(.borderless)
                        .foregroundStyle(Color.pd.accent)
                        .help(mac("Set up Continue, opencode and Aider"))
                }
            }
        }
    }
}

private struct ServerToolbar: ToolbarContent {
    @Environment(AppState.self) private var app
    @Environment(\.openSettings) private var openSettings

    var body: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                if app.desk { app.desk = false }
                else { app.withPro(.laptop) { app.desk = true } }
            } label: {
                Label(app.desk ? String(localized: "Exits desk mode") : String(localized: "Desk mode"),
                      systemImage: app.desk ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
            }
            .help(app.desk ? String(localized: "Exits desk mode") : String(localized: "Desk mode"))
            .keyboardShortcut("d", modifiers: [.command, .option])
        }
        ToolbarItem(placement: .primaryAction) {
            Button(mac("Requests"), systemImage: "list.bullet.rectangle") { app.place = .requests }
                .help(String(localized: "Recent requests"))
        }
        ToolbarItem(placement: .primaryAction) {
            Button { app.settingsTab = .server; openSettings() } label: { Label(String(localized: "Server settings"), systemImage: "slider.horizontal.3") }
                .help(String(localized: "Port, key and limits"))
        }
    }
}

enum Links {
    static let clients = URL(string: "https://github.com/dheerajjha/pocketd/blob/main/docs/client-configurations.md")!
    static let source = URL(string: "https://github.com/dheerajjha/pocketd")!
    static let privacy = ProCopy.privacyURL
    static let terms = ProCopy.termsURL
    static let review = URL(string: "macappstore://apps.apple.com/app/id6811137664?action=write-review")!
}
