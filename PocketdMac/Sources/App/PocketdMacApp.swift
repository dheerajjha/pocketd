import PocketdKit
import SwiftUI
import EventKit

struct PocketdMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage(Keys.showsMenuBarItem) private var showsMenuBarItem = true
    @State private var app: AppState
    /// Made with the app: its App Store listener has to be running from launch.
    @State private var pro: ProStore

    init() {
        let app = AppState(Live.dependencies())
        app.powerFeedback = ServerSwitch.feedback
        let pro = ProStore(
            recordAnalytics: { app.usage.record($0) },
            publishAnalyticsPlan: { app.usage.product.context.plan = $0 }
        )
        app.settlePro = { [weak app] in
            await pro.settle()
            await pro.refreshIfNeeded()
            app?.isPro = pro.isPro
        }
        _app = State(initialValue: app)
        _pro = State(initialValue: pro)
        delegate.app = app
        Self.follow(pro, for: app)
        // Not a window's task: the server has to come back at login with no window open.
        EntryPoints.install(app)
        Task {
            await app.start(isFirstLaunch: FirstLaunch.claim(evidenceOfPriorUse: !app.needsWelcome))
            await EntryPoints.started(app)
        }
    }

    /// Tells the app each time the App Store's answer changes. Not a window's task either: opened at login there is no
    /// window, and the menu bar item has the server's switch on it.
    private static func follow(_ pro: ProStore, for app: AppState) {
        let (hasChecked, isPro) = withObservationTracking {
            (pro.hasChecked, pro.isPro)
        } onChange: {
            Task { @MainActor in follow(pro, for: app) }
        }
        if hasChecked { app.proChecked(isPro: isPro) }
    }

    var body: some Scene {
        Window("Pocketd", id: "main") {
            MainWindow()
                .environment(app)
                .environment(pro)
                .desktopLayout()
        }
        .defaultSize(width: 1080, height: 720)
        .commands { AppCommands(app: app) }

        Settings {
            SettingsView().environment(app).environment(pro).desktopLayout()
        }

        MenuBarExtra(isInserted: $showsMenuBarItem) {
            MenuBarPanel().environment(app).environment(pro).desktopLayout()
        } label: {
            Image(nsImage: MenuBarIcon.image(isOn: app.server.isRunning,
                pulse: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : app.server.traffic.menuPosition))
        }
        .menuBarExtraStyle(.window)
    }
}

/// Only a switch the user operated can make a sound. Login, network changes,
/// thermal pauses and each arriving request are silent, including in Desk mode.
@MainActor private enum ServerSwitch {
    private static let on = NSSound(data: SwitchTone.wave(on: true))
    private static let off = NSSound(data: SwitchTone.wave(on: false))

    static func feedback(isOn: Bool) {
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: Keys.switchSound) as? Bool != false,
              defaults.object(forKey: "com.apple.sound.uiaudio.enabled") as? Bool != false else { return }
        on?.stop()
        off?.stop()
        (isOn ? on : off)?.play()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var app: AppState?
    private var lastActive: Date?
    private var updates: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        updates = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .EKEventStoreChanged).map({ _ in true }) {
                guard let app = self?.app else { return }
                await app.day.refresh()
            }
        }
        // Opened by the Mac at login: the menu bar item is enough, and a window nobody asked for is in the way.
        if wasOpenedAtLogin, UserDefaults.standard.object(forKey: Keys.showsMenuBarItem) as? Bool ?? true {
            // On the next pass, once SwiftUI has put its window up.
            DispatchQueue.main.async {
                for window in NSApp.windows where window.canBecomeMain { window.close() }
            }
        }
    }

    /// Closing the window leaves the server and the menu bar item running.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        updates?.cancel()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard let app else { return }
        app.usage.product.context.appearance = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light
        // The iPhone counts a return to the screen. On a Mac that is a click on another window, so only a real absence counts.
        if lastActive.map({ Date().timeIntervalSince($0) > 30 * 60 }) ?? true { app.usage.record(.appForegrounded) }
        lastActive = Date()
        // Apple Intelligence may have been switched on, or finished arriving, in the meantime.
        Task {
            await app.brains.refreshBuiltIn()
            await app.day.refresh()
            await app.routines.runDue()
        }
    }

    func applicationDidResignActive(_ notification: Notification) { lastActive = Date(); app?.chat.checkpointDraft() }

    /// Quitting waits for the conversation to be saved, and for a download to be put down where it can be picked up again.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let app else { return .terminateNow }
        Task {
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await app.finish() }
                group.addTask { try? await Task.sleep(for: .seconds(6)) }
                await group.next()
                group.cancelAll()
            }
            if app.chat.saveFailed {
                let alert = NSAlert()
                alert.messageText = ConversationChange.saveFailureMessage
                alert.addButton(withTitle: String(localized: "Cancel"))
                alert.addButton(withTitle: mac("Quit without saving"))
                guard alert.runModal() == .alertSecondButtonReturn else {
                    sender.reply(toApplicationShouldTerminate: false); return
                }
            }
            await app.shutdown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    private var wasOpenedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

}
