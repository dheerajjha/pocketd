import Foundation
import Testing
@testable import PocketdKit

/// What is counted, when it isn't, and that it is the iPhone app's list with one property more.
@MainActor
@Suite("Usage data")
struct UsageDataTests {
    @Test("on until it is switched off, and off stays off after a restart")
    func consent() async throws {
        let first = try Rig()
        #expect(first.app.usage.consent.permitsSending)
        await first.start()
        #expect(first.analytics.events.contains(.appOpened(isFirstLaunch: false)))

        first.app.usage.share(false)
        #expect(first.analytics.wasStopped)
        // What was waiting to be sent went with the identifier.
        #expect(first.analytics.events.isEmpty)
        first.analytics.resume()
        first.app.place = .server
        first.app.usage.record(.appForegrounded)
        #expect(first.analytics.events.isEmpty, "the switch has to hold by itself, whatever the library behind it does")

        let second = try Rig(after: first)
        #expect(!second.app.usage.consent.permitsSending)
        await second.start()
        #expect(second.analytics.events.isEmpty)
        second.app.usage.share(true)
        second.app.place = .brains
        #expect(second.analytics.events.contains(.screenViewed(screen: .brain)))
        await second.remove()
    }

    @Test("a reply that began while sharing was off is never counted")
    func startedBefore() async throws {
        let rig = try Rig()
        rig.app.usage.share(false)
        let start = Date()
        rig.app.usage.share(true)
        rig.app.usage.record(.answerFeedback(positive: true), since: start.addingTimeInterval(-1))
        #expect(rig.analytics.events.isEmpty)
        await rig.remove()
    }

    @Test("every event says it came from the Mac, and adds nothing else")
    func platform() {
        var context = AnalyticsContext()
        context.plan = .lifetime
        let events: [AnalyticsEvent] = [
            .appOpened(isFirstLaunch: true), .serverStarted, .serverStopped(servedSeconds: 12), .chatMessageSent(modelID: "qwen3-1.7b"),
            .modelDownloadStarted(modelID: "someone-private-model", sizeBytes: 1), .screenViewed(screen: .ask), .shareUsed(kind: .address),
            .paywallViewed(trigger: .laptop), .errorShown(area: .server, code: 48), .answerFeedback(positive: false)
        ]
        for event in events {
            let ours = MacEventProperties.values(for: event, environment: .debug, context: context)
            #expect(ours["platform"] == .string("mac"), "\(event.name)")
            var without = ours
            without["platform"] = nil
            #expect(without == event.properties(installEnvironment: .debug, context: context), "\(event.name)")
            let allowed = (AnalyticsSchema.allowedProperties[event.name] ?? []).union(AnalyticsSchema.contextProperties).union(["platform"])
            #expect(Set(ours.keys).isSubset(of: allowed), "\(event.name)")
            #expect(Set(ours.keys).isDisjoint(with: AnalyticsSchema.forbiddenProperties), "\(event.name)")
        }
    }

    @Test("nothing asked, answered or addressed is in what is recorded")
    func nothingPrivate() async throws {
        let rig = try Rig(brains: ["smollm2-360m"])
        await rig.start()
        rig.chat.draft = "my secret question"
        rig.chat.send()
        await eventually("the reply is finished") { rig.chat.messages.count == 2 && !rig.chat.isReplying }
        await rig.server.start()
        _ = try await rig.ask("api/chat", ["model": "smollm2-360m", "messages": [["role": "user", "content": "another secret"]]])
        await eventually("the request is counted") {
            rig.analytics.events.contains { if case .onDeviceClientConnected = $0 { true } else { false } }
        }
        for event in rig.analytics.events {
            let sent = String(describing: MacEventProperties.values(for: event, environment: .debug, context: nil))
            for word in ["secret", "127.0.0.1", rig.server.configuration.apiKey] { #expect(!sent.contains(word), "\(event.name)") }
        }
        await rig.remove()
    }

    @Test("the privacy manifest declares what the iPhone app's does")
    func manifest() throws {
        func manifest(_ path: String) throws -> [String: Any] {
            let data = try Data(contentsOf: Repository.root.appendingPathComponent(path))
            return try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        }
        let (mac, iPhone) = (try manifest("PocketdMac/Support/PrivacyInfo.xcprivacy"), try manifest("App/Resources/PrivacyInfo.xcprivacy"))
        for key in ["NSPrivacyTracking", "NSPrivacyTrackingDomains", "NSPrivacyCollectedDataTypes"] {
            #expect(mac[key] as? NSObject == iPhone[key] as? NSObject, "\(key)")
            #expect(mac[key] != nil, "\(key)")
        }
    }
}
