import Foundation
import PocketdKit
import Testing

@Suite("The Mac lamp and library")
struct DesignTests {
    @Test("recent endpoints represent distinct actual clients, favouring the stream in flight")
    func clients() {
        let now = Date()
        func client(_ address: String, status: Int = 200, age: Double = 10, path: String = "/api/chat") -> RequestLogEntry {
            .init(date: now.addingTimeInterval(-age), method: "POST", path: path, clientAddress: address, statusCode: status)
        }
        let current = client("192.168.1.1", status: 0)
        let second = client("192.168.1.2", status: 0)
        let local = client("127.0.0.1")
        let log = [second, current, client("192.168.1.1"), client("192.168.1.3", status: 401), client("192.168.1.4", age: 301),
                   client("192.168.1.5", path: "/v1/models"), local, client("::1")]
        let result = RecentClients(log, since: nil, now: now, sending: current.id)
        #expect(result.entries == [current, second, local])
        #expect(RecentClients([local], since: now, now: now).entries.isEmpty)
        #expect(RecentClients((0..<20).map { client("192.168.2.\($0)") }, since: nil, now: now).entries.count == 4)
    }

    @Test("an idle or distant light cannot illuminate a terminal")
    func light() {
        #expect(Flight().energy(at: 0) == 0)
        let entering = Flight(incoming: 0.05)
        #expect(entering.energy(at: 0) > entering.energy(at: 1))
        let serving = Flight(outgoing: [0.5, 0.51, 0.52])
        #expect(serving.energy(at: 0.5) == 1)
        #expect(serving.energy(at: 1) == 0)
    }

    @Test("two clients can interleave their chunks without resetting the lamp")
    @MainActor func overlap() async {
        let time = Date()
        let lamp = Traffic()
        var first = RequestLogEntry(date: time, method: "POST", path: "/api/chat", clientAddress: "192.168.1.8")
        let second = RequestLogEntry(date: time, method: "POST", path: "/v1/chat/completions", clientAddress: "127.0.0.1")
        lamp.observe([first])
        lamp.sent(first.id, at: time, model: "one")
        lamp.observe([second, first])
        lamp.sent(second.id, at: time, model: "two")
        lamp.sent(first.id, at: time, model: "one")
        await eventually("two chunks for the lead client") { lamp.count == 2 && lamp.request == first.id }
        first.statusCode = 200
        lamp.observe([second, first])
        #expect(lamp.count == 1 && lamp.request == second.id && lamp.model == "two")
        lamp.clear()
        #expect(lamp.count == 0 && lamp.flight.isStill && lamp.menuPosition == nil)
    }

    @Test("both tones are short mono WAVs with quiet starts, ends and peaks", arguments: [true, false])
    func tone(on: Bool) {
        let wave = SwitchTone.wave(on: on)
        #expect(String(decoding: wave.prefix(4), as: UTF8.self) == "RIFF")
        #expect(String(decoding: wave[8..<12], as: UTF8.self) == "WAVE")
        #expect(wave[22] == 1 && wave[34] == 16)
        let samples = wave.dropFirst(44).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        #expect(samples.first == 0 && samples.last == 0)
        #expect(samples.count < SwitchTone.sampleRate / 2)
        #expect((2500...9000).contains(Int(samples.map(\.magnitude).max() ?? 0)))
    }

    @Test("only successful, deliberate switches signal, never a listener restart")
    @MainActor func switching() async throws {
        let rig = try Rig()
        await rig.start()
        var calls = [Bool]()
        rig.app.powerFeedback = { calls.append($0) }
        rig.app.setServer(true)
        await eventually("on") { calls == [true] }
        await rig.server.stop()
        await rig.server.start()
        rig.app.setServer(false)
        await eventually("off") { calls == [true, false] }
        await rig.remove()
    }

    @Test("Undo log clear preserves intervening requests once and never replays the wire")
    @MainActor func clearTraffic() async throws {
        let rig = try Rig()
        await rig.start()
        let first = RequestLogEntry(date: .now, method: "GET", path: "/api/tags", statusCode: 200)
        let second = RequestLogEntry(date: .now, method: "GET", path: "/v1/models", statusCode: 200)
        await rig.server.server.log.record(first)
        await eventually("first") { rig.server.requests == [first] }
        await rig.server.clearRequests(allowUndo: true)
        await rig.server.server.log.record(second)
        await eventually("second") { rig.server.requests == [second] }
        rig.server.undoClear()
        rig.server.undoClear()
        #expect(rig.server.requests == [second, first])
        #expect(await rig.server.server.log.all() == [second])
        await rig.server.clearRequests(allowUndo: true)
        await rig.server.clearRequests()
        rig.server.undoClear()
        #expect(rig.server.requests.isEmpty && !rig.server.canUndoClear)
        await rig.remove()
    }

    @Test("each curated model has a distinct colour and silhouette; custom emblems are stable")
    func emblems() {
        let designs = ModelCatalog.all.map { BrainDesign($0.id) }
        #expect(Set(designs.map(\.hue)).count == designs.count)
        for design in designs {
            #expect(design.motif != .prism)
            #expect(designs.filter { $0.motif == design.motif }.count == 1)
        }
        #expect(BrainDesign("other-brain-Q4") == BrainDesign("other-brain-Q4"))
        #expect(BrainDesign("other-brain-Q4") != BrainDesign("other-brain-Q5"))
    }

    @Test("catalogue estimates include the projector; only measured shapes respond to context")
    @MainActor func fit() async throws {
        let rig = try Rig()
        let catalogue = try #require(ModelCatalog.model(withID: "smolvlm-500m"))
        let fallback = MemoryFill(catalogue, budget: rig.brains.budget)
        var withoutPictures = catalogue
        withoutPictures.projectorSizeBytes = 0
        #expect(fallback.bytes > rig.brains.memoryNeeded(withoutPictures))
        #expect(!fallback.measured && fallback.display.contains("≈"))

        var installed = try #require(ModelCatalog.model(withID: "qwen3-1.7b"))
        installed.ggufDimensions = GGUFModelDimensions(
            architecture: "qwen3", blockCount: 28, embeddingLength: 2048, headCount: 16, headCountKV: 8,
            keyLength: 128, valueLength: 128, vocabularySize: 151_936, trainedContextLength: 32_768)
        let full = MemoryFill(installed, budget: rig.brains.budget)
        #expect(full.measured && full.bytes == installed.memoryEstimate(atContext: 8192).totalBytes)
        await rig.server.change { $0.maxContextTokens = 2048 }
        #expect(MemoryFill(catalogue, budget: rig.brains.budget) == fallback)
        #expect(MemoryFill(installed, budget: rig.brains.budget).fraction < full.fraction)
        #expect(MemoryFill(bytes: 550, capacity: 500).fraction == 1)
        #expect(MemoryFill(bytes: 0, capacity: 0).fraction == 0)
        await rig.remove()
    }

    @Test("library filter reads local names, identifiers, owners and precision")
    func filter() throws {
        var sample = try #require(ModelCatalog.model(withID: "smollm2-360m"))
        sample.displayName = "Café • وردة"
        for term in ["Cafe", " وردة ", "360m", "huggingfacetb", "q8_0", ""] { #expect(sample.matchesLibrary(term)) }
        #expect(!sample.matchesLibrary("other"))
    }

    @Test("the menu bar app requests downloads it can start and pause itself")
    func transferPolicy() throws {
        let info = Repository.root.appendingPathComponent("PocketdMac/Support/Info.plist")
        let values = try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: info), format: nil) as? [String: Any])
        #expect(values["PocketdDownloadsInProcess"] as? Bool == true)
    }
}

@Suite("Desktop reading and recovery") @MainActor
struct ReadingTests {
    @Test("Undo restores the last draft and photo, including text typed just before deleting")
    func restore() async throws {
        let rig = try Rig()
        await rig.start()
        let id = rig.chat.currentID
        rig.chat.draft = "Original"
        rig.chat.checkpointDraft()
        rig.chat.draft = "Revised"
        rig.chat.attach(Data([1, 2]))
        await rig.chat.delete(id)
        #expect(rig.chat.conversation(id) == nil)
        rig.chat.undoDelete()
        #expect(rig.chat.currentID == id && rig.chat.draft == "Revised")
        #expect(rig.chat.pictures == [Data([1, 2])])
        let next = try Rig(after: rig)
        await next.start()
        #expect(next.chat.draft == "Revised" && next.chat.pictures == [Data([1, 2])])
        await next.remove()
    }

    @Test("Undo never takes a new editor and a privacy erase forgets Undo")
    func keepNew() async throws {
        let rig = try Rig()
        await rig.start()
        let first = rig.chat.currentID
        rig.chat.draft = "An old draft"
        await rig.chat.delete(first)
        rig.chat.draft = "A newer one"
        rig.chat.undoDelete()
        #expect(rig.chat.draft == "A newer one" && rig.chat.conversation(first)?.draft == "An old draft")
        await rig.chat.delete(first)
        await rig.chat.deleteAll()
        rig.chat.undoDelete()
        #expect(rig.chat.conversation(first) == nil && rig.chat.deleted == nil)
        await rig.remove()
    }

    @Test("continuing a long conversation stages only the question for an explicit send")
    func continueQuestion() async throws {
        let rig = try Rig()
        await rig.start()
        let question = ChatMessage.user("Summarise this paragraph")
        let old = Conversation(messages: [question])
        rig.chat.stage([old], showing: old.id, failure: ReplyFailure(InferenceError.contextExhausted))
        rig.chat.continueInNewChat()
        #expect(rig.chat.currentID != old.id && rig.chat.draft == question.content)
        #expect(rig.chat.messages.isEmpty && !rig.chat.isReplying)
        #expect(rig.chat.conversation(old.id)?.messages == [question])
        await rig.remove()
    }

    @Test("the reading size is bounded and survives a relaunch")
    func pointSize() async throws {
        let rig = try Rig()
        rig.chat.setTextSize(-10)
        #expect(rig.chat.textSize == ChatModel.sizes.lowerBound)
        rig.chat.setTextSize(110)
        let next = try Rig(after: rig)
        #expect(next.chat.textSize == ChatModel.sizes.upperBound)
        await next.remove()
    }
}
