import Foundation
import IOKit.ps
import PocketdKit

/// The Mac's temperature and power, for the two settings that depend on them: when to pause serving, and whether the
/// Mac may be kept awake.
@MainActor
final class PowerWatch {
    struct Reading: Equatable, Sendable {
        var thermal: ThermalLevel = .nominal
        /// 0 to 1, or -1 on a Mac with no battery.
        var batteryLevel: Double = -1
        var isPluggedIn = true
    }

    private(set) var reading = Reading()
    var onChange: ((Reading) -> Void)?
    private var thermalObserver: (any NSObjectProtocol)?
    private var powerSource: CFRunLoopSource?

    func start() {
        guard thermalObserver == nil else { return }
        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        // The watch lives as long as the app, so the pointer stays good.
        let context = Unmanaged.passUnretained(self).toOpaque()
        powerSource = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let watch = Unmanaged<PowerWatch>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { watch.update() }
        }, context)?.takeRetainedValue()
        if let powerSource { CFRunLoopAddSource(CFRunLoopGetMain(), powerSource, .defaultMode) }
        update()
    }

    func stop() {
        if let thermalObserver { NotificationCenter.default.removeObserver(thermalObserver) }
        thermalObserver = nil
        if let powerSource { CFRunLoopSourceInvalidate(powerSource) }
        powerSource = nil
    }

    private func update() {
        let new = Self.read()
        guard new != reading else { return }
        reading = new
        onChange?(new)
    }

    private static func read() -> Reading {
        var reading = Reading(thermal: ThermalLevel(ProcessInfo.processInfo.thermalState))
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else { return reading }
        for source in sources {
            guard let facts = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  facts[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = facts[kIOPSCurrentCapacityKey] as? Int,
                  let most = facts[kIOPSMaxCapacityKey] as? Int, most > 0
            else { continue }
            reading.batteryLevel = Double(current) / Double(most)
            reading.isPluggedIn = facts[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        }
        return reading
    }
}

private extension ThermalLevel {
    init(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: self = .critical
        }
    }
}

/// Holds the Mac to its work: no App Nap while Pocketd is serving or writing, and no idle sleep while it serves on mains
/// power. On battery the Mac sleeps as it always would; a laptop kept awake in a bag is a flat laptop.
@MainActor
final class StayAwake {
    enum Mode: Equatable { case off, working, awake }

    private(set) var mode: Mode = .off
    private var activity: (any NSObjectProtocol)?

    static func mode(isServing: Bool, isWriting: Bool, keepsAwake: Bool, isPluggedIn: Bool) -> Mode {
        if isServing, keepsAwake, isPluggedIn { return .awake }
        return isServing || isWriting ? .working : .off
    }

    func set(_ new: Mode) {
        guard new != mode else { return }
        mode = new
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        switch new {
        case .off:
            activity = nil
        case .working:
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: mac("Answering with a local brain")
            )
        case .awake:
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep, .idleSystemSleepDisabled], reason: mac("Serving other apps and devices")
            )
        }
    }
}

/// How long a brain nobody is using stays in memory.
///
/// The iPhone lets go when Pocketd leaves the screen. A Mac app never does, so here it is a wait. The next question, from
/// this Mac or another device, loads it again, which takes a Mac a second or two.
enum ReleaseDelay: Int, CaseIterable, Identifiable {
    case fiveMinutes = 300
    case fifteenMinutes = 900
    case oneHour = 3600
    case never = 0

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .fiveMinutes: mac("5 minutes")
        case .fifteenMinutes: mac("15 minutes")
        case .oneHour: mac("1 hour")
        case .never: String(localized: "Never")
        }
    }

    static func stored(in defaults: UserDefaults) -> ReleaseDelay {
        // Never written and "never" are different answers.
        (defaults.object(forKey: Keys.releaseAfter) as? Int).flatMap(ReleaseDelay.init(rawValue:)) ?? .fifteenMinutes
    }

    func isDue(lastUse: Date, now: Date, isBusy: Bool) -> Bool {
        self != .never && !isBusy && now.timeIntervalSince(lastUse) >= Double(rawValue)
    }
}
