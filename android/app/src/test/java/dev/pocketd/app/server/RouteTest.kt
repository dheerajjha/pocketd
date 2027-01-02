package dev.pocketd.app.server

import dev.pocketd.app.domain.brain.DownloadProgress
import dev.pocketd.app.domain.brain.HubSearch
import dev.pocketd.app.domain.brain.ModelCatalog
import dev.pocketd.app.domain.brain.ModelRecord
import dev.pocketd.app.domain.brain.Support
import dev.pocketd.app.domain.inference.EchoEngine
import dev.pocketd.app.domain.inference.FinishReason
import dev.pocketd.app.domain.inference.GenerationEvent
import dev.pocketd.app.domain.inference.Role
import dev.pocketd.app.domain.inference.TokenUsage
import dev.pocketd.app.domain.inference.ToolCall
import dev.pocketd.app.domain.server.RequestLogEntry
import dev.pocketd.app.domain.server.ServeCondition
import dev.pocketd.app.domain.server.WireJson
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.concurrent.thread

/** The iPhone app's route tests, over real HTTP. */
class OpenAIRouteTest {
    @Test fun listsInstalledModels() = TestServer().use { s ->
        val reply = s.send("GET", "/v1/models")
        assertEquals(200, reply.status)
        assertEquals("list", reply.json.text("object"))
        assertEquals("echo", reply.json.text("data", 0, "id"))
        assertEquals("model", reply.json.text("data", 0, "object"))
        assertEquals("completion", reply.json.text("data", 0, "capabilities", 0))
    }

    @Test fun rejectsAMissingKeyAndAWrongOne() = TestServer().use { s ->
        val missing = s.send("GET", "/v1/models", key = null)
        assertEquals(401, missing.status)
        assertEquals("invalid_request_error", missing.json.text("error", "type"))
        assertEquals(401, s.send("GET", "/v1/models", key = "pk-wrong").status)
        assertEquals("a refused request is the one somebody most wants to see", 401, s.server.log.entries.value.first().status)
    }

    @Test fun acceptsTheKeyInEitherHeader() = TestServer().use { s ->
        assertEquals(200, s.send("GET", "/v1/models", key = null, headers = mapOf("X-API-Key" to s.key)).status)
    }

    @Test fun servesAnyoneWhenTheKeyIsOff() = TestServer(TestServer.configuration(auth = false)).use { s ->
        assertEquals(200, s.send("GET", "/v1/models", key = null).status)
    }

    @Test fun completesAChat() = TestServer().use { s ->
        val reply = s.send("POST", "/v1/chat/completions", chat("hello world", stream = false))
        assertEquals(200, reply.status)
        assertEquals("chat.completion", reply.json.text("object"))
        assertEquals("echo", reply.json.text("model"))
        assertEquals("hello world", reply.json.text("choices", 0, "message", "content"))
        assertEquals("stop", reply.json.text("choices", 0, "finish_reason"))
        val usage = reply.json["usage"]!!
        assertEquals(usage.text("total_tokens")!!.toInt(), usage.text("prompt_tokens")!!.toInt() + usage.text("completion_tokens")!!.toInt())
        assertTrue(reply.json.text("system_fingerprint")!!.startsWith("pocketd-"))
    }

    @Test fun streamsServerSentEvents() = TestServer().use { s ->
        val lines = s.lines("/v1/chat/completions", chat("streaming works", stream = true))
        assertEquals("data: [DONE]", lines.last { it.isNotEmpty() })
        val chunks = s.events("/v1/chat/completions", chat("streaming works", stream = true))
        assertTrue("one chunk means the body was buffered", chunks.size > 1)
        assertEquals("assistant", chunks.first().text("choices", 0, "delta", "role"))
        assertEquals("stop", chunks.last().text("choices", 0, "finish_reason"))
        assertEquals("streaming works", chunks.mapNotNull { it.text("choices", 0, "delta", "content") }.joinToString(""))
        assertTrue("nobody asked for usage", chunks.all { it["usage"] == null && it["choices"]!!.jsonArray.isNotEmpty() })
    }

    @Test fun addsAUsageChunkWithEmptyChoicesWhenAsked() = TestServer().use { s ->
        val chunks = s.events("/v1/chat/completions", chat("count me", stream = true, extra = ""","stream_options":{"include_usage":true}"""))
        assertTrue(chunks.last()["choices"]!!.jsonArray.isEmpty())
        assertTrue(chunks.last().text("usage", "total_tokens")!!.toInt() > 0)
        assertTrue(chunks.dropLast(1).all { it["usage"] == null })
    }

    @Test fun capsMaxTokensAtTheContextLimit() = TestServer(TestServer.configuration(context = 64)).use { s ->
        val prompt = "z".repeat(100)
        val reply = s.send("POST", "/v1/chat/completions", chat(prompt, stream = false, extra = ""","max_tokens":10000"""))
        assertEquals(200, reply.status)
        assertEquals(prompt.take(64), reply.json.text("choices", 0, "message", "content"))
        assertEquals("length", reply.json.text("choices", 0, "finish_reason"))
    }

    @Test fun answers404ForAModelThatIsNotHere() = TestServer().use { s ->
        val reply = s.send("POST", "/v1/chat/completions", chat("hi", stream = false, model = "not-installed"))
        assertEquals(404, reply.status)
        assertEquals("model_not_found", reply.json.text("error", "type"))
    }

    @Test fun adaptsTheOldCompletionsEndpoint() = TestServer().use { s ->
        val reply = s.send("POST", "/v1/completions", """{"model":"echo","prompt":"legacy path","stream":false}""")
        assertEquals("legacy path", reply.json.text("choices", 0, "message", "content"))
    }

    @Test fun survivesAMalformedBody() = TestServer().use { s ->
        assertEquals(400, s.send("POST", "/v1/chat/completions", "{ not json").status)
        assertEquals(200, s.send("GET", "/v1/models").status)
    }

    @Test fun retrievesOneModel() = TestServer().use { s ->
        assertEquals("echo", s.send("GET", "/v1/models/echo").json.text("id"))
        assertEquals(404, s.send("GET", "/v1/models/nope").status)
    }

    /** LiteRT-LM applies these two, where the iPhone's engine has to refuse them. `min_p` it has no way to apply. */
    @Test fun appliesPenaltiesAndRefusesWhatItCannotDo() {
        val engine = EchoEngine()
        TestServer(engine = engine).use { s ->
            assertEquals(200, s.send("POST", "/v1/chat/completions", chat("hi", extra = ""","frequency_penalty":0.5,"presence_penalty":0.25,"top_k":7""")).status)
            assertEquals(0.5, engine.lastSampling!!.frequencyPenalty, 0.0)
            assertEquals(0.25, engine.lastSampling!!.presencePenalty, 0.0)
            assertEquals(7, engine.lastSampling!!.topK)
            assertEquals("a field left out keeps the server's setting", 0.95, engine.lastSampling!!.topP, 0.0)
            val refused = s.send("POST", "/v1/chat/completions", chat("hi", extra = ""","min_p":0.1"""))
            assertEquals(400, refused.status)
            assertEquals("unsupported_parameter", refused.json.text("error", "type"))
            assertTrue("min_p" in refused.json.text("error", "message")!!)
            assertEquals("zero asks for nothing", 200, s.send("POST", "/v1/chat/completions", chat("hi", extra = ""","min_p":0""")).status)
            assertEquals(400, s.send("POST", "/api/chat", chat("hi", extra = ""","options":{"min_p":0.1}""")).status)
        }
    }

    @Test fun passesAClientsToolsToABrainThatCanCallThem() {
        val brain = ModelRecord.echo.copy(toolSupport = Support.YES)
        val call = ToolCall("call_1", "get_weather", """{"city":"Paris"}""")
        val script = listOf(GenerationEvent.CallsTools(listOf(call)), GenerationEvent.Finished(FinishReason.TOOL_CALLS, TokenUsage(9, 4)))
        val tools = ""","tools":[{"type":"function","function":{"name":"get_weather","description":"Weather","parameters":{"type":"object","properties":{"city":{"type":"string"}}}}}]"""
        val engine = EchoEngine(model = brain, scripted = script)
        TestServer(engine = engine, models = listOf(brain)).use { s ->
            val whole = s.send("POST", "/v1/chat/completions", chat("weather?", stream = false, extra = tools)).json
            assertEquals("get_weather", engine.lastRequest!!.tools.single().name)
            assertEquals("tool_calls", whole.text("choices", 0, "finish_reason"))
            assertEquals("get_weather", whole.text("choices", 0, "message", "tool_calls", 0, "function", "name"))
            assertEquals("OpenAI's arguments are text", """{"city":"Paris"}""", whole.text("choices", 0, "message", "tool_calls", 0, "function", "arguments"))
            val chunks = s.events("/v1/chat/completions", chat("weather?", stream = true, extra = tools))
            assertEquals("0", chunks[1].text("choices", 0, "delta", "tool_calls", 0, "index"))
            val ollama = s.send("POST", "/api/chat", chat("weather?", stream = false, extra = tools)).json
            assertEquals("Ollama's are an object", "Paris", ollama.text("message", "tool_calls", 0, "function", "arguments", "city"))
        }
    }

    @Test fun carriesAToolsAnswerBackToTheBrain() {
        val engine = EchoEngine()
        TestServer(engine = engine).use { s ->
            val body = """{"model":"echo","messages":[{"role":"user","content":"weather?"},{"role":"assistant","content":null,"tool_calls":[{"id":"c1","type":"function","function":{"name":"get_weather","arguments":"{\"city\":\"Paris\"}"}}]},{"role":"tool","tool_call_id":"c1","content":"21C"}]}"""
            assertEquals(200, s.send("POST", "/v1/chat/completions", body).status)
            val seen = engine.lastRequest!!.messages
            assertEquals("""{"city":"Paris"}""", seen[1].toolCalls.single().argumentsJson)
            assertEquals(Role.TOOL, seen[2].role)
            assertEquals("get_weather", seen[2].toolName)
        }
    }

    @Test fun ignoresToolsForABrainThatCannotCallThem() {
        val engine = EchoEngine()
        TestServer(engine = engine).use { s ->
            val tools = ""","tools":[{"type":"function","function":{"name":"x"}}]"""
            assertEquals("hi", s.send("POST", "/v1/chat/completions", chat("hi", extra = tools)).json.text("choices", 0, "message", "content"))
            assertTrue(engine.lastRequest!!.tools.isEmpty())
        }
    }

    @Test fun keepsAModelsWorkingApartFromItsAnswer() {
        val script = listOf(GenerationEvent.Thinking("hm"), GenerationEvent.Token("4"), GenerationEvent.Finished(FinishReason.STOP, TokenUsage(3, 2)))
        TestServer(engine = EchoEngine(scripted = script)).use { s ->
            val whole = s.send("POST", "/v1/chat/completions", chat("2+2", stream = false)).json
            assertEquals("4", whole.text("choices", 0, "message", "content"))
            assertEquals("hm", whole.text("choices", 0, "message", "reasoning_content"))
            assertEquals("hm", s.send("POST", "/api/chat", chat("2+2", stream = false)).json.text("message", "thinking"))
        }
    }
}

class OllamaRouteTest {
    @Test fun answersTheProbeEveryOllamaClientSendsFirst() = TestServer().use { s ->
        assertEquals("Ollama is running", s.send("GET", "/", key = null).text)
        assertEquals("clients that probe with HEAD read a 404 as no server", 200, s.send("HEAD", "/", key = null).status)
        for (path in listOf("/api/version", "/api/tags")) assertEquals(200, s.send("HEAD", path).status)
    }

    @Test fun listsTags() = TestServer().use { s ->
        val tag = s.send("GET", "/api/tags").json["models", 0]!!
        assertEquals("echo", tag.text("name"))
        assertEquals("litertlm", tag.text("details", "format"))
        assertNotNull("strict clients require these even when they are empty", tag["details", "parent_model"])
        assertNotNull(tag["details", "families"])
        assertNotNull(tag["capabilities"])
    }

    @Test fun reportsAVersionClientsCanParse() = TestServer().use { s ->
        assertEquals(3, s.send("GET", "/api/version", key = null).json.text("version")!!.split('.').size)
    }

    @Test fun streamsJsonLinesAndNotEvents() = TestServer().use { s ->
        val lines = s.lines("/api/chat", chat("ndjson please", stream = true)).filter { it.isNotEmpty() }
        assertTrue(lines.none { it.startsWith("data: ") })
        val replies = lines.map { WireJson.parseToJsonElement(it).jsonObject }
        assertTrue(replies.dropLast(1).all { it.text("done") == "false" })
        assertEquals("true", replies.last().text("done"))
        assertEquals("stop", replies.last().text("done_reason"))
        assertEquals("ndjson please", replies.joinToString("") { it.text("message", "content")!! })
    }

    @Test fun streamsByDefault() = TestServer().use { s ->
        assertTrue(s.lines("/api/chat", chat("default")).count { it.isNotEmpty() } > 1)
    }

    @Test fun answersInOnePieceWhenStreamingIsOff() = TestServer().use { s ->
        val reply = s.send("POST", "/api/generate", """{"model":"echo","prompt":"one shot","stream":false}""").json
        assertEquals("one shot", reply.text("response"))
        assertEquals("true", reply.text("done"))
        assertTrue("durations are nanoseconds", reply.text("total_duration")!!.toLong() > 0)
    }

    @Test fun readsMinusOneAsUnlimited() = TestServer().use { s ->
        val reply = s.send("POST", "/api/generate", """{"model":"echo","prompt":"full length please","stream":false,"options":{"num_predict":-1}}""").json
        assertEquals("full length please", reply.text("response"))
    }

    @Test fun reportsErrorsInTheFlatShape() = TestServer().use { s ->
        val reply = s.send("POST", "/api/chat", chat("hi", stream = false, model = "missing"))
        assertEquals(404, reply.status)
        assertNotNull(reply.json.text("error"))
        assertEquals(404, s.send("GET", "/v1/nope").also { assertNotNull(it.json.text("error", "message")) }.status)
        assertEquals(404, s.send("GET", "/api/nope").also { assertNotNull(it.json.text("error")) }.status)
    }

    @Test fun reportsWhatIsInMemory() = TestServer().use { s ->
        val running = s.send("GET", "/api/ps").json
        assertEquals("echo", running.text("models", 0, "model"))
        assertTrue(running.text("models", 0, "context_length")!!.toInt() > 0)
    }

    @Test fun acceptsAModelNameWithOllamasTag() = TestServer().use { s ->
        assertEquals(200, s.send("POST", "/api/chat", chat("hi", stream = false, model = "echo:latest")).status)
    }

    @Test fun refusesEmbeddingsWith501() = TestServer().use { s ->
        for (path in listOf("/v1/embeddings", "/api/embed", "/api/embeddings")) assertEquals(501, s.send("POST", path, "{}").status)
    }
}

class ServerBehaviourTest {
    @Test fun reportsHealthWithoutAKey() = TestServer().use { s ->
        val health = s.send("GET", "/health", key = null).json
        assertEquals("ok", health.text("status"))
        assertEquals("echo", health.text("backend"))
        assertEquals("echo", health.text("model"))
    }

    @Test fun refusesASecondAnswerAtOnce() {
        TestServer(engine = EchoEngine(chunkSize = 1, delayMillis = 120)).use { s ->
            var first = 0
            val running = thread { first = s.send("POST", "/v1/chat/completions", chat("abcdefghijkl", stream = false)).status }
            assertTrue(TestServer.waitUntil(10) { s.server.activeRequests == 1 })
            val second = s.send("POST", "/v1/chat/completions", chat("hi"))
            assertEquals(503, second.status)
            assertEquals("2", second.headers["retry-after"])
            running.join()
            assertEquals(200, first)
            assertEquals(200, s.send("POST", "/v1/chat/completions", chat("a")).status)
        }
    }

    @Test fun hangingUpStopsTheAnswerAndFreesThePhone() {
        for ((path, streams) in listOf("/v1/chat/completions" to true, "/api/chat" to true, "/v1/chat/completions" to false)) {
            val engine = EchoEngine(chunkSize = 1, delayMillis = 40)
            TestServer(engine = engine).use { s ->
                val call = TestServer.client.newCall(
                    okhttp3.Request.Builder().url(s.base + path).header("Authorization", "Bearer ${s.key}")
                        .post(okhttp3.RequestBody.create(null, chat("x".repeat(300), stream = streams))).build(),
                )
                val reader = thread { runCatching { call.execute().use { r -> val source = r.body.source(); while (true) source.readUtf8Line() ?: break } } }
                assertTrue(TestServer.waitUntil { engine.activeStreams == 1 })
                Thread.sleep(200)
                call.cancel()
                reader.join()
                assertTrue("the engine kept going for a client that had left", TestServer.waitUntil { engine.activeStreams == 0 })
                assertTrue("the slot stayed taken", TestServer.waitUntil { s.server.activeRequests == 0 })
                assertTrue(TestServer.waitUntil { s.server.log.entries.value.any { it.path == path && it.status == RequestLogEntry.CLIENT_CLOSED && !it.generationCompleted } })
                assertEquals(200, s.send("POST", "/v1/chat/completions", chat("y")).status)
            }
        }
    }

    @Test fun logsWithTimingAndCounts() = TestServer().use { s ->
        s.send("POST", "/v1/chat/completions", chat("logged for the record", stream = false))
        val entry = s.server.log.entries.value.first()
        assertEquals("/v1/chat/completions", entry.path)
        assertEquals(200, entry.status)
        assertEquals("echo", entry.model)
        assertTrue(entry.seconds!! > 0 && entry.generationCompleted)
        s.lines("/api/chat", chat("whole", stream = true))
        assertTrue(TestServer.waitUntil { s.server.log.entries.value.first { it.path == "/api/chat" }.status == 200 })
    }

    @Test fun logsTheSocketAndNotAHeaderTheCallerChose() = TestServer().use { s ->
        s.send("POST", "/v1/chat/completions", chat("hi"), headers = mapOf("X-Forwarded-For" to "10.9.9.9"))
        assertEquals("127.0.0.1", s.server.log.entries.value.first().clientAddress)
        s.server.pairing.open()
        s.send("POST", "/pair", """{"code":"x"}""", key = null, headers = mapOf("X-Forwarded-For" to "10.9.9.9"))
        assertEquals("127.0.0.1", s.server.pairing.state.value.lastFailureAddress)
    }

    @Test fun answersACorsPreflight() = TestServer().use { s ->
        val reply = s.send("OPTIONS", "/v1/chat/completions", key = null, headers = mapOf("Origin" to "https://example.com"))
        assertEquals(204, reply.status)
        assertEquals("*", reply.headers["access-control-allow-origin"])
        assertEquals("a browser can't read an error without this", "*", s.send("GET", "/v1/models", key = null).headers["access-control-allow-origin"])
    }

    @Test fun appliesANewKeyWithoutRestartingAndANewPortWithOne() = TestServer().use { s ->
        val before = (s.server.state.value as ServerState.Running).port
        runBlocking { s.server.apply(s.server.configuration.copy(apiKey = "pk-new")) }
        assertEquals(before, (s.server.state.value as ServerState.Running).port)
        assertEquals(401, s.send("GET", "/v1/models").status)
        assertEquals(200, s.send("GET", "/v1/models", key = "pk-new").status)
        runBlocking { s.server.stop() }
        assertEquals(ServerState.Stopped, s.server.state.value)
        runBlocking { s.server.start() }
        assertTrue(s.server.state.value is ServerState.Running)
    }

    @Test fun saysWhenThePortIsTaken() = TestServer().use { s ->
        val taken = (s.server.state.value as ServerState.Running).port
        val other = InferenceServer(TestServer.configuration().copy(port = taken), EchoEngine(), "1.0.0") { emptyList() }
        assertTrue(runCatching { runBlocking { other.start() } }.isFailure)
        assertEquals(ServerState.Failed(ServerState.Reason.PORT_TAKEN), other.state.value)
    }

    @Test fun sendsThePromptExactlyAsTheClientWroteIt() {
        val engine = EchoEngine()
        TestServer(engine = engine).use { s ->
            s.send("POST", "/v1/chat/completions", """{"model":"echo","messages":[{"role":"system","content":"You are terse."},{"role":"user","content":"hi"}]}""")
            assertEquals(listOf(Role.SYSTEM to "You are terse.", Role.USER to "hi"), engine.lastRequest!!.messages.map { it.role to it.content })
            s.send("POST", "/api/chat", chat("hi", stream = false))
            assertTrue("no turn is invented on the caller's behalf", engine.lastRequest!!.messages.none { it.role == Role.SYSTEM })
            assertFalse("a network caller never reaches personal data", engine.lastRequest!!.origin.mayReachPersonalData)
        }
    }

    @Test fun refusesAPromptTooLongForTheWindow() = TestServer(TestServer.configuration(context = 512)).use { s ->
        val reply = s.send("POST", "/v1/chat/completions", chat("word ".repeat(2000)))
        assertEquals(413, reply.status)
        assertEquals("context_length_exceeded", reply.json.text("error", "type"))
        assertEquals("the phone is still answering", 200, s.send("POST", "/v1/chat/completions", chat("hi")).status)
    }

    @Test fun aHotPhoneSaysWhyAndKeepsListening() = TestServer().use { s ->
        s.server.condition = ServeCondition.THERMAL
        val reply = s.send("POST", "/v1/chat/completions", chat("hi"))
        assertEquals(503, reply.status)
        assertEquals("60", reply.headers["retry-after"])
        assertEquals("device_thermal", reply.json.text("error", "type"))
        assertTrue("hot" in reply.json.text("error", "message")!!)
        assertEquals("thermal", s.send("GET", "/health", key = null).json.text("condition"))
        assertEquals(200, s.send("GET", "/v1/models").status)
        s.server.condition = ServeCondition.BATTERY
        val ollama = s.send("POST", "/api/chat", chat("hi"))
        assertEquals("300", ollama.headers["retry-after"])
        assertNotNull(ollama.json.text("error"))
        s.server.condition = ServeCondition.OK
        assertEquals(200, s.send("POST", "/v1/chat/completions", chat("hi")).status)
    }

    @Test fun keepsAConnectionOpenBetweenRequests() = TestServer().use { s ->
        java.net.Socket("127.0.0.1", (s.server.state.value as ServerState.Running).port).use { socket ->
            val reader = socket.getInputStream().bufferedReader()
            repeat(2) {
                socket.getOutputStream().write("GET /health HTTP/1.1\r\nHost: x\r\n\r\n".toByteArray())
                assertEquals("HTTP/1.1 200 OK", reader.readLine())
                val length = generateSequence { reader.readLine().takeIf { it.isNotEmpty() } }.first { it.startsWith("Content-Length") }.substringAfter(": ").toInt()
                while (reader.readLine().isNotEmpty()) Unit
                repeat(length) { reader.read() }
            }
            socket.getOutputStream().write("nonsense\r\n\r\n".toByteArray())
            assertEquals("HTTP/1.1 400 Bad Request", reader.readLine())
        }
    }

    @Test fun readsAChunkedRequestBody() = TestServer().use { s ->
        java.net.Socket("127.0.0.1", (s.server.state.value as ServerState.Running).port).use { socket ->
            val body = chat("in pieces", stream = false)
            val pieces = body.chunked(20).joinToString("") { "${Integer.toHexString(it.length)}\r\n$it\r\n" } + "0\r\n\r\n"
            socket.getOutputStream().write("POST /v1/chat/completions HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer ${s.key}\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n$pieces".toByteArray())
            assertTrue("in pieces" in socket.getInputStream().bufferedReader().readText())
        }
    }
}

class PairingAndPagesTest {
    @Test fun aBrowserGetsThePageAndAClientGetsTheProbe() = TestServer().use { s ->
        val page = s.send("GET", "/", key = null, headers = mapOf("Accept" to "text/html,application/xhtml+xml"))
        assertTrue("<!doctype html>" in page.text && "Pocketd" in page.text && "/v1/chat/completions" in page.text)
        assertFalse("a page never carries the key", s.key in page.text)
        for (accept in listOf("*/*", "application/json")) assertEquals("Ollama is running", s.send("GET", "/", key = null, headers = mapOf("Accept" to accept)).text)
        assertTrue("Pairing code" in s.send("GET", "/setup", key = null).text)
        for (path in listOf("/chat", "/setup")) assertFalse("iPhone" in s.send("GET", path, key = null).text)
    }

    @Test fun theRightCodeReturnsTheKeyOnce() = TestServer().use { s ->
        val code = s.server.pairing.open()
        val paired = s.send("POST", "/pair", """{"code":"$code"}""", key = null)
        assertEquals(200, paired.status)
        assertEquals(s.key, paired.json.text("apiKey"))
        assertTrue(paired.json.text("baseURL")!!.startsWith("http://"))
        assertEquals(4, paired.json["snippets"]!!.jsonArray.size)
        assertEquals("a code that kept working would be a way round the key", 403, s.send("POST", "/pair", """{"code":"$code"}""", key = null).status)
        assertEquals("pairing opens nothing else", 401, s.send("GET", "/v1/models", key = null).status)
    }

    @Test fun aWrongCodeSaysHowManyTriesAreLeftAndNothingElse() = TestServer().use { s ->
        val code = s.server.pairing.open()
        val wrong = s.send("POST", "/pair", """{"code":"${if (code == "111111") "222222" else "111111"}"}""", key = null)
        assertEquals(403, wrong.status)
        assertEquals("pairing_failed", wrong.json.text("error", "type"))
        assertEquals("4", wrong.json.text("attemptsRemaining"))
        assertFalse(s.key in wrong.text)
        assertEquals("a malformed body is not a success", 400, s.send("POST", "/pair", "{}", key = null).status)
    }
}

class BrainRouteTest {
    private val repo = HubSearch.Repository("someone/Small-1B-litert-lm", 10, 1, siblings = listOf(HubSearch.Sibling("small_int4.litertlm")))
    private val source = object : BrainSource {
        var pulled: ModelRecord? = null
        override fun pull(record: ModelRecord): Flow<DownloadProgress> { pulled = record; return flowOf(DownloadProgress(5, 10), DownloadProgress(10, 10)) }
        override suspend fun repositories(query: String) = listOf(repo, repo.copy(id = "someone/Small-1B-abliterated"))
        override suspend fun files(repository: String) = listOf(HubSearch.File("small_int4.litertlm", 600_000_000), HubSearch.File("small_int8.litertlm", 90_000_000_000))
    }

    @Test fun listsWhatCouldBePulled() = TestServer().use { s ->
        val list = s.send("GET", "/api/catalogue").json.jsonArray
        assertEquals(ModelCatalog.all.size, list.size)
        val starter = list.first { it.text("id") == ModelCatalog.STARTER_ID }
        assertTrue(starter["capabilities"]!!.jsonArray.any { it.jsonPrimitive.content == "vision" })
        assertEquals("false", starter.text("installed"))
    }

    @Test fun saysWhyItWillNotPull() = TestServer().use { s ->
        assertEquals(404, s.send("POST", "/api/pull", """{"model":"no-such-model"}""").status)
        assertEquals("no downloader is not a missing model", 501, s.send("POST", "/api/pull", """{"model":"smollm2-360m"}""").status)
    }

    @Test fun pullsWithOllamasProgress() = TestServer(brains = source).use { s ->
        val lines = s.lines("/api/pull", """{"model":"smollm2-360m"}""").filter { it.isNotEmpty() }.map { WireJson.parseToJsonElement(it) }
        assertEquals("pulling manifest", lines.first().text("status"))
        assertEquals("10", lines[1].text("total"))
        assertEquals("success", lines.last().text("status"))
    }

    @Test fun searchesAndAddsAnythingPublishedForPhones() = TestServer(brains = source).use { s ->
        val found = s.send("GET", "/api/search?q=small").json.jsonArray
        assertEquals("someone/Small-1B-litert-lm", found.single().text("id"))
        assertEquals(400, s.send("GET", "/api/search?q=a").status)
        val files = s.send("GET", "/api/search/files?repo=someone/Small-1B-litert-lm").json.jsonArray
        assertEquals("comfortable", files[0].text("fit"))
        assertEquals("willNotFit", files[1].text("fit"))
        assertEquals("success", s.lines("/api/models/add", """{"repo":"someone/Small-1B-litert-lm","filename":"small_int4.litertlm"}""").last { it.isNotEmpty() }.let { WireJson.parseToJsonElement(it) }.text("status"))
        assertEquals("someone-small-int4", source.pulled!!.id)
        assertEquals("nobody has checked it", Support.UNKNOWN, source.pulled!!.toolSupport)
        assertEquals("a file too big for the phone is refused", 413, s.send("POST", "/api/models/add", """{"repo":"someone/x","filename":"small_int8.litertlm"}""").status)
        assertEquals(400, s.send("POST", "/api/models/add", """{"repo":"someone/x","filename":"model.gguf"}""").status)
        assertEquals(404, s.send("POST", "/api/models/add", """{"repo":"someone/x","filename":"other.litertlm"}""").status)
    }

    @Test fun everyBrainRouteNeedsTheKey() = TestServer(brains = source).use { s ->
        for ((method, path) in listOf("GET" to "/api/catalogue", "GET" to "/api/search?q=small", "GET" to "/api/search/files?repo=a/b", "POST" to "/api/pull", "POST" to "/api/models/add", "GET" to "/api/ps", "POST" to "/api/show"))
            assertEquals("$method $path", 401, s.send(method, path, if (method == "POST") "{}" else null, key = null).status)
        assertNull(source.pulled)
        assertNotEquals(401, s.send("GET", "/api/catalogue").status)
    }
}
