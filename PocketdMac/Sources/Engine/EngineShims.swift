import Foundation
import LocalLLMClient
import PocketdKit
import Security

// What the iPhone app's engine files expect to find beside them.

extension LlamaEngine: ServingEngine {}
extension BonjourAdvertiser: ServerAdvertising {}

extension SystemModelEngine: BuiltInEngine {
    func availability() -> BuiltInBrainAvailability { Self.availability }
}

/// Probe the actual signature. An unsigned or locally signed build must never construct a cloud model.
enum AppleCloudSigning {
    static var permitsRequests: Bool {
        #if DEBUG
        false
        #else
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        return SecTaskCopyValueForEntitlement(task, "com.apple.developer.private-cloud-compute" as CFString, nil) as? Bool == true
        #endif
    }
}

extension PhoneBrain: PersonalEngine {
    func checkCloud() async -> AppleCloudStatus { await SystemModelEngine.checkedCloudStatus() }

    func connect(calendar: Bool, reminders: Bool) async {
        var tools: [(tool: any LLMTool, group: CapabilityGroup)] = []
        if calendar { tools.append((CalendarTool(), .calendar)) }
        if reminders { tools.append((RemindersTool(), .reminders)) }
        await updateAbilities(calendar: calendar, reminders: reminders, health: false, registrations: tools)
    }
}
