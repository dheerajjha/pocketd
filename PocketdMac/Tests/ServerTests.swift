import Foundation
import Testing
@testable import PocketdKit

/// The server as this app runs it, asked over real HTTP.
@MainActor
@Suite("Server")
struct ServerTests {
    @Test("turns on, answers in both formats, and turns off")
    func bothFormats() async throws {
        let rig = try Rig(brains: ["smollm2-360m"])
        await rig.start()
        #expect(rig.server.state == .stopped)
        await rig.server.start()
        #expect(rig.server.isRunning)
        #expect(rig.server.localURL.port != 0)

        let question: [[String: String]] = [["role": "user", "content": "Say this back"]]
        let openAI = try await rig.ask("v1/chat/completions", ["model": "smollm2-360m", "stream": true, "messages": question])
        #expect(openAI.status == 200)
        let events = openAI.text.components(separatedBy: "\n\n").filter { $0.hasPrefix("data: ") }.map { $0.dropFirst(6) }
        #expect(events.last == "[DONE]")
        let words = try events.dropLast().compactMap { event -> String? in
            let chunk = try JSONSerialization.jsonObject(with: Data(event.utf8)) as? [String: Any]
            let choice = (chunk?["choices"] as? [[String: Any]])?.first
            return (choice?["delta"] as? [String: Any])?["content"] as? String
        }
        #expect(words.joined() == "Say this back")

        let ollama = try await rig.ask("api/chat", ["model": "smollm2-360m", "messages": question])
        #expect(ollama.status == 200)
        let lines = try ollama.text.split(separator: "\n").map { try #require(JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]) }
        #expect(lines.last?["done"] as? Bool == true)
        #expect(lines.compactMap { ($0["message"] as? [String: Any])?["content"] as? String }.joined() == "Say this back")

        let address = rig.server.localURL
        await rig.server.stop()
        #expect(rig.server.state == .stopped)
        await #expect(throws: URLError.self) { _ = try await URLSession.shared.data(from: address.appendingPathComponent("health")) }
        await rig.remove()
    }

    @Test("a request that names no brain gets the one in use")
    func defaultBrain() async throws {
        let rig = try Rig(brains: ["smollm2-360m", "qwen3-1.7b"])
        await rig.start()
        rig.brains.use(.downloaded(id: "smollm2-360m"))
        await rig.server.start()
        let reply = try await rig.ask("v1/chat/completions", ["model": "", "messages": [["role": "user", "content": "Hello"]]])
        #expect(reply.status == 200)
        await eventually("the brain in use is in memory") { rig.brains.residentID == "smollm2-360m" }
        let listed = try await rig.ask("v1/models").json["data"] as? [[String: Any]]
        #expect(listed?.compactMap { $0["id"] as? String } == ["smollm2-360m", "qwen3-1.7b"])
        await rig.remove()
    }

    @Test("Apple's model is never offered to another app")
    func builtInStaysHome() async throws {
        let rig = try Rig(brains: ["smollm2-360m"], builtIn: .available)
        await rig.start()
        rig.brains.use(.builtIn)
        await rig.server.start()
        #expect(rig.brains.effective == .builtIn)
        let tags = try await rig.ask("api/tags").text
        #expect(tags.contains("smollm2-360m"))
        #expect(!tags.lowercased().contains("apple"))
        let named = try await rig.ask("v1/chat/completions", [
            "model": ModelRecord.builtInID, "messages": [["role": "user", "content": "Hello"]]
        ])
        #expect(named.status == 404)
        await rig.remove()
    }

    // MARK: The key

    @Test("a new key shuts out the old one at once, without the server stopping")
    func newKey() async throws {
        let rig = try Rig(brains: ["smollm2-360m"])
        await rig.start()
        await rig.server.start()
        let (old, address) = (rig.server.configuration.apiKey, rig.server.localURL)
        #expect(try await rig.ask("v1/models", key: old).status == 200)
        await rig.server.replaceKey()
        #expect(rig.server.configuration.apiKey != old)
        #expect(rig.server.localURL == address)
        #expect(try await rig.ask("v1/models", key: old).status == 401)
        #expect(try await rig.ask("v1/models").status == 200)
        #expect(try await rig.ask("v1/models", anonymous: true).status == 401)

        await rig.server.change { $0.requiresAuth = false }
        #expect(try await rig.ask("v1/models", anonymous: true).status == 200)
        await rig.remove()
    }

    @Test("a browser gets the key for the code on screen, once")
    func pairing() async throws {
        let rig = try Rig(brains: ["smollm2-360m"])
        await rig.start()
        await rig.server.start()
        await rig.server.newPairingCode()
        let code = try #require(await rig.server.server.pairing.snapshot().code)
        #expect(code.count == 6)
        await eventually("the code is on screen") { rig.server.pairing.code == code }

        let wrong = code == "000000" ? "111111" : "000000"
        #expect(try await rig.ask("pair", ["code": wrong], anonymous: true).status == 403)
        #expect(rig.server.pairing.code == code)
        let paired = try await rig.ask("pair", ["code": code], anonymous: true)
        #expect(paired.status == 200)
        #expect(paired.text.contains(rig.server.configuration.apiKey))
        await eventually("the code has gone") { rig.server.pairing.code == nil && rig.server.pairing.ending == .paired }
        let again = try await rig.ask("pair", ["code": code], anonymous: true)
        #expect(again.status == 403)
        #expect(!again.text.contains(rig.server.configuration.apiKey))
        await rig.remove()
    }

    // MARK: Ports

    @Test("a taken port is said, with a free one to use, and nothing is started")
    func portTaken() async throws {
        let rig = try Rig(isPortTaken: { $0 == 11434 })
        await rig.start()
        await rig.server.change { $0.port = 11434 }
        await rig.server.start()
        #expect(rig.server.problem == .portTaken(11434, free: 11435))
        #expect(!rig.server.isRunning)
        #expect(rig.server.isWanted)
        #expect(rig.analytics.events.contains(.errorShown(area: .server, code: Int(EADDRINUSE))))

        // Port 0 stands in for the offered one, which could be anybody's on the machine running this.
        await rig.server.change { $0.port = 0 }
        #expect(rig.server.isRunning)
        #expect(rig.server.problem == nil)
        await rig.remove()
    }

    @Test("a real listener counts as taking its port, whatever address it is on")
    func portProbe() async throws {
        let web = try await LocalWeb { _ in .json("{}") }
        let port = try #require(web.url.port.flatMap(UInt16.init(exactly:)))
        #expect(PortProbe.isTaken(port))
        let free = try #require(PortProbe.firstFree(after: port))
        #expect(free > port)
        #expect(!PortProbe.isTaken(free))
        web.stop()
        await eventually("the port is free again") { !PortProbe.isTaken(port) }
    }

    @Test("the last port has none after it")
    func lastPort() { #expect(PortProbe.firstFree(after: .max) == nil) }

    @Test("switching off while it is still starting leaves it off")
    func offWhileStarting() async throws {
        let (opened, open) = AsyncStream<Void>.makeStream()
        let rig = try Rig(isPortTaken: { _ in
            for await _ in opened { break }
            return false
        })
        await rig.start()
        await rig.server.change { $0.port = 49_999 }
        let starting = Task { await rig.server.start() }
        await eventually("it has been asked for") { rig.server.isWanted }
        await rig.server.stop()
        open.yield()
        await starting.value
        #expect(!rig.server.isRunning)
        #expect(!rig.server.isWanted)
        #expect(!rig.analytics.events.contains(.serverStarted))
        await rig.remove()
    }

    // MARK: Settings

    @Test("starts out answering this Mac alone, with a key")
    func firstSettings() {
        let small = ServerModel.firstConfiguration(physicalMemoryBytes: 8 * Rig.gigabyte)
        #expect(small.binding == .loopback)
        #expect(small.requiresAuth)
        #expect(small.apiKey.hasPrefix("pk-"))
        #expect(small.port == 11434)
        #expect(small.maxContextTokens == 4096)
        #expect(small.thermalTolerance == .pausesOnlyWhenCritical)
        #expect(ServerModel.firstConfiguration(physicalMemoryBytes: 16 * Rig.gigabyte).maxContextTokens == 8192)
        #expect(ServerModel.firstConfiguration(physicalMemoryBytes: 16 * Rig.gigabyte).apiKey != small.apiKey)
    }

    @Test("settings and a server left on come back after a restart")
    func relaunch() async throws {
        let first = try Rig(brains: ["smollm2-360m"])
        await first.start()
        await first.server.change { $0.sampling.temperature = 0.35; $0.maxContextTokens = 16_384 }
        await first.server.start()
        await first.app.finish()
        let key = first.server.configuration.apiKey
        // What quitting does to the socket, without what the switch would do to the setting.
        await first.server.server.stop()

        let second = try Rig(after: first)
        #expect(second.server.isWanted)
        await second.start()
        #expect(second.server.isRunning)
        #expect(second.server.configuration.apiKey == key)
        #expect(second.server.configuration.sampling.temperature == 0.35)
        #expect(second.brains.budget.servedContextTokens == 16_384)
        #expect(try await second.ask("v1/models", key: key).status == 200)

        await second.server.stop()
        let third = try Rig(after: second)
        await third.start()
        #expect(!third.server.isRunning)
        await third.remove()
    }

    @Test("a new context limit reaches the engine and what fits")
    func contextLimit() async throws {
        let engine = ScriptedEngine()
        let rig = try Rig(engine: engine)
        await rig.start()
        #expect(await engine.contextTokens == 8192)
        await rig.server.change { $0.maxContextTokens = 32_768 }
        #expect(await engine.contextTokens == 32_768)
        #expect(rig.brains.budget.servedContextTokens == 32_768)
        await rig.remove()
    }

    // MARK: The network

    @Test("only a server for other devices is put on the network")
    func advertising() async throws {
        let rig = try Rig(brains: ["smollm2-360m"])
        await rig.start()
        await rig.server.start()
        #expect(rig.advertiser.advertised == nil)
        #expect(rig.server.networkURL == nil)
        #expect(rig.server.mainURL.host() == "127.0.0.1")
        await rig.remove()
    }

    @Test("a new network address is picked up once nobody is waiting for an answer")
    func movingNetwork() async throws {
        let rig = try Rig(brains: ["smollm2-360m"], localAddress: { "10.0.0.7" })
        await rig.start()
        var configuration = rig.server.configuration
        configuration.binding = .localNetwork
        let waiting = RequestLogEntry(method: "POST", path: "/api/chat", clientAddress: "10.0.0.9")
        // Only what the app believes is staged. Its server is still set to answer on 127.0.0.1, so nothing here is on a network.
        let before = InferenceServer.State.running(host: "192.168.1.31", port: 4000)
        rig.server.stage(state: before, requests: [waiting], configuration: configuration)
        #expect(rig.server.networkURL?.absoluteString == "http://192.168.1.31:4000")

        await rig.server.networkChanged()
        #expect(rig.server.state == before)
        rig.server.stage(state: before, configuration: configuration)
        await rig.server.networkChanged()
        #expect(rig.server.isRunning)
        #expect(rig.server.state != before)
        #expect(rig.advertiser.advertised?.model == "smollm2-360m")
        await rig.remove()
    }

    @Test("staying on the same network leaves the server alone")
    func sameNetwork() async throws {
        let rig = try Rig()
        await rig.start()
        var configuration = rig.server.configuration
        configuration.binding = .localNetwork
        let before = InferenceServer.State.running(host: "192.168.1.31", port: 4000)
        rig.server.stage(state: before, configuration: configuration)
        await rig.server.networkChanged()
        #expect(rig.server.state == before)
        await rig.remove()
    }

    // MARK: Requests

    @Test("every request is listed, and never what was asked")
    func requestLog() async throws {
        let rig = try Rig(brains: ["smollm2-360m"])
        await rig.start()
        await rig.server.start()
        _ = try await rig.ask("v1/chat/completions", ["model": "smollm2-360m", "messages": [["role": "user", "content": "a private thing"]]])
        _ = try await rig.ask("v1/models", key: "pk-wrong")
        await eventually("both are listed") { rig.server.requests.count == 2 && !rig.server.isAnswering }

        let refused = try #require(rig.server.requests.first)
        #expect(refused.requestKind == "Brain list")
        #expect(refused.outcomeText == "Wrong key")
        #expect(refused.outcomeIsTrouble)
        #expect(refused.source == "This Mac")
        let answered = try #require(rig.server.requests.last)
        #expect(answered.outcomeText == "Answered")
        #expect(answered.model == "smollm2-360m")
        #expect(!String(describing: rig.server.requests).contains("private thing"))
        #expect(rig.server.lastUse != nil)

        await rig.server.clearRequests()
        await eventually("the list is empty") { rig.server.requests.isEmpty }
        await rig.remove()
    }

    @Test("a download another app asks for is this Mac's download too")
    func pull() async throws {
        let weights = Data(repeating: 7, count: 200_000)
        let web = try await LocalWeb { _ in LocalWeb.Response(body: weights) }
        let rig = try Rig()
        await rig.start()
        let record = ModelRecord(
            id: "tiny", displayName: "Tiny", repoID: "someone/tiny", filename: "tiny.gguf", parameters: "0B", quantization: "Q8_0",
            sizeBytes: Int64(weights.count), contextLength: 2048, license: "MIT", sourceURL: web.url.appendingPathComponent("tiny.gguf")
        )
        var last: DownloadProgress?
        for try await progress in rig.brains.pull(record) { last = progress }
        #expect(last?.fraction == 1)
        #expect(rig.brains.isInstalled("tiny"))
        #expect(rig.brains.transfers.isEmpty)
        await rig.server.start()
        #expect(try await rig.ask("api/tags").text.contains("tiny"))
        web.stop()
        await rig.remove()
    }

    // MARK: Heat and battery

    @Test("asks for a pause when the Mac is critically hot or the battery is under the level set")
    func pausing() async throws {
        let rig = try Rig(brains: ["smollm2-360m"])
        await rig.start()
        await rig.server.start()
        let question: [String: Any] = ["model": "smollm2-360m", "messages": [["role": "user", "content": "Hello"]]]

        rig.server.powerChanged(.init(thermal: .serious, batteryLevel: 0.9, isPluggedIn: true))
        #expect(rig.server.condition == .ok)
        rig.server.powerChanged(.init(thermal: .critical, batteryLevel: 0.9, isPluggedIn: true))
        #expect(rig.server.condition == .thermal)
        #expect(rig.server.condition.macSentence?.contains("Mac") == true)
        while await rig.server.server.currentCondition() != .thermal { try await Task.sleep(for: .milliseconds(5)) }
        let refused = try await rig.ask("v1/chat/completions", question)
        #expect(refused.status == 503)
        #expect(refused.text.contains("This Mac"))

        rig.server.powerChanged(.init(thermal: .nominal, batteryLevel: 0.05, isPluggedIn: false))
        await rig.server.change { $0.pauseBelowBatteryLevel = 0.2 }
        #expect(rig.server.condition == .battery)
        rig.server.powerChanged(.init(thermal: .nominal, batteryLevel: 0.05, isPluggedIn: true))
        #expect(rig.server.condition == .ok)
        await rig.remove()
    }
}
