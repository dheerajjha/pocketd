import AppKit
import PocketdKit
import SwiftUI

/// The menu bar's menus.
struct AppCommands: Commands {
    let app: AppState
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openURL) private var openURL
    @FocusedValue(\.exportChat) private var exportChat

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button(String(localized: "About Pocketd")) { About.show() }
        }
        CommandGroup(replacing: .newItem) {
            Button(mac("New Chat")) {
                app.chat.startNew()
                show(.chat)
            }
            .keyboardShortcut("n")
        }
        CommandGroup(replacing: .importExport) {
            Button(mac("Export…")) { exportChat?.run() }
                .keyboardShortcut("e")
                .disabled(exportChat == nil)
        }
        CommandGroup(before: .sidebar) {
            place(mac("Server"), .server, "1")
            place(mac("Brains"), .brains, "2")
            place(mac("Requests"), .requests, "3")
            place(mac("Chat"), .chat, "4")
            place(String(localized: "Today"), .today, "5")
            place(String(localized: "Routines"), .routines, "6")
            Divider()
        }
        CommandMenu(mac("Chat")) {
            Button(mac("Larger Text")) { app.chat.setTextSize(app.chat.textSize + 1) }
                .keyboardShortcut("+").disabled(app.chat.textSize == ChatModel.sizes.upperBound)
            Button(mac("Smaller Text")) { app.chat.setTextSize(app.chat.textSize - 1) }
                .keyboardShortcut("-").disabled(app.chat.textSize == ChatModel.sizes.lowerBound)
            Button(mac("Default Text Size")) { app.chat.setTextSize(ChatModel.usualSize) }
                .keyboardShortcut("0").disabled(app.chat.textSize == ChatModel.usualSize)
            Divider()
            Button(String(localized: "Stop")) { app.chat.stop() }
                .keyboardShortcut(".")
                .disabled(!app.chat.isReplying)
            Button(mac("Ask Again")) { app.chat.askAgain() }
                .keyboardShortcut("r")
                .disabled(!app.chat.canRepeat || app.chat.isReplying || !app.brains.readiness.canAnswer)
            Divider()
            Menu(String(localized: "Brain")) { BrainChoices().environment(app) }
            Button(mac("Free Memory")) { Task { await app.brains.freeMemory() } }
                .disabled(app.brains.residentID == nil || app.chat.isReplying || app.server.isAnswering)
        }
        CommandMenu(mac("Server")) {
            let turnOn = !app.server.isWanted || app.server.problem != nil
            Button(turnOn ? mac("Turn Server On") : mac("Turn Server Off")) {
                if !app.server.isWanted, !app.isPro { show(.server) }
                app.setServer(turnOn)
            }
            .keyboardShortcut("s", modifiers: [.command, .option])
            Divider()
            Button(mac("Copy Address")) {
                copy(app.server.mainURL.absoluteString)
                app.usage.record(.shareUsed(kind: .address))
            }
            .keyboardShortcut("c", modifiers: [.command, .option])
            Button(String(localized: "Copy the key")) { copy(app.server.configuration.apiKey) }
                .disabled(!app.server.configuration.requiresAuth)
            Button(mac("Web chat")) { openURL(app.server.localURL.appendingPathComponent("chat")) }
                .keyboardShortcut("b", modifiers: [.command, .option])
                .disabled(!app.server.isRunning)
            Button(String(localized: "New code")) {
                Task { await app.server.newPairingCode() }
                show(.server)
            }
            .keyboardShortcut("p", modifiers: [.command, .option])
            .disabled(!app.server.isRunning || !app.server.configuration.requiresAuth)
        }
        CommandGroup(replacing: .help) {
            Button(mac("Connect an app")) { openURL(Links.clients) }
            Button(mac("Source Code")) { openURL(Links.source) }
            Button(String(localized: "Privacy policy")) { openURL(Links.privacy) }
            Button(String(localized: "Rate Pocketd")) { openURL(Links.review) }
            Divider()
            Button(mac("Copy Diagnostics")) {
                copy(Diagnostics.text(app))
                app.usage.record(.shareUsed(kind: .diagnostics))
            }
        }
    }

    private func place(_ title: String, _ place: AppState.Place, _ key: KeyEquivalent) -> some View {
        Button(title) { show(place) }.keyboardShortcut(key)
    }

    private func show(_ place: AppState.Place) {
        if place == .chat, app.place != .chat { app.ask() } else { app.place = place }
        openWindow(id: "main")
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

@MainActor
private enum About {
    /// The outside parts, as the iPhone app lists them.
    private static let parts = [
        ("llama.cpp", "MIT", "https://github.com/ggml-org/llama.cpp"),
        ("LocalLLMClient", "MIT", "https://github.com/tattn/LocalLLMClient"),
        ("FlyingFox", "MIT", "https://github.com/swhitty/FlyingFox"),
        ("Mixpanel", "Apache 2.0", "https://github.com/mixpanel/mixpanel-swift")
    ]

    static func show() {
        let centred = NSMutableParagraphStyle()
        centred.alignment = .center
        centred.lineSpacing = 2
        let plain: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: centred
        ]
        let credits = NSMutableAttributedString(string: String(localized: "Open source") + " · MIT\n\n", attributes: plain)
        for (name, licence, address) in parts {
            var linked = plain
            linked[.link] = URL(string: address)
            credits.append(NSAttributedString(string: name, attributes: linked))
            credits.append(NSAttributedString(string: " · \(licence)\n", attributes: plain))
        }
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
        NSApp.activate()
    }
}

/// The app's own record of what it has been doing, for someone asking for help. Loads, stops and failures; the type it is
/// made of has nowhere to put a question or an answer.
@MainActor
enum Diagnostics {
    static func text(_ app: AppState) -> String {
        let info = Bundle.main.infoDictionary
        let system = ProcessInfo.processInfo.operatingSystemVersion
        let version = "\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"
        let log = DiagnosticLog.export(environment: DiagnosticLog.Environment(
            appVersion: info?["CFBundleShortVersionString"] as? String ?? "?",
            build: info?["CFBundleVersion"] as? String ?? "?",
            deviceModel: model,
            systemVersion: version,
            modelID: app.brains.residentID,
            contextTokens: app.server.configuration.maxContextTokens
        ))
        return log.replacingOccurrences(of: "iOS \(version)", with: "macOS \(version)")
    }

    /// "Mac17,8", which millions of Macs share.
    private static var model: String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        guard size > 0 else { return "Mac" }
        var name = [UInt8](repeating: 0, count: size)
        sysctlbyname("hw.model", &name, &size, nil, 0)
        return String(decoding: name.prefix { $0 != 0 }, as: UTF8.self)
    }
}
