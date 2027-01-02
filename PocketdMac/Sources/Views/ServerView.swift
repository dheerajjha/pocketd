import PocketdKit
import SwiftUI

/// Whether the server is on, where it answers, and everything another app or device needs to use it.
struct ServerView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsExamples = false
    @State private var wide = false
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
                VStack(spacing: 18) {
                    let showCode = server.isRunning && server.configuration.requiresAuth
                    ServerLamp(height: min(max(203, box.size.height - (showCode ? 347 : 205)), box.size.width * 0.48))
                    notices
                    if showCode {
                        PairingCard().frame(maxWidth: 520)
                    }
                }
                .padding(22).frame(minHeight: box.size.height)
            }
        }
        .onExitCommand { app.desk = false }
    }

    private var dashboard: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ServerLamp(height: wide ? 280 : 203)
                notices
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 16) {
                        PairingCard().frame(minWidth: 305)
                        KeyCard().frame(minWidth: 300)
                    }.fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 14) { PairingCard(); KeyCard() }
                }
                if wide {
                    HStack(alignment: .top, spacing: 16) {
                        ConnectCard().frame(maxWidth: .infinity)
                        if !server.requests.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Button(String(localized: "Recent requests")) { app.place = .requests }.buttonStyle(.borderless)
                                RecentRequests(limit: 5)
                            }.frame(maxWidth: .infinity)
                        }
                    }
                } else {
                    links
                    if !server.requests.isEmpty { RecentRequests() }
                }
                if !server.isRunning, server.problem == nil {
                    Button { app.ask() } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "bubble.left.and.text.bubble.right").font(.title2)
                            Text(mac("You can chat here even when the server is off."))
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 6)
                            Image(systemName: "arrow.forward")
                        }
                        .foregroundStyle(Color.pd.accent).padding(16)
                        .background(Color.pd.accentSoft, in: RoundedRectangle(cornerRadius: 14))
                    }.buttonStyle(PressStyle()).accessibilityIdentifier("server.openAsk")
                }
            }
            .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.1), value: server.isRunning)
            .frame(maxWidth: wide ? 1230 : 1030)
            .padding(.horizontal, 24).padding(.vertical, 18)
            .frame(maxWidth: .infinity)
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 1160 } action: { wide = $0 }
    }

    private var links: some View {
        HStack(spacing: 12) {
            Button { showsExamples.toggle() } label: {
                Label(mac("Connect an app"), systemImage: "square.on.square")
            }
            .popover(isPresented: $showsExamples, arrowEdge: .bottom) {
                ConnectCard().frame(width: 516).padding(8).background(Color.pd.canvas)
            }
            Spacer()
            Button { app.place = .requests } label: {
                Label(String(localized: "Recent requests"), systemImage: "waveform.path.ecg")
            }
        }
        .buttonStyle(.borderless).foregroundStyle(Color.pd.accent).padding(.horizontal, 6)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var hovering = false
    @State private var networkPrimer = false
    var height: CGFloat = 203
    private var server: ServerModel { app.server }
    private var lit: Bool { server.isRunning && server.condition == .ok }
    private var active: RequestLogEntry? { server.requests.first { $0.isQuestion && $0.statusCode == 0 } }
    private var recent: RequestLogEntry? { active ?? server.requests.first { $0.isQuestion && $0.statusCode == 200 } }
    private var model: String? {
        if let active, server.traffic.request == active.id, let id = server.traffic.model { return app.brains.name(of: id) }
        return (active?.model ?? app.brains.residentID ?? app.brains.preferredDownload?.id).map(app.brains.name)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 9) {
                        Circle().fill(lit ? Color.current : .white.opacity(0.46)).frame(width: 9, height: 9)
                            .shadow(color: lit ? .current : .clear, radius: 6)
                        Text(heading).font(.system(size: 25, weight: .semibold)).accessibilityAddTraits(.isHeader)
                        if !app.isPro { ProTag() }
                    }
                    scope
                }
                Spacer(minLength: 8)
                power
            }
            .padding(.horizontal, 24).padding(.top, 18)
            diagram
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { address; Spacer(minLength: 4); buttons }
                VStack(alignment: .leading, spacing: 12) { address; buttons }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 22).padding(.vertical, 16)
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
            Text(mac("Only share on a trusted network. HTTP is unencrypted. macOS may ask about your local network; any answer is fine."))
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
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help(mac("Who can connect"))
    }

    private var power: some View {
        Button { app.setServer(!server.isWanted) } label: {
            ZStack {
                if app.checkingPro || server.state == .starting { ProgressView().controlSize(.small) }
                else { Image(systemName: "power").font(.system(size: 23, weight: .semibold)) }
            }
                .foregroundStyle(lit ? Color.obsidian : .current)
                .frame(width: 50, height: 50)
                .background(lit ? Color.current : Color.current.opacity(0.12), in: Circle())
                .overlay(Circle().strokeBorder(Color.current.opacity(0.64)))
                .background(Circle().fill(Color.current.opacity(lit ? 0.19 : 0.05)).padding(hovering ? -9 : -5))
                .shadow(color: .current.opacity(lit ? 0.52 : hovering ? 0.36 : 0), radius: 16)
        }.buttonStyle(PressStyle()).onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .spring(duration: 0.25), value: hovering)
            .accessibilityLabel(server.isWanted ? mac("Turn Server Off") : mac("Turn Server On"))
            .help(server.isWanted ? mac("Turn Server Off") : mac("Turn Server On"))
            .accessibilityIdentifier("server.power")
    }

    private var diagram: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height - 39
            let source = lit ? active?.source : nil
            ArcLight(level: lit ? 1 : 0, flight: server.traffic.flight, endpoints: false)
                .frame(width: width, height: height)
                .scaleEffect(x: layoutDirection == .rightToLeft ? -1 : 1)
            HStack(alignment: .top, spacing: 0) {
                terminal("desktopcomputer", model ?? String(localized: "No model"), width: width * 0.31) { app.place = .brains }
                Spacer(minLength: 0)
                terminal(server.networkURL != nil ? "network" : "macwindow.on.rectangle",
                         source ?? (server.networkURL != nil ? String(localized: "Local network") : mac("Local apps")),
                         width: width * 0.31) { app.place = .requests }
            }
            .offset(y: height * 0.825 - 23)
            readout.frame(width: width * 0.38, height: 72)
                .position(x: width / 2, y: height * 0.77)
        }
        .frame(height: height)
        .padding(.top, -14)
    }

    private func terminal(_ symbol: String, _ name: String, width: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 21, weight: .medium))
                    .frame(width: 46, height: 46)
                    .background(Color.obsidian, in: Circle())
                    .background(Circle().fill(Color.current.opacity(lit ? 0.48 : 0)).blur(radius: 17))
                    .overlay(Circle().strokeBorder(lit ? Color.current.opacity(0.82) : .white.opacity(0.35)))
                Text(name).lineLimit(1).truncationMode(.middle).monospacedDigit().font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9)).padding(.horizontal, 8)
            }
            .frame(width: width).contentShape(Rectangle())
        }.buttonStyle(PressStyle()).help(name)
    }

    private var readout: some View {
        VStack(spacing: 3) {
            if lit, let active {
                if server.traffic.count > 0 {
                    Text(Format.count(server.traffic.count)).font(.system(size: app.desk ? 48 : 36, weight: .medium, design: .rounded))
                        .monospacedDigit().contentTransition(reduceMotion ? .identity : .numericText())
                    Text(active.wire + " · " + mac("chunks sent")).font(.callout).foregroundStyle(Color.current)
                } else {
                    Text(String(localized: "Answering…")).font(.headline)
                    Text(active.wire).foregroundStyle(Color.current)
                }
            } else if lit, model != nil, let recent, let rate = recent.speedText {
                Text(String(localized: "\(rate) tokens/s")).font(.system(size: 20, weight: .medium, design: .rounded)).monospacedDigit()
                Text(mac("Last reply")).font(.callout).foregroundStyle(Color.current)
            } else if !lit, server.problem == nil, !server.isRunning {
                Button { app.setServer(true) } label: {
                    Label(mac("Turn Server On"), systemImage: "power")
                }.buttonStyle(LampButtonStyle())
                Text(verbatim: "Ollama  ·  OpenAI").font(.callout).foregroundStyle(.white.opacity(0.7))
            } else {
                Text(lit && model != nil ? Intro.Copy.ready : (model == nil ? mac("Choose a brain") : heading))
                    .font(.system(size: 18, weight: .medium))
                Text(verbatim: "Ollama  ·  OpenAI").font(.callout).foregroundStyle(.white.opacity(0.7))
            }
        }.multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
    }

    private var address: some View {
        Text(server.mainURL.absoluteString)
            .font(.system(size: 21, weight: .medium, design: .rounded)).monospacedDigit()
            .foregroundStyle(.white.opacity(server.isRunning ? 1 : 0.69))
            .environment(\.layoutDirection, .leftToRight)
            .textSelection(.enabled).lineLimit(1).fixedSize()
            .accessibilityLabel(String(localized: "Address, \(server.mainURL.absoluteString)"))
    }

    private var buttons: some View {
        HStack(spacing: PDSpacing.xs) {
            CopyButton(title: String(localized: "Copy"), help: mac("Copy Address")) {
                server.mainURL.absoluteString
            } copied: {
                app.usage.record(.shareUsed(kind: .address))
            }
            Button { openURL(server.localURL.appendingPathComponent("chat")) } label: {
                Label(mac("Open chat"), systemImage: "safari").frame(height: MacMetric.buttonLabel)
            }
            .help(String(localized: "Private chat in your browser"))
            .disabled(!server.isRunning)
        }
        .buttonStyle(LampButtonStyle()).fixedSize()
    }
}

struct LampButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.white.opacity(configuration.isPressed ? 0.26 : 0.115), in: Capsule())
            .opacity(enabled ? 1 : 0.52)
    }
}

struct RecentRequests: View {
    @Environment(AppState.self) private var app
    var limit = 3

    var body: some View {
        RowCard(data: app.server.requests.prefix(limit)) { entry in
            Button { app.place = .requests } label: {
                HStack(spacing: 12) {
                    Image(systemName: entry.statusCode == 0 ? "waveform" : entry.outcomeIsTrouble ? "exclamationmark.circle" : "checkmark.circle")
                        .foregroundStyle(entry.outcomeIsTrouble ? Color.pd.caution : .pd.accent).frame(width: 22)
                    Text(entry.source).fontWeight(.medium).monospacedDigit().lineLimit(1)
                    Text(entry.isQuestion ? entry.wire : entry.requestKind).foregroundStyle(Color.pd.inkSecondary).lineLimit(1)
                    Spacer(minLength: 8)
                    if let rate = entry.speedText { Text(String(localized: "\(rate) tokens/s")).monospacedDigit() }
                    else { Text(entry.outcomeText).foregroundStyle(Color.pd.accent) }
                    Text(entry.date, style: .time).foregroundStyle(Color.pd.inkSecondary).monospacedDigit().frame(minWidth: 70, alignment: .trailing)
                }.font(.system(size: 13)).padding(.horizontal, 16).padding(.vertical, 12).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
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
    let now: Date
    private var server: ServerModel { app.server }

    var body: some View {
        let pairing = server.pairing
        let live = server.isRunning && server.configuration.requiresAuth && pairing.isLive(at: now)
        VStack(alignment: .leading, spacing: PDSpacing.xs) {
            HStack(alignment: .center, spacing: PDSpacing.s) {
                if live, let code = pairing.code {
                    Text(verbatim: "\(code.prefix(3)) \(code.suffix(3))")
                        .font(.system(size: 28, weight: .semibold, design: .rounded).monospacedDigit())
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
            }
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
                    Toggle(mac("Required"), isOn: Binding(
                        get: { server.configuration.requiresAuth },
                        set: { on in Task { await server.change { $0.requiresAuth = on } } }
                    ))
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
                         ? mac("Anything on your network can use this Mac's brains. Only do this on a network you trust.")
                         : mac("Any app on this Mac can use it."))
                        .font(Font.pd.body)
                        .foregroundStyle(server.allowsOtherDevices ? Color.pd.caution : Color.pd.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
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

private struct ConnectCard: View {
    @Environment(AppState.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var chosen = "curl"
    private var server: ServerModel { app.server }

    private var snippets: [ClientSnippet] {
        ClientSnippets.all(
            baseURL: server.localURL,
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
                    Text(snippet?.note ?? "OpenAI: \(server.localURL.absoluteString)/v1\nOllama: \(server.localURL.absoluteString)")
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
