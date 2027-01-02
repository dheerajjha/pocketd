import Foundation
import Testing
@testable import PocketdKit

/// Asking, the reply as it is written, and what is still there afterwards.
@MainActor
@Suite("Chat")
struct ChatTests {
    private func ready(_ engine: any ServingEngine = EchoEngine(model: nil), brains: [String] = ["smollm2-360m"]) async throws -> Rig {
        let rig = try Rig(brains: brains, engine: engine)
        await rig.start()
        return rig
    }

    private func ask(_ question: String, in rig: Rig) async {
        rig.chat.draft = question
        rig.chat.send()
        await eventually("the reply is finished") { !rig.chat.isReplying }
    }

    @Test("a question gets an answer, and both are there after a restart")
    func roundTrip() async throws {
        let first = try await ready()
        await ask("What is a brain?", in: first)
        #expect(first.chat.messages.map(\.content) == ["What is a brain?", "What is a brain?"])
        #expect(first.chat.messages.map(\.role) == [.user, .assistant])
        #expect(first.chat.draft.isEmpty)
        #expect(first.chat.failure == nil)
        #expect(first.chat.speed(1)?.brain == "SmolLM2 360M")
        #expect(first.brains.residentID == "smollm2-360m")
        first.chat.draft = "A half-typed thou"
        await first.app.finish()

        let second = try Rig(after: first)
        await second.start()
        #expect(second.chat.messages.map(\.content) == ["What is a brain?", "What is a brain?"])
        #expect(second.chat.draft == "A half-typed thou")
        #expect(second.chat.summaries.map(\.title) == ["What is a brain?"])
        #expect(second.chat.current.modelID == "smollm2-360m")
        await second.remove()
    }

    @Test("the brain is told the instructions and the date, and gets the whole conversation")
    func prompt() async throws {
        let engine = ScriptedEngine(["Two."])
        let rig = try await ready(engine)
        rig.chat.instructions = "Answer in one word."
        await ask("One?", in: rig)
        await ask("And then?", in: rig)
        let last = try #require(await engine.asked.last)
        #expect(last.origin == .onDeviceChat)
        #expect(last.modelID == "smollm2-360m")
        #expect(last.options.maxTokens == rig.server.configuration.maxContextTokens)
        #expect(last.messages.first?.role == .system)
        #expect(last.messages.first?.content.contains("Answer in one word.") == true)
        #expect(last.messages.filter { $0.role != .system }.map(\.content).suffix(3) == ["One?", "Two.", "And then?"])
        #expect(await engine.loads == 1)

        let again = try Rig(after: rig)
        #expect(again.chat.instructions == "Answer in one word.")
        await rig.remove()
    }

    @Test("Return on nothing does nothing")
    func empty() async throws {
        let rig = try await ready()
        rig.chat.draft = "  \n "
        #expect(!rig.chat.canSend)
        rig.chat.send()
        #expect(rig.chat.isBlank)
        await rig.remove()
    }

    // MARK: Stopping

    @Test("stopping keeps what was written and says it was stopped")
    func stop() async throws {
        let engine = ScriptedEngine(Array(repeating: "word ", count: 400), pause: .milliseconds(10))
        let rig = try await ready(engine)
        rig.chat.draft = "Go on for ever"
        rig.chat.send()
        await eventually("it is being written") { (rig.chat.reply?.text.count ?? 0) > 20 }
        rig.chat.stop()
        #expect(!rig.chat.isReplying)
        let answer = try #require(rig.chat.messages.last)
        #expect(answer.role == .assistant)
        #expect(ReplyMarker.isMarkedStopped(answer.content))
        #expect(ReplyMarker.strippingStopped(answer.content).hasPrefix("word word"))
        try await Task.sleep(for: .milliseconds(80))
        #expect(rig.chat.messages.last == answer, "a late word landed on a stopped reply")
        await rig.remove()
    }

    @Test("a reply that was being written when Pocketd died reads as stopped")
    func interrupted() async throws {
        let engine = ScriptedEngine(Array(repeating: "word ", count: 400), pause: .milliseconds(10))
        let first = try await ready(engine)
        first.chat.draft = "Go on for ever"
        first.chat.send()
        await eventually("it is being written") { (first.chat.reply?.text.count ?? 0) > 20 }
        // No chance to tidy up: only what is already on disk counts.
        try await Task.sleep(for: .milliseconds(100))
        let second = try Rig(after: first)
        await second.start()
        #expect(second.chat.messages.first?.content == "Go on for ever")
        #expect(second.chat.messages.last.map { $0.role == .user || ReplyMarker.isMarkedStopped($0.content) } == true)
        first.chat.stop()
        await second.remove()
    }

    @Test("choosing another brain stops the reply the first one was writing")
    func switchBrain() async throws {
        let engine = ScriptedEngine(Array(repeating: "word ", count: 400), pause: .milliseconds(10))
        let rig = try await ready(engine, brains: ["qwen3-1.7b", "smollm2-360m"])
        rig.brains.use(.downloaded(id: "smollm2-360m"))
        rig.chat.draft = "Go on"
        rig.chat.send()
        await eventually("it is being written") { (rig.chat.reply?.text.count ?? 0) > 5 }
        rig.brains.use(.downloaded(id: "qwen3-1.7b"))
        #expect(!rig.chat.isReplying)
        await rig.remove()
    }

    // MARK: More than one conversation

    @Test("a reply goes to the conversation it was asked in, whatever is on screen")
    func elsewhere() async throws {
        let engine = ScriptedEngine(["One ", "two ", "three."], pause: .milliseconds(40))
        let rig = try await ready(engine)
        rig.chat.draft = "Count"
        rig.chat.send()
        let asked = rig.chat.currentID
        rig.chat.startNew()
        rig.chat.draft = "Something else"
        #expect(rig.chat.isReplying)
        #expect(!rig.chat.isReplyingHere)
        await eventually("the reply is finished") { !rig.chat.isReplying }
        #expect(rig.chat.messages.isEmpty)
        #expect(rig.chat.draft == "Something else")
        #expect(rig.chat.conversation(asked)?.messages.last?.content == "One two three.")
        rig.chat.open(asked)
        #expect(rig.chat.messages.last?.content == "One two three.")
        #expect(rig.chat.draft.isEmpty)
        await rig.remove()
    }

    @Test("a blank chat isn't kept, and one with only a draft is")
    func blanks() async throws {
        let rig = try await ready()
        rig.chat.startNew()
        rig.chat.startNew()
        #expect(rig.chat.summaries.isEmpty)
        rig.chat.draft = "Later"
        rig.chat.startNew()
        #expect(rig.chat.summaries.map(\.hasDraft) == [true])
        #expect(rig.chat.draft.isEmpty)
        await rig.remove()
    }

    @Test("finds a chat by its title or by what was said in it")
    func search() async throws {
        let rig = try await ready()
        await ask("Pack for Hampi", in: rig)
        rig.chat.rename(rig.chat.currentID, to: "Holiday")
        rig.chat.startNew()
        await ask("Explain errno 48", in: rig)
        #expect(rig.chat.matches("HAMPI").map(\.title) == ["Holiday"])
        #expect(rig.chat.matches("holi").map(\.title) == ["Holiday"])
        #expect(rig.chat.matches("nothing like it").isEmpty)
        #expect(rig.chat.matches(" ").count == 2)
        await rig.remove()
    }

    @Test("a deleted chat stays deleted")
    func delete() async throws {
        let first = try await ready()
        await ask("One", in: first)
        let gone = first.chat.currentID
        first.chat.startNew()
        await ask("Two", in: first)
        await first.chat.delete(gone)
        #expect(first.chat.summaries.map(\.title) == ["Two"])
        let second = try Rig(after: first)
        await second.start()
        #expect(second.chat.summaries.map(\.title) == ["Two"])
        await second.chat.deleteAll()
        let third = try Rig(after: second)
        await third.start()
        #expect(third.chat.summaries.isEmpty)
        #expect(third.chat.isBlank)
        await third.remove()
    }

    // MARK: Before there is a brain

    @Test("a question asked while the brain is downloading goes the moment it is here")
    func waiting() async throws {
        let weights = Data(repeating: 3, count: 2_000_000)
        let web = try await LocalWeb { _ in LocalWeb.Response(body: weights, isSlow: true) }
        let rig = try await ready(brains: [])
        rig.brains.download(ModelRecord(
            id: "tiny", displayName: "Tiny", repoID: "someone/tiny", filename: "tiny.gguf", parameters: "0B", quantization: "Q8_0",
            sizeBytes: Int64(weights.count), contextLength: 2048, license: "MIT", sourceURL: web.url.appendingPathComponent("tiny.gguf")
        ))
        rig.chat.draft = "Are you there?"
        rig.chat.send()
        #expect(rig.chat.isBlank)
        #expect(rig.chat.waitingID == rig.chat.currentID)
        #expect(rig.chat.draft == "Are you there?")
        await eventually("it was asked and answered") { rig.chat.messages.count == 2 && !rig.chat.isReplying }
        #expect(rig.chat.messages.map(\.content) == ["Are you there?", "Are you there?"])
        #expect(rig.chat.waitingID == nil)
        web.stop()
        await rig.remove()
    }

    @Test("a question that was waiting doesn't go if it was called off")
    func calledOff() async throws {
        let rig = try await ready(brains: [])
        rig.chat.draft = "Are you there?"
        rig.chat.send()
        rig.chat.stopWaiting()
        rig.brains.stage(installed: [try #require(ModelCatalog.model(withID: "smollm2-360m"))])
        rig.chat.sendWaiting()
        #expect(rig.chat.isBlank)
        #expect(rig.chat.draft == "Are you there?")
        await rig.remove()
    }

    // MARK: Things that go wrong

    @Test("a conversation that got too long keeps the question and offers a new chat")
    func tooLong() async throws {
        let rig = try await ready(ScriptedEngine(failures: [InferenceError.contextExhausted]))
        await ask("A very long question", in: rig)
        #expect(rig.chat.messages.map(\.content) == ["A very long question"])
        #expect(rig.chat.failure?.remedy == .newChat)
        rig.chat.askAgain()
        await eventually("the reply is finished") { !rig.chat.isReplying }
        #expect(rig.chat.failure == nil)
        #expect(rig.chat.messages.map(\.content) == ["A very long question", "Fine."])
        await rig.remove()
    }

    @Test("an engine's own words are never shown")
    func plainFailure() async throws {
        let rig = try await ready(ScriptedEngine(failures: [InferenceError.backend("ggml_metal: secret prompt text")]))
        await ask("Hello", in: rig)
        #expect(rig.chat.failure == ReplyFailure(sentence: "That one didn't work.", remedy: .tryAgain))
        await rig.remove()
    }

    @Test("when another app has just swapped the brain in memory, the question is put again")
    func swapped() async throws {
        let engine = ScriptedEngine(failures: [InferenceError.modelMismatch(requested: "smollm2-360m", loaded: "qwen3-1.7b")])
        let rig = try await ready(engine)
        await ask("Hello", in: rig)
        #expect(rig.chat.failure == nil)
        #expect(rig.chat.messages.last?.content == "Fine.")
        await rig.remove()
    }

    @Test("an answer with nothing in it isn't kept as a blank")
    func nothing() async throws {
        let rig = try await ready(ScriptedEngine([" ", "\n"]))
        await ask("Hello", in: rig)
        #expect(rig.chat.messages.map(\.content) == ["Hello"])
        #expect(rig.chat.failure?.remedy == .tryAgain)
        await rig.remove()
    }

    @Test("asking again replaces the last answer and keeps what is being typed")
    func again() async throws {
        let engine = ScriptedEngine(["Fine."])
        let rig = try await ready(engine)
        await ask("First", in: rig)
        await ask("Second", in: rig)
        rig.chat.draft = "Third, half ty"
        rig.chat.askAgain()
        #expect(rig.chat.draft == "Third, half ty")
        await eventually("the reply is finished") { !rig.chat.isReplying }
        #expect(rig.chat.messages.map(\.content) == ["First", "Fine.", "Second", "Fine."])
        #expect(await engine.asked.count == 3)
        await rig.remove()
    }

    // MARK: What a Mac can't see

    @Test("a question about the person's own day is answered by nobody until they say so")
    func dayQuestion() async throws {
        let rig = try await ready()
        rig.chat.draft = "What's on my calendar tomorrow?"
        rig.chat.send()
        #expect(rig.chat.dayQuestion == .calendar)
        #expect(rig.chat.isBlank)
        rig.chat.draft = "What's a calendar?"
        #expect(rig.chat.dayQuestion == nil)
        rig.chat.draft = "What's on my calendar tomorrow?"
        rig.chat.send()
        rig.chat.send(anyway: true)
        await eventually("the reply is finished") { !rig.chat.isReplying }
        #expect(rig.chat.messages.count == 2)
        await rig.remove()
    }

    @Test("ordinary questions are not mistaken for ones about the person", arguments: [
        "Make this shorter and keep the meaning:\n\nThe meeting is at three.", "Explain errno 48", "Write a calendar app in Swift",
        "What does a health check endpoint return?", "Give me three names for a bakery"
    ])
    func ordinary(question: String) { #expect(ChatModel.DayQuestion.asked(in: question) == nil) }

    // MARK: Pictures and ratings

    @Test("pictures go with the question, four at most")
    func pictures() async throws {
        let engine = ScriptedEngine(["A dog."])
        let rig = try await ready(engine, brains: ["smolvlm-500m"])
        #expect(rig.brains.seesPictures)
        for number in 0..<6 { rig.chat.attach(Data([UInt8(number)])) }
        #expect(rig.chat.pictures.count == ChatModel.mostPictures)
        rig.chat.removePicture(at: 0)
        #expect(rig.chat.canSend)
        await ask("What is it?", in: rig)
        #expect(await engine.asked.last?.messages.last?.images == [Data([1]), Data([2]), Data([3])])
        #expect(rig.chat.pictures.isEmpty)
        await rig.remove()
    }

    @Test("an answer is rated once")
    func rating() async throws {
        let rig = try await ready()
        await ask("Hello", in: rig)
        rig.chat.rate(1, good: true)
        rig.chat.rate(1, good: false)
        #expect(rig.chat.rating(1) == true)
        #expect(rig.analytics.events.filter { if case .answerFeedback = $0 { true } else { false } } == [.answerFeedback(positive: true)])
        await rig.remove()
    }
}
