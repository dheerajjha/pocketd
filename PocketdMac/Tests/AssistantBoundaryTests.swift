import Foundation
import Testing
@testable import PocketdKit

/// A stand-in for the signed system service. No Apple account or network traffic.
private actor TestAssistant: PersonalEngine {
    nonisolated let backendName = "fixture"
    var status: AppleCloudStatus = .available
    private var loaded: ModelRecord?
    private let answer = EchoEngine(model: nil)
    var toolGate: ToolGate.Decision { .declaredCapable }
    private(set) var requests = [GenerationRequest]()
    private(set) var selected: BrainChoice?

    func report(_ new: AppleCloudStatus) { status = new }
    func checkCloud() -> AppleCloudStatus { status }
    func use(_ choice: BrainChoice?) { selected = choice }
    func connect(calendar: Bool, reminders: Bool) {}
    func loadedModel() -> ModelRecord? { loaded }
    func load(model: ModelRecord) async throws {
        loaded = model
        try await answer.load(model: model)
    }
    func unload() async { loaded = nil; await answer.unload() }
    func generate(_ request: GenerationRequest) async throws -> AsyncThrowingStream<GenerationEvent, any Error> {
        requests.append(request)
        try BrainChoice.validateCloudRoute(request, selected: selected)
        return try await answer.generate(request)
    }
    func generateWithoutTools(_ request: GenerationRequest) async throws -> AsyncThrowingStream<GenerationEvent, any Error> {
        try await generate(request)
    }
}

@MainActor @Suite("Local defaults and personal tools") struct AssistantBoundaryTests {
    @Test("availability cannot select a cloud brain; a changed quota blocks dispatch and dictation")
    func quota() async throws {
        let rig = try Rig(brains: ["smollm2-360m"])
        let service = TestAssistant()
        rig.brains.assistant = service
        await rig.start()
        #expect(rig.brains.effective == .downloaded(id: "smollm2-360m"))
        #expect(await service.requests.isEmpty)
        rig.brains.use(.privateCloudCompute)
        #expect(rig.brains.dictationTarget == .review)
        _ = try await rig.brains.prepare(.privateCloudCompute)
        #expect(rig.brains.dictationTarget == .explicitCloud(modelID: ModelRecord.privateCloudComputeID, selection: rig.brains.selection))
        await service.report(.limitReached(reset: nil))
        await #expect(throws: InferenceError.noModelLoaded) { _ = try await rig.brains.prepare(.privateCloudCompute) }
        #expect(rig.brains.dictationTarget == .review)
        rig.chat.draft = "Keep this local"
        rig.chat.send()
        #expect(rig.chat.draft == "Keep this local")
        #expect(rig.chat.waitingID == nil)
        await service.report(.available)
        await rig.brains.refreshBuiltIn()
        #expect(await service.requests.isEmpty)
        #expect(rig.brains.served().map(\.id) == ["smollm2-360m"])
        await rig.remove()
    }

    @Test("an explicitly selected Apple provider never receives the server's requests")
    func localOnly() async throws {
        let rig = try Rig(brains: ["smollm2-360m"])
        let service = TestAssistant()
        rig.brains.assistant = service
        await rig.start()
        rig.brains.use(.privateCloudCompute)
        await rig.server.start()
        let result = try await rig.ask("api/chat", ["model": "smollm2-360m", "messages": [["role":"user", "content":"Hello"]], "stream":false])
        #expect(result.status == 200)
        let declined = try await rig.ask("v1/chat/completions", ["model": ModelRecord.privateCloudComputeID, "messages": [["role":"user", "content":"Hello"]]])
        #expect(declined.status == 404)
        #expect(await service.requests.isEmpty)
        await rig.remove()
    }

    @Test("a localised question carries both the words asked and their routing meaning")
    func language() async throws {
        let engine = ScriptedEngine()
        let rig = try Rig(brains: ["qwen3-1.7b"], engine: engine)
        await rig.start()
        await AppLanguage.$pretend.withValue("es") {
            rig.chat.draft = "¿Qué tengo mañana?"
            rig.chat.send(anyway: true)
            await eventually("answered") { !rig.chat.isReplying }
        }
        let question = try #require(await engine.asked.first?.messages.last)
        #expect(question.content == "¿Qué tengo mañana?")
        #expect(question.english?.lowercased().contains("tomorrow") == true)
        await rig.remove()
    }

    @Test("retrying a reply cannot gain authority from a previous message")
    func noRepeatedAuthority() async throws {
        let engine = ScriptedEngine()
        let rig = try Rig(brains: ["qwen3-1.7b"], engine: engine)
        await rig.start()
        rig.chat.draft = "Name a planet"
        rig.chat.send()
        await eventually("first response") { !rig.chat.isReplying }
        #expect(await engine.asked.first?.modelWriteTurn != nil)
        rig.chat.askAgain()
        await eventually("regenerated") { !rig.chat.isReplying }
        #expect(await engine.asked.last?.modelWriteTurn == nil)
        rig.chat.draft = "Remind me to send the letter tomorrow at 9am"
        rig.chat.send(anyway: true)
        await eventually("change request finished") { !rig.chat.isReplying }
        #expect(!rig.chat.canRepeat)
        await rig.remove()
    }
}
