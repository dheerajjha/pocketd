import PocketdKit
import SwiftUI

/// What the menu bar item opens: the server's switch and address, the code for a new device, and the brain in use.
struct MenuBarPanel: View {
    @Environment(AppState.self) private var app
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openURL) private var openURL
    private var server: ServerModel { app.server }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if server.isRunning {
                Button { show(.server) } label: {
                    ArcLight(level: server.condition == .ok ? 1 : 0, flight: server.traffic.flight).frame(height: 83)
                        .overlay(alignment: .bottom) {
                            if let answering = server.requests.first(where: { $0.isQuestion && $0.statusCode == 0 && (server.traffic.request == nil || $0.id == server.traffic.request) }) {
                                Text(answering.wire + (server.traffic.count > 0 ? " · " + Format.count(server.traffic.count) : ""))
                                    .font(.callout.monospacedDigit().weight(.medium)).foregroundStyle(.white).padding(.bottom, 10)
                            }
                        }
                        .background { NightSurface(lit: server.condition == .ok) }
                        .clipShape(RoundedRectangle(cornerRadius: 13)).padding([.top, .horizontal], 6)
                }.buttonStyle(PressStyle()).help(mac("Go to Server")).accessibilityLabel(mac("Go to Server"))
            }
            HStack(spacing: PDSpacing.s) {
                Button { show(.server) } label: {
                    HStack(spacing: 9) {
                        if !server.isRunning { BrandMark(size: 32) }
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: PDSpacing.xs) {
                                Text(mac("Pocketd server")).font(.system(size: 13, weight: .semibold))
                                if !app.isPro { ProTag() }
                            }
                            Text(server.summary)
                                .font(Font.pd.secondary)
                                .foregroundStyle(server.dot == .trouble ? Color.pd.caution : .secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }.multilineTextAlignment(.leading)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help(mac("Go to Server") + "  ⌘1")
                Spacer(minLength: 0)
                Toggle(mac("Server"), isOn: Binding(get: { server.isWanted && server.problem == nil }, set: setServer))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .help(mac("Server") + "  ⌥⌘S")
            }
            .padding(PDSpacing.s)

            if let problem = server.problem {
                VStack(alignment: .leading, spacing: PDSpacing.xs) {
                    Text(problem.sentence)
                        .font(Font.pd.secondary)
                        .foregroundStyle(Color.pd.caution)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: PDSpacing.xs) { ProblemActions(problem: problem) }.controlSize(.small)
                }
                .padding(.horizontal, PDSpacing.s)
                .padding(.bottom, PDSpacing.s)
            } else if server.isRunning {
                VStack(alignment: .leading, spacing: PDSpacing.xs) {
                    HStack(spacing: PDSpacing.xs) {
                        Text(server.mainURL.absoluteString)
                            .environment(\.layoutDirection, .leftToRight)
                            .font(.system(size: 13, weight: .medium, design: .rounded)).monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                        CopyButton(help: mac("Copy Address")) { server.mainURL.absoluteString } copied: {
                            app.usage.record(.shareUsed(kind: .address))
                        }
                        .buttonStyle(.borderless)
                        if server.configuration.requiresAuth {
                            CopyButton(help: String(localized: "Copy the key"), symbol: "key.horizontal") { server.configuration.apiKey }
                                .buttonStyle(.borderless)
                        }
                        Button(mac("Web chat"), systemImage: "safari") { openURL(server.localURL.appendingPathComponent("chat")) }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .foregroundStyle(Color.pd.inkSecondary)
                            .help(mac("Web chat") + "  ⌥⌘B")
                    }
                    if server.configuration.requiresAuth {
                        TimelineView(.periodic(from: .now, by: 1)) { tick in
                            HStack {
                                Text(String(localized: "Pairing code")).foregroundStyle(.secondary)
                                Spacer()
                                if server.pairing.isLive(at: tick.date), let code = server.pairing.code {
                                    Text(verbatim: "\(code.prefix(3)) \(code.suffix(3))").monospacedDigit().fontWeight(.medium)
                                        .environment(\.layoutDirection, .leftToRight)
                                } else {
                                    Button(String(localized: "New code")) { Task { await server.newPairingCode() } }.controlSize(.small)
                                }
                            }.font(Font.pd.body)
                        }
                    }
                    if let last = server.requests.first(where: { $0.isQuestion && ($0.statusCode == 200 || $0.statusCode == 0) }) {
                        Button { server.selectedRequest = last.id; show(.requests) } label: {
                            HStack {
                                Text(last.statusCode == 0 ? last.outcomeText : mac("Last asked")).foregroundStyle(.secondary)
                                Spacer()
                                Text(last.source).monospacedDigit().lineLimit(1).truncationMode(.middle)
                                Image(systemName: "chevron.forward").font(.caption).foregroundStyle(.secondary)
                            }.font(Font.pd.body).contentShape(Rectangle())
                        }.buttonStyle(.plain).help(mac("Requests") + "  ⌘3")
                    }
                }
                .padding(.horizontal, PDSpacing.s)
                .padding(.bottom, PDSpacing.s)
            }

            Divider()
            HStack(spacing: PDSpacing.xs) {
                Button { show(.brains) } label: {
                    HStack(spacing: 9) {
                        if let id = app.brains.loadingID ?? app.brains.residentID ?? app.brains.preferredDownload?.id {
                            BrainPortrait(id: id, size: 32)
                        } else if let transfer = app.brains.transfers.values.first(where: \.isActive) {
                            BrainPortrait(id: transfer.id, size: 28, progress: transfer.fraction)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(brain.title).font(Font.pd.body.weight(.medium)).lineLimit(2).truncationMode(.middle)
                            Text(brain.detail).font(Font.pd.secondary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }.multilineTextAlignment(.leading)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help(mac("Brains") + "  ⌘2")
                Spacer(minLength: 0)
                if app.brains.residentID != nil {
                    Button(mac("Free Memory")) { Task { await app.brains.freeMemory() } }
                        .controlSize(.small)
                        .disabled(app.chat.isReplying || server.isAnswering)
                }
            }
            .padding(PDSpacing.s)
            Divider()

            VStack(spacing: 0) {
                PanelRow(title: mac("New Chat"), symbol: "square.and.pencil", shortcut: "⌘N") {
                    app.chat.startNew()
                    show(.chat)
                }
                PanelRow(title: String(localized: "Today"), symbol: "sun.max", shortcut: "⌘5") { show(.today) }
                PanelRow(title: mac("Open Pocketd"), symbol: "macwindow") { show(app.place) }
                SettingsLink { PanelLabel(title: mac("Settings…"), symbol: "gearshape", shortcut: "⌘,") }.buttonStyle(PanelStyle())
                PanelRow(title: mac("Quit Pocketd"), symbol: "power", shortcut: "⌘Q") { NSApp.terminate(nil) }
            }
            .padding(5)
        }
        .frame(width: 300)
        .tint(Color.pd.accent)
    }

    private func setServer(_ on: Bool) {
        // Without Pro the switch leads to the sheet, which needs the window it is on.
        if on, !app.isPro { show(.server) }
        app.setServer(on)
    }

    private func show(_ place: AppState.Place) {
        app.place = place
        openWindow(id: "main")
        NSApp.activate()
    }

    private var brain: (title: String, detail: String) {
        if let id = app.brains.loadingID { return (app.brains.name(of: id), mac("Loading…")) }
        if let id = app.brains.residentID {
            return (app.brains.name(of: id), mac("In memory, about \(memoryText(app.brains.residentBytes ?? 0))"))
        }
        if let brain = app.brains.preferredDownload { return (brain.displayName, Intro.Copy.ready) }
        switch app.brains.readiness {
        case .checking: return (mac("Brains"), mac("Checking the files…"))
        case .none: return (String(localized: "No model"), mac("Open Pocketd to choose one"))
        case let .arriving(name, fraction, _):
            return (name, mac("Downloading") + (fraction.map { ", \($0.formatted(.percent.precision(.fractionLength(0))))" } ?? ""))
        case let .loading(name): return (name, mac("Loading…"))
        case .ready: return (mac("No server model"), mac("Only downloaded models can answer other devices."))
        case let .blocked(reason): return (mac("Not ready"), reason)
        }
    }
}

private struct PanelRow: View {
    let title: String
    let symbol: String
    var shortcut: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) { PanelLabel(title: title, symbol: symbol, shortcut: shortcut) }.buttonStyle(PanelStyle())
    }
}

private struct PanelLabel: View {
    let title: String
    let symbol: String
    var shortcut: String?

    var body: some View {
        HStack(spacing: PDSpacing.xs) {
            Image(systemName: symbol).frame(width: 18).foregroundStyle(.secondary)
            Text(title)
            Spacer(minLength: 0)
            if let shortcut { Text(verbatim: shortcut).font(.callout).foregroundStyle(.secondary).environment(\.layoutDirection, .leftToRight) }
        }
        .font(Font.pd.body)
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
    }
}

/// Lights up under the pointer, as a menu's rows do.
private struct PanelStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration) }

    private struct Row: View {
        let configuration: Configuration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(configuration.isPressed ? 0.14 : isHovered ? 0.08 : 0))
                )
                .onHover { isHovered = $0 }
        }
    }
}

/// The menu bar item: the app's arc, its top point filled while the server is on.
enum MenuBarIcon {
    @MainActor
    static func image(isOn: Bool, pulse: Double? = nil) -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 16), flipped: false) { _ in
            NSColor.black.set()
            let arc = NSBezierPath()
            arc.lineWidth = 1.7
            arc.lineCapStyle = .round
            // Half an ellipse, from foot to foot.
            let (left, right, base, rise, bend) = (3.2, 16.8, 3.0, 9.4, 0.5523)
            let middle = (left + right) / 2, reach = (right - left) / 2
            arc.move(to: NSPoint(x: left, y: base))
            arc.curve(to: NSPoint(x: middle, y: base + rise),
                      controlPoint1: NSPoint(x: left, y: base + rise * bend), controlPoint2: NSPoint(x: middle - reach * bend, y: base + rise))
            arc.curve(to: NSPoint(x: right, y: base),
                      controlPoint1: NSPoint(x: middle + reach * bend, y: base + rise), controlPoint2: NSPoint(x: right, y: base + rise * bend))
            arc.stroke()
            for x in [left, right] { NSBezierPath(ovalIn: NSRect(x: x - 1.7, y: base - 1.7, width: 3.4, height: 3.4)).fill() }
            // The live point sits clear of the arc, so its two states can be told apart at this size.
            let point = NSRect(x: middle - 2.9, y: base + rise - 2.9, width: 5.8, height: 5.8)
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: point.insetBy(dx: -1.1, dy: -1.1)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            if isOn {
                if let pulse {
                    let angle = CGFloat(pulse) * .pi
                    let dot = NSRect(x: middle - reach * cos(angle) - 2.6, y: base + rise * sin(angle) - 2.6,
                                     width: 5.2, height: 5.2)
                    NSGraphicsContext.current?.compositingOperation = .clear
                    NSBezierPath(ovalIn: dot.insetBy(dx: -0.85, dy: -0.85)).fill()
                    NSGraphicsContext.current?.compositingOperation = .sourceOver
                    NSBezierPath(ovalIn: dot).fill()
                }
                NSBezierPath(ovalIn: point).fill()
            } else {
                let ring = NSBezierPath(ovalIn: point.insetBy(dx: 0.75, dy: 0.75))
                ring.lineWidth = 1.4
                ring.stroke()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = isOn ? mac("Pocketd, server on") : mac("Pocketd, server off")
        return image
    }
}
