import AppKit
import PocketdKit
import SystemConfiguration

/// The app's real parts.
@MainActor
enum Live {
    static func dependencies() -> Dependencies {
        let support = URL.applicationSupportDirectory
        var live = dependencies(
            models: (try? ModelStore.defaultDirectory()) ?? support.appendingPathComponent("Models"),
            conversations: (try? ConversationStore.defaultDirectory()) ?? support.appendingPathComponent("Conversations"),
            defaults: .standard,
            advertiser: BonjourAdvertiser()
        )
        live.daySource = EventAccess.shared
        return live
    }

    static func dependencies(models: URL, conversations: URL, defaults: UserDefaults, advertiser: any ServerAdvertising) -> Dependencies {
        #if DEBUG
        let analytics: any AnalyticsSink = LoggedAnalytics()
        #else
        let analytics: any AnalyticsSink = MacAnalytics()
        #endif
        let apple = SystemModelEngine()
        return Dependencies(
            modelsDirectory: models,
            conversationsDirectory: conversations,
            defaults: defaults,
            physicalMemoryBytes: Int64(ProcessInfo.processInfo.physicalMemory),
            makeEngine: { store in
                LlamaEngine(fileURL: { store.fileURL(for: $0) }, projectorURL: { store.projectorURL(for: $0) })
            },
            builtIn: apple,
            analytics: analytics,
            advertiser: advertiser,
            computerName: SCDynamicStoreCopyComputerName(nil, nil) as String? ?? "Pocketd",
            isPortTaken: { port in await Task.detached { PortProbe.isTaken(port) }.value },
            freePort: { port in await Task.detached { PortProbe.firstFree(after: port) }.value },
            localAddress: { NetworkInterface.localIPv4Address() },
            assistant: { engine in
                guard let downloaded = engine as? LlamaEngine else { return nil }
                return PhoneBrain(downloaded: downloaded, builtIn: apple)
            }
        )
    }
}

extension EventAccess: DaySource {
    nonisolated func status(_ entity: PersonalDataEntity) -> PersonalDataAuthorization { Self.authorization(for: entity) }
}

/// Shared schedule labels accept the system clock or an explicit date.
enum DemoClock { static var now: Date { Date() } }
