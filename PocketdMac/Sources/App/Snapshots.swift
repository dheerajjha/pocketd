#if DEBUG
import AppKit
import SwiftUI

/// Draws the app's screens to PNG files without showing anything on the user's display or taking focus.
///
///     MyApp.app/Contents/MacOS/MyApp -snapshot <folder> [-only <name>] [-dark]
///
/// Each screen opens in a real window parked far outside every display, and the app captures its own window. Toolbars,
/// materials and AppKit controls come out as they ship. Apple lets a process capture its own windows without the
/// Screen Recording permission.
@MainActor
enum Snapshots {
    struct Screen {
        let name: String
        let size: CGSize
        let view: AnyView
        var exercise: (@MainActor (NSWindow) async throws -> Void)?

        init<V: View>(_ name: String, width: CGFloat = 1100, height: CGFloat = 720, @ViewBuilder _ view: () -> V) {
            self.name = name
            self.size = CGSize(width: width, height: height)
            self.view = AnyView(view())
        }
    }

    /// AppKit moves titled windows back onto a display; this one stays where it is put.
    private final class ParkedWindow: NSWindow {
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
        override var canBecomeKey: Bool { true }
    }

    private struct Failure: Error, CustomStringConvertible { let description: String }

    static var requested: Bool { CommandLine.arguments.contains("-snapshot") }

    private static func value(_ flag: String) -> String? {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: flag), i + 1 < a.count else { return nil }
        return a[i + 1]
    }

    /// Call from `main` before the SwiftUI app starts. Never returns.
    static func run(_ screens: @escaping @MainActor () -> [Screen]) -> Never {
        // Started from a terminal, macOS sometimes makes a new app active before its policy can change. Asking to be a
        // background app from the start makes that rarer, and when it still happens focus goes straight back.
        (CFBundleGetInfoDictionary(CFBundleGetMainBundle()) as NSDictionary as? NSMutableDictionary)?["LSUIElement"] = true
        let front = NSWorkspace.shared.frontmostApplication
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { NSApp.deactivate() }
            front?.activate()
        }
        let folder = URL(fileURLWithPath: value("-snapshot") ?? NSTemporaryDirectory(), isDirectory: true)
        let only = value("-only")
        let dark = CommandLine.arguments.contains("-dark")
        Task { @MainActor in
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let wanted = only?.split(separator: ",").map(String.init)
                for screen in screens() where wanted?.contains(screen.name) ?? true {
                    let file = folder.appendingPathComponent("\(screen.name)\(dark ? "-dark" : "").png")
                    try await capture(screen, dark: dark).write(to: file)
                    print("snapshot \(file.path)")
                }
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("snapshot failed: \(error)\n".utf8))
                exit(1)
            }
        }
        app.run()
        exit(0)
    }

    /// ScreenCaptureKit refuses windows outside every display, and the SDK hides this older call, so it is looked up by
    /// name. Debug builds only: it must never reach a store build.
    private static func grab(_ id: CGWindowID) -> CGImage? {
        typealias Grab = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let lib = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY),
              let symbol = dlsym(lib, "CGWindowListCreateImage") else { return nil }
        let includingWindow: UInt32 = 1 << 3, ignoreFraming: UInt32 = 1 << 0, bestResolution: UInt32 = 1 << 3
        return unsafeBitCast(symbol, to: Grab.self)(.null, includingWindow, id, ignoreFraming | bestResolution)?.takeRetainedValue()
    }

    private static func capture(_ screen: Screen, dark: Bool) async throws -> Data {
        let window = ParkedWindow(contentRect: CGRect(origin: CGPoint(x: -30_000, y: -30_000), size: screen.size),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let root = screen.view.desktopLayout()
        if CommandLine.arguments.contains("-large") {
            window.contentViewController = NSHostingController(rootView: root.dynamicTypeSize(.accessibility1))
        } else {
            window.contentViewController = NSHostingController(rootView: root)
        }
        window.setContentSize(screen.size)
        window.setFrameOrigin(CGPoint(x: -30_000, y: -30_000))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        if let exercise = screen.exercise { try await exercise(window) }
        // Let onAppear, tasks, queries and entrance animations settle.
        try await Task.sleep(for: .milliseconds(1200))

        return try png(window, name: screen.name)
    }

    static func recordFrame(_ window: NSWindow, name: String) throws {
        guard let path = value("-snapshot") else { return }
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        try png(window, name: name).write(to: folder.appendingPathComponent(name + ".png"))
    }

    /// Sample the moving glass before doing any PNG compression. Encoding on
    /// the main thread between exposures would change the timing being observed.
    static func burst(_ window: NSWindow, name: String, count: Int, every interval: Duration) async throws {
        guard let path = value("-snapshot") else { return }
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        var frames: [CGImage] = []
        for index in 0..<count {
            if index > 0 { try await Task.sleep(for: interval) }
            guard let image = grab(CGWindowID(window.windowNumber)) else { throw Failure(description: name) }
            frames.append(image)
        }
        for (index, frame) in frames.enumerated() {
            guard let png = NSBitmapImageRep(cgImage: frame).representation(using: .png, properties: [:]) else {
                throw Failure(description: name)
            }
            try png.write(to: folder.appendingPathComponent("\(name)-\(index).png"))
        }
    }

    static func switchSounds() throws {
        guard let path = value("-snapshot") else { return }
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        for on in [true, false] {
            let wave = SwitchTone.wave(on: on)
            guard let sound = NSSound(data: wave), sound.duration > 0 else { throw Failure(description: "switch tone") }
            try wave.write(to: folder.appendingPathComponent(on ? "on.wav" : "off.wav"))
        }
    }

    private static func png(_ window: NSWindow, name: String) throws -> Data {
        guard let image = grab(CGWindowID(window.windowNumber)) else {
            throw Failure(description: "\(name): the window server returned no image")
        }
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw Failure(description: "\(name): could not encode the PNG")
        }
        return png
    }
}
#endif
