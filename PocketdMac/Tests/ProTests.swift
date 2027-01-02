import Foundation
import Testing
@testable import PocketdKit

/// What Pocketd Pro is asked for, and what happens when the App Store says no. The rules are `ProAccess`, as on the iPhone.
@MainActor
@Suite("Pocketd Pro")
struct ProTests {
    @Test("the server needs Pro, whoever may connect, and starts by itself once Pro is on")
    func serverGate() async throws {
        let rig = try Rig(brains: ["smollm2-360m"])
        await rig.start()
        rig.app.isPro = false
        rig.app.setServer(true)
        await eventually("Pro is offered") { rig.app.proRequest != nil }
        #expect(rig.app.proRequest?.feature == .laptop)
        #expect(!rig.server.isWanted)

        // Closed without buying: nothing happens, and nothing is owed later.
        let declined = try #require(rig.app.proRequest)
        rig.app.proRequest = nil
        rig.app.proSheetClosed(declined)
        #expect(!rig.server.isWanted)

        rig.app.setServer(true)
        await eventually("Pro is offered again") { rig.app.proRequest != nil }
        let accepted = try #require(rig.app.proRequest)
        rig.app.isPro = true
        rig.app.proSheetClosed(accepted)
        await eventually("the server is on") { rig.server.isRunning }
        await rig.remove()
    }

    @Test("someone who already has Pro isn't offered it in the first moments after launch")
    func settles() async throws {
        let rig = try Rig(brains: ["smollm2-360m"])
        await rig.start()
        rig.app.isPro = false
        rig.app.settlePro = { [app = rig.app] in app.isPro = true }
        rig.app.setServer(true)
        await eventually("the server is on") { rig.server.isRunning }
        #expect(rig.app.proRequest == nil)
        await rig.remove()
    }

    @Test("a server left on goes off, and stays off, when there is no Pro")
    func revoked() async throws {
        let rig = try Rig(brains: ["smollm2-360m"])
        await rig.start()
        await rig.server.start()
        rig.app.proChecked(isPro: false)
        await eventually("the server is off") { !rig.server.isRunning && !rig.server.isWanted }
        #expect(!rig.defaults.bool(forKey: Keys.serverShouldRun))
        await rig.remove()

        let kept = try Rig(brains: ["smollm2-360m"])
        await kept.start()
        await kept.server.start()
        kept.app.proChecked(isPro: true)
        #expect(kept.server.isRunning)
        await kept.remove()
    }

    @Test("the recommended brain is free, and so is every one already here; the rest are Pro")
    func brains() async throws {
        let rig = try Rig(brains: ["smollm2-360m"])
        await rig.start()
        rig.app.isPro = false
        let pick = try #require(rig.brains.recommended)
        let here = try #require(rig.brains.record("smollm2-360m"))
        #expect(!rig.brains.needsPro(pick))
        #expect(!rig.brains.needsPro(here))
        let others = ModelCatalog.all.filter { ![pick.id, here.id].contains($0.id) }
        #expect(!others.isEmpty)
        for record in others { #expect(rig.brains.needsPro(record), "\(record.id)") }

        rig.app.get(try #require(others.first))
        await eventually("Pro is offered") { rig.app.proRequest?.feature == .brains }
        #expect(rig.brains.transfers.isEmpty)
        await rig.remove()
    }

    @Test("a download that was stopped halfway can be finished without Pro")
    func halfway() async throws {
        let rig = try Rig()
        let record = try #require(ModelCatalog.all.first { $0.id != rig.brains.recommended?.id })
        #expect(rig.brains.needsPro(record))
        var stopped = ModelTransfer(record: record, state: .waiting)
        stopped.advance(to: .paused("Paused."))
        rig.brains.stage(transfers: [stopped])
        #expect(!rig.brains.needsPro(record))
        await rig.remove()
    }

    @Test("chatting never asks for Pro")
    func chat() async throws {
        let rig = try Rig(brains: ["smollm2-360m"])
        await rig.start()
        rig.app.isPro = false
        rig.chat.draft = "Hello"
        rig.chat.send()
        await eventually("the reply is finished") { rig.chat.messages.count == 2 && !rig.chat.isReplying }
        #expect(rig.app.proRequest == nil)
        await rig.remove()
    }
}
