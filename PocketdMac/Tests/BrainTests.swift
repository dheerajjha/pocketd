import Foundation
import Testing
@testable import PocketdKit

/// Which brains there are, which one answers, and what this Mac has room for.
@MainActor
@Suite("Brains")
struct BrainTests {
    private func tiny(_ web: LocalWeb, bytes: Int, id: String = "tiny") -> ModelRecord {
        ModelRecord(
            id: id, displayName: "Tiny", repoID: "someone/tiny", filename: "tiny.gguf", parameters: "0B", quantization: "Q8_0",
            sizeBytes: Int64(bytes), contextLength: 2048, license: "MIT", sourceURL: web.url.appendingPathComponent("tiny.gguf")
        )
    }

    // MARK: What fits

    @Test("a brain may have 58% of a Mac's memory", arguments: [8, 16, 24, 48, 128])
    func budget(gigabytes: Int64) async throws {
        let rig = try Rig(memory: gigabytes * Rig.gigabyte)
        let share = Double(rig.brains.budget.usableBytes) / Double(gigabytes * Rig.gigabyte)
        #expect(abs(share - 0.58) < 0.001)
        await rig.remove()
    }

    @Test("a small Mac is told what is too big for it, and a big one gets the lot")
    func fitting() async throws {
        let (smallMac, largeMac) = (try Rig(memory: 8 * Rig.gigabyte), try Rig(memory: 64 * Rig.gigabyte))
        let (small, large) = (smallMac.brains, largeMac.brains)
        for record in ModelCatalog.all { #expect(large.fit(record) == .comfortable, "\(record.id)") }
        #expect(small.fit(try #require(ModelCatalog.model(withID: "smollm2-360m"))) == .comfortable)
        var huge = try #require(ModelCatalog.model(withID: "qwen3-4b"))
        huge.sizeBytes = 9_000_000_000
        #expect(small.fit(huge) == .willNotFit)
        #expect(small.fit(huge).words == "Too big for this Mac")
        #expect(DeviceBudget.Fit.tight.words == "Tight fit")
        await smallMac.remove()
        await largeMac.remove()
    }

    @Test("one brain is recommended, from the iPhone app's list, and it fits", arguments: [8, 16, 24, 48, 128])
    func recommendation(gigabytes: Int64) async throws {
        let rig = try Rig(memory: gigabytes * Rig.gigabyte)
        let pick = try #require(rig.brains.recommended)
        #expect(ModelCatalog.model(withID: pick.id) != nil)
        #expect(rig.brains.fit(pick) == .comfortable)
        #expect(!rig.brains.needsPro(pick))
        await rig.remove()
    }

    // MARK: What is listed

    @Test("downloads under way come first, then the one recommended, then the smallest")
    func order() async throws {
        let rig = try Rig()
        let catalogue = ModelCatalog.all.sorted { $0.totalDownloadBytes < $1.totalDownloadBytes }
        let (largest, paused) = (try #require(catalogue.last), catalogue[catalogue.count - 2])
        var stopped = ModelTransfer(record: paused, state: .waiting)
        stopped.advance(to: .paused("Paused."))
        rig.brains.stage(transfers: [stopped, ModelTransfer(record: largest, state: .waiting)])
        let listed = rig.brains.toDownload.map(\.id)
        #expect(Array(listed.prefix(3)) == [largest.id, paused.id, rig.brains.recommended?.id])
        let rest = rig.brains.toDownload.dropFirst(3).map(\.totalDownloadBytes)
        #expect(rest == rest.sorted())
        #expect(Set(listed).count == listed.count)
        #expect(Set(listed) == Set(ModelCatalog.all.map(\.id)))
        await rig.remove()
    }

    @Test("what is on this Mac isn't offered again, and the one in use is first")
    func installedFirst() async throws {
        let rig = try Rig(brains: ["qwen3-1.7b", "smollm2-360m"])
        await rig.start()
        rig.brains.use(.downloaded(id: "smollm2-360m"))
        #expect(rig.brains.onThisMac.map(\.id) == ["smollm2-360m", "qwen3-1.7b"])
        #expect(rig.brains.served().map(\.id) == ["smollm2-360m", "qwen3-1.7b"])
        #expect(!rig.brains.toDownload.contains { ["smollm2-360m", "qwen3-1.7b"].contains($0.id) })
        await rig.remove()
    }

    // MARK: Which one answers

    @Test("with nothing chosen, Apple's model answers where there is one, then a download, then nothing")
    func effective() async throws {
        let none = try Rig()
        await none.start()
        #expect(none.brains.effective == nil)
        #expect(none.brains.readiness == .none)
        await none.remove()

        let built = try Rig(brains: ["smollm2-360m"], builtIn: .available)
        await built.start()
        #expect(built.brains.effective == .builtIn)
        #expect(built.brains.readiness == .ready(name: "Built into your Mac"))
        await built.remove()

        let downloaded = try Rig(brains: ["smollm2-360m"])
        await downloaded.start()
        #expect(downloaded.brains.effective == .downloaded(id: "smollm2-360m"))
        #expect(downloaded.brains.readiness == .ready(name: "SmolLM2 360M"))
        await downloaded.remove()
    }

    @Test("a choice survives a restart")
    func choiceKept() async throws {
        let first = try Rig(brains: ["qwen3-1.7b", "smollm2-360m"], builtIn: .available)
        await first.start()
        first.brains.use(.downloaded(id: "smollm2-360m"))
        let second = try Rig(builtIn: .available, after: first)
        await second.start()
        #expect(second.brains.effective == .downloaded(id: "smollm2-360m"))
        // Going back to Apple's for chats keeps the download other apps get.
        second.brains.use(.builtIn)
        #expect(second.brains.served().first?.id == "smollm2-360m")
        await second.remove()
    }

    @Test("a private cloud brain is refused: this Mac has none")
    func noCloud() async throws {
        let rig = try Rig(brains: ["smollm2-360m"])
        await rig.start()
        rig.brains.use(.privateCloudCompute)
        #expect(rig.brains.choice == nil)
        #expect(rig.brains.effective == .downloaded(id: "smollm2-360m"))
        await #expect(throws: InferenceError.noModelLoaded) { _ = try await rig.brains.prepare(.privateCloudCompute) }
        await rig.remove()
    }

    @Test("Apple's model that is switched off says how to switch it on")
    func builtInOff() async throws {
        let rig = try Rig(builtIn: .turnedOff)
        await rig.start()
        rig.brains.use(.builtIn)
        guard case let .blocked(reason) = rig.brains.readiness else { Issue.record("it should be blocked"); return }
        #expect(reason.contains("System Settings"))
        #expect(!BuiltInWords.isListed(.notEligible))
        #expect(BuiltInWords.isListed(.turnedOff))
        await rig.remove()
    }

    // MARK: Memory

    @Test("a brain is put in memory for a question and let go when nobody has asked for a while")
    func loadAndRelease() async throws {
        let rig = try Rig(brains: ["smollm2-360m"])
        await rig.start()
        #expect(rig.brains.residentID == nil)
        _ = try await rig.brains.prepare(.downloaded(id: "smollm2-360m"))
        #expect(rig.brains.residentID == "smollm2-360m")
        #expect((rig.brains.residentBytes ?? 0) > 0)

        rig.app.releaseAfter = .fiveMinutes
        await rig.app.releaseIfIdle(now: Date().addingTimeInterval(4 * 60))
        #expect(rig.brains.residentID == "smollm2-360m")
        await rig.app.releaseIfIdle(now: Date().addingTimeInterval(6 * 60))
        #expect(rig.brains.residentID == nil)
        #expect(rig.brains.isInstalled("smollm2-360m"))

        _ = try await rig.brains.prepare(.downloaded(id: "smollm2-360m"))
        rig.app.releaseAfter = .never
        await rig.app.releaseIfIdle(now: Date().addingTimeInterval(7 * 86_400))
        #expect(rig.brains.residentID == "smollm2-360m")
        await rig.remove()
    }

    @Test("a brain that won't start says why, and can be tried again")
    func loadFailure() async throws {
        let engine = ScriptedEngine(loadFailure: InferenceError.backend("llama_model_load: failed to allocate buffer"))
        let rig = try Rig(brains: ["smollm2-360m"], engine: engine)
        await rig.start()
        await #expect(throws: (any Error).self) { _ = try await rig.brains.prepare(.downloaded(id: "smollm2-360m")) }
        guard case let .blocked(reason) = rig.brains.readiness else { Issue.record("it should be blocked"); return }
        #expect(reason.hasPrefix("SmolLM2 360M didn't start."))
        #expect(!reason.contains("llama"))
        #expect(rig.brains.loadingID == nil)

        await engine.mend()
        rig.brains.use(.downloaded(id: "smollm2-360m"))
        #expect(rig.brains.readiness == .ready(name: "SmolLM2 360M"))
        _ = try await rig.brains.prepare(.downloaded(id: "smollm2-360m"))
        #expect(rig.brains.residentID == "smollm2-360m")
        await rig.remove()
    }

    // MARK: Downloads

    @Test("a download is listed as it arrives and can answer once it has")
    func download() async throws {
        let weights = Data((0..<900_000).map { UInt8($0 % 251) })
        let web = try await LocalWeb { _ in LocalWeb.Response(body: weights) }
        let rig = try Rig()
        await rig.start()
        rig.brains.download(tiny(web, bytes: weights.count))
        #expect(rig.brains.transfers["tiny"]?.isActive == true)
        guard case .arriving = rig.brains.readiness else { Issue.record("it should be arriving"); return }
        await eventually("it is here") { rig.brains.isInstalled("tiny") }
        #expect(rig.brains.transfers.isEmpty)
        #expect(rig.brains.readiness.canAnswer)
        #expect(try Data(contentsOf: rig.brains.store.fileURL(for: tiny(web, bytes: 0))) == weights)
        #expect(rig.analytics.events.contains { if case .modelDownloadCompleted("tiny", _) = $0 { true } else { false } })
        web.stop()

        let second = try Rig(after: rig)
        await second.start()
        #expect(second.brains.isInstalled("tiny"))
        await second.remove()
    }

    @Test("a paused download keeps its bytes and carries on from them")
    func pauseAndResume() async throws {
        let weights = Data((0..<6_000_000).map { UInt8($0 % 251) })
        let web = try await LocalWeb { _ in LocalWeb.Response(body: weights, isSlow: true) }
        let rig = try Rig()
        await rig.start()
        let record = tiny(web, bytes: weights.count)
        rig.brains.download(record)
        await eventually("some of it is here") { (rig.brains.transfers["tiny"]?.bytesSoFar?.receivedBytes ?? 0) > 500_000 }
        await rig.brains.pause("tiny")
        guard case let .paused(sentence)? = rig.brains.transfers["tiny"]?.state else {
            Issue.record("it should be paused, and is \(String(describing: rig.brains.transfers["tiny"]?.state))")
            return
        }
        #expect(sentence.hasSuffix("kept."))
        #expect(!rig.brains.isInstalled("tiny"))
        #expect(!rig.brains.hasActiveDownloads)

        rig.brains.download(record)
        await eventually("it is here", within: .seconds(30)) { rig.brains.isInstalled("tiny") }
        #expect((web.requests.last?.from ?? 0) > 0, "the second request should have asked for the rest only")
        #expect(try Data(contentsOf: rig.brains.store.fileURL(for: record)) == weights)
        web.stop()
        await rig.remove()
    }

    @Test("a download that fails says so in plain words and can be thrown away")
    func failure() async throws {
        let web = try await LocalWeb { _ in .json("{}", status: 404) }
        let rig = try Rig()
        await rig.start()
        rig.brains.download(tiny(web, bytes: 1000))
        await eventually("it has stopped") { rig.brains.transfers["tiny"]?.isActive == false }
        switch rig.brains.transfers["tiny"]?.state {
        case let .failed(sentence)?, let .paused(sentence)?:
            #expect(!sentence.contains("127.0.0.1"))
            #expect(!sentence.contains("http"))
        default: Issue.record("it should have failed")
        }
        #expect(!rig.brains.isInstalled("tiny"))
        await rig.brains.discard("tiny")
        #expect(rig.brains.transfers.isEmpty)
        web.stop()
        await rig.remove()
    }

    @Test("removing a brain takes its file and lets go of its memory")
    func delete() async throws {
        let rig = try Rig(brains: ["qwen3-1.7b", "smollm2-360m"])
        await rig.start()
        rig.brains.use(.downloaded(id: "smollm2-360m"))
        _ = try await rig.brains.prepare(.downloaded(id: "smollm2-360m"))
        let file = rig.brains.store.fileURL(for: try #require(rig.brains.record("smollm2-360m")))
        #expect(await rig.brains.delete("smollm2-360m"))
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(rig.brains.residentID == nil)
        #expect(rig.brains.effective == .downloaded(id: "qwen3-1.7b"))
        #expect(await !rig.brains.delete("smollm2-360m"))
        await rig.remove()
    }

    @Test("a file that changed on disk is set aside, not used")
    func changedFile() async throws {
        let first = try Rig(brains: ["smollm2-360m"])
        await first.start()
        let file = first.brains.store.fileURL(for: try #require(first.brains.record("smollm2-360m")))
        let good = try Data(contentsOf: file)
        try Data("changed of smollm2-360m".utf8).write(to: file)
        let second = try Rig(after: first)
        await second.start()
        #expect(second.brains.installed.isEmpty)
        #expect(second.brains.unavailable.map(\.id) == ["smollm2-360m"])
        #expect(second.brains.readiness == .none)

        try good.write(to: file)
        await second.brains.checkFiles()
        #expect(second.brains.isInstalled("smollm2-360m"))
        await second.remove()
    }
}
