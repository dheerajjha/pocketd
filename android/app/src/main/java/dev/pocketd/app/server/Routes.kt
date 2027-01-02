package dev.pocketd.app.server

import dev.pocketd.app.domain.brain.ModelCatalog
import dev.pocketd.app.domain.brain.ModelRecord
import dev.pocketd.app.domain.brain.HubSearch
import dev.pocketd.app.domain.brain.declaredCapabilities
import dev.pocketd.app.domain.inference.ChatMessage
import dev.pocketd.app.domain.inference.ContextGuard
import dev.pocketd.app.domain.inference.FinishReason
import dev.pocketd.app.domain.inference.GenerationEvent
import dev.pocketd.app.domain.inference.GenerationOptions
import dev.pocketd.app.domain.inference.GenerationRequest
import dev.pocketd.app.domain.inference.RequestOrigin
import dev.pocketd.app.domain.inference.TokenUsage
import dev.pocketd.app.domain.inference.ToolCall
import dev.pocketd.app.domain.inference.ToolSpec
import dev.pocketd.app.domain.inference.complete
import dev.pocketd.app.domain.server.ClientSnippet
import dev.pocketd.app.domain.server.ClientSnippets
import dev.pocketd.app.domain.server.Ollama
import dev.pocketd.app.domain.server.OpenAI
import dev.pocketd.app.domain.server.PairingSession
import dev.pocketd.app.domain.server.RequestLogEntry
import dev.pocketd.app.domain.server.WireJson
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.encodeToString
import java.util.UUID

/** Every path Pocketd answers. Both dialects end in [generate], so heat, the queue and the log can't differ between them. */
class Routes(private val server: InferenceServer) {
    private val engine get() = server.engine
    private val settings get() = server.configuration
    private val HttpRequest.dialect get() = if (path.startsWith("/api")) Dialect.OLLAMA else Dialect.OPENAI

    suspend fun handle(request: HttpRequest): HttpResponse {
        val cors = server.corsHeaders()
        val method = if (request.method == "HEAD") "GET" else request.method
        when ("$method ${request.path}") {
            // Reachable without a key: a client has to be able to look before it can sign in.
            "GET /" -> return root(request)
            "GET /chat" -> return page("chat.html")
            "GET /setup" -> return page("setup.html")
            "GET /health" -> return health()
            "GET /api/version" -> return json(Ollama.VersionResponse(server.version), headers = cors)
            "POST /pair" -> return pair(request)
            // Saying so matters. A 404 reads as a wrong address and sends people to debug their settings.
            "POST /v1/embeddings", "POST /api/embed", "POST /api/embeddings" ->
                return errorResponse(501, "Pocketd does not serve embeddings. Only chat and text completion are implemented.", request.dialect, "not_implemented", cors)
        }
        if (method == "OPTIONS") return HttpResponse(204, cors)
        val route: (suspend () -> HttpResponse)? = when {
            method == "GET" && request.path == "/v1/models" -> { { listModels() } }
            method == "GET" && request.path.startsWith("/v1/models/") -> { { retrieveModel(request.path.removePrefix("/v1/models/")) } }
            else -> when ("$method ${request.path}") {
                "POST /v1/chat/completions" -> { { chatCompletions(request) } }
                "POST /v1/completions" -> { { completions(request) } }
                "GET /api/tags" -> { { tags() } }
                "POST /api/chat" -> { { ollamaChat(request) } }
                "POST /api/generate" -> { { ollamaGenerate(request) } }
                "POST /api/show" -> { { show(request) } }
                "GET /api/ps" -> { { processes() } }
                "POST /api/pull" -> { { pull(request) } }
                "GET /api/catalogue" -> { { catalogue() } }
                "GET /api/search" -> { { search(request) } }
                "GET /api/search/files" -> { { searchFiles(request) } }
                "POST /api/models/add" -> { { addModel(request) } }
                else -> null
            }
        }
        if (route == null) return errorResponse(404, "No route for ${request.path}.", request.dialect, headers = cors)
        if (!server.isAuthorized(request)) {
            // The refusal somebody most wants to find in the log.
            server.logImmediate(request, 401)
            return errorResponse(401, "Missing or invalid API key.", request.dialect, headers = cors)
        }
        return route()
    }

    // Pages, pairing and health

    /** Ollama's clients want this exact string and people want a page. Browsers ask for HTML and those clients never do. */
    private fun root(request: HttpRequest): HttpResponse =
        if ("text/html" in request.header("Accept").orEmpty()) page("chat.html")
        else HttpResponse(200, server.corsHeaders() + ("Content-Type" to "text/plain; charset=utf-8"), "Ollama is running".toByteArray())

    private fun page(name: String): HttpResponse {
        val html = checkNotNull(Routes::class.java.getResourceAsStream("/web/$name")) { name }.use { it.readBytes() }.decodeToString().replace("__NAME__", "Pocketd")
        return HttpResponse(200, server.corsHeaders() + mapOf("Content-Type" to "text/html; charset=utf-8", "Cache-Control" to "no-store"), html.toByteArray())
    }

    @Serializable
    private data class Health(
        val status: String, val version: String, val backend: String, val model: String?, val maxContextTokens: Int, val activeRequests: Int,
        val maxConcurrentRequests: Int, val visionActive: Boolean, val condition: String,
    )

    /** A client seeing one active request knows a 503 is a queue and not a fault, and `condition` lets it back off before being refused. */
    private suspend fun health(): HttpResponse {
        val loaded = engine.loadedModel()
        return json(
            Health("ok", server.version, engine.backendName, loaded?.id, settings.maxContextTokens, server.activeRequests, settings.maxConcurrentRequests, loaded?.vision == true, server.condition.wire),
            headers = server.corsHeaders(),
        )
    }

    @Serializable data class PairRequest(val code: String)
    @Serializable data class PairedResponse(val baseURL: String, val apiKey: String? = null, val model: String? = null, val snippets: List<ClientSnippet>)
    @Serializable data class PairFailure(val error: OpenAI.ErrorBody, val attemptsRemaining: Int)

    /** The one route that hands out the key, so it is guarded by the code's ten minutes and five tries instead. */
    private suspend fun pair(request: HttpRequest): HttpResponse {
        val cors = server.corsHeaders()
        fun refuse(status: Int, message: String, type: String, left: Int): HttpResponse {
            server.logImmediate(request, status)
            return json(PairFailure(OpenAI.ErrorBody(message, type), left), status, cors)
        }
        val body = decode<PairRequest>(request).getOrNull() ?: return refuse(400, "Send {\"code\":\"123456\"}.", "pairing_failed", 0)
        return when (val outcome = server.pairing.redeem(body.code, request.peerAddress)) {
            is PairingSession.Outcome.WrongCode -> refuse(403, "Wrong code.", "pairing_failed", outcome.attemptsRemaining)
            PairingSession.Outcome.Expired -> refuse(403, "That code has expired. Tap New code on the phone.", "pairing_expired", 0)
            PairingSession.Outcome.Paired -> {
                server.logImmediate(request, 200)
                val key = settings.apiKey.takeIf { settings.requiresAuth }
                val model = engine.loadedModel()?.id ?: server.models().firstOrNull()?.id
                val base = "http://${server.pairedHost}:${server.port}"
                json(PairedResponse(base, key, model, ClientSnippets.all(base, key, model ?: "your-model")), headers = cors)
            }
        }
    }

    // OpenAI

    private suspend fun listModels(): HttpResponse {
        val created = System.currentTimeMillis() / 1000
        val resident = engine.loadedModel()
        return json(OpenAI.ModelList(data = server.models().map { model(it, resident, created) }), headers = server.corsHeaders())
    }

    private suspend fun retrieveModel(id: String): HttpResponse {
        val model = server.models().firstOrNull { it.id == id }
            ?: return errorResponse(404, "Model '$id' is not installed.", Dialect.OPENAI, "model_not_found", server.corsHeaders())
        return json(model(model, engine.loadedModel(), System.currentTimeMillis() / 1000), headers = server.corsHeaders())
    }

    private fun model(record: ModelRecord, resident: ModelRecord?, created: Long): OpenAI.Model {
        val can = server.capabilities(record, resident)
        return OpenAI.Model(record.id, created = created, capabilities = can.ollama, context_length = can.effectiveContextLength ?: can.contextLength)
    }

    private suspend fun chatCompletions(request: HttpRequest): HttpResponse {
        val payload = decode<OpenAI.ChatCompletionRequest>(request).getOrElse { return malformed(it, Dialect.OPENAI) }
        return chat(request, payload)
    }

    private suspend fun completions(request: HttpRequest): HttpResponse {
        val payload = decode<OpenAI.CompletionRequest>(request).getOrElse { return malformed(it, Dialect.OPENAI) }
        return chat(request, payload.asChat())
    }

    private suspend fun chat(request: HttpRequest, payload: OpenAI.ChatCompletionRequest): HttpResponse {
        refuse(payload.unsupported(), Dialect.OPENAI)?.let { return it }
        return generate(
            request, Dialect.OPENAI, payload.model, payload.chatMessages(), payload.options(), payload.toolSpecs(), payload.stream ?: false,
            OpenAIWriter(payload.stream_options?.include_usage ?: false, server.fingerprint),
        )
    }

    // Ollama

    private suspend fun tags(): HttpResponse {
        val resident = engine.loadedModel()
        return json(Ollama.TagsResponse(server.models().map { Ollama.tag(it, server.capabilities(it, resident)) }), headers = server.corsHeaders())
    }

    private suspend fun show(request: HttpRequest): HttpResponse {
        val wanted = decode<Ollama.ShowRequest>(request).getOrDefault(Ollama.ShowRequest()).resolved
        val model = server.models().firstOrNull { it.id == wanted.removeSuffix(":latest") }
            ?: return errorResponse(404, "model '$wanted' not found", Dialect.OLLAMA, headers = server.corsHeaders())
        val info = mapOf("general.context_length" to minOf(model.contextLength, settings.maxContextTokens))
        return json(Ollama.ShowResponse(model.license, Ollama.details(model), info, model.declaredCapabilities.ollama), headers = server.corsHeaders())
    }

    private suspend fun processes(): HttpResponse {
        val entries = engine.loadedModel()?.let { model ->
            // It stays until another replaces it, so there is no expiry to report, and a phone has one memory for everything.
            listOf(
                Ollama.ProcessEntry(
                    model.id, model.id, model.estimatedResidentBytes, Ollama.digest(model), Ollama.details(model), Ollama.timestamp(java.time.Instant.EPOCH),
                    model.estimatedResidentBytes, minOf(model.contextLength, settings.maxContextTokens),
                ),
            )
        }
        return json(Ollama.ProcessResponse(entries.orEmpty()), headers = server.corsHeaders())
    }

    private suspend fun ollamaChat(request: HttpRequest): HttpResponse {
        val payload = decode<Ollama.ChatRequest>(request).getOrElse { return malformed(it, Dialect.OLLAMA) }
        refuse(payload.options?.unsupported().orEmpty(), Dialect.OLLAMA)?.let { return it }
        val options = (payload.options?.options() ?: GenerationOptions()).copy(think = Ollama.think(payload.think))
        // Ollama streams unless told not to, the opposite of OpenAI.
        return generate(request, Dialect.OLLAMA, payload.model, payload.messages.map { it.chat() }, options, payload.toolSpecs(), payload.stream ?: true, OllamaWriter(chat = true))
    }

    private suspend fun ollamaGenerate(request: HttpRequest): HttpResponse {
        val payload = decode<Ollama.GenerateRequest>(request).getOrElse { return malformed(it, Dialect.OLLAMA) }
        refuse(payload.options?.unsupported().orEmpty(), Dialect.OLLAMA)?.let { return it }
        val messages = buildList {
            payload.system?.takeIf { it.isNotEmpty() }?.let { add(ChatMessage.system(it)) }
            add(Ollama.Message("user", payload.prompt, payload.images).chat())
        }
        val options = (payload.options?.options() ?: GenerationOptions()).copy(think = Ollama.think(payload.think))
        return generate(request, Dialect.OLLAMA, payload.model, messages, options, emptyList(), payload.stream ?: true, OllamaWriter(chat = false))
    }

    // The generation both dialects share

    private suspend fun generate(
        request: HttpRequest, dialect: Dialect, modelId: String, messages: List<ChatMessage>, options: GenerationOptions, tools: List<ToolSpec>,
        streams: Boolean, writer: DialectWriter,
    ): HttpResponse {
        val cors = server.corsHeaders()
        val entry = RequestLogEntry(method = request.method, path = request.path, clientAddress = request.peerAddress, streamed = streams)
        server.log.record(entry)
        fun finish(status: Int, model: String? = null, usage: TokenUsage? = null, startedAt: Long? = null, completed: Boolean = false) = server.log.update(entry.id) {
            it.copy(
                status = status, model = model ?: it.model, promptTokens = usage?.promptTokens, completionTokens = usage?.completionTokens,
                seconds = startedAt?.let { at -> (System.nanoTime() - at) / 1e9 }, generationCompleted = completed,
            )
        }

        // Before the queue, so a hot phone answers at once instead of taking on work it is about to refuse.
        val condition = server.condition
        if (!condition.isServing) {
            finish(503)
            return errorResponse(503, condition.message, dialect, "device_" + condition.wire, cors + ("Retry-After" to condition.retryAfterSeconds.toString()))
        }
        if (!server.beginRequest()) {
            finish(503)
            return errorResponse(503, "The device is already generating. Retry shortly.", dialect, "server_busy", cors + ("Retry-After" to "2"))
        }
        var handedOver = false
        server.log.pulse(entry.id, 0, 0, 0)
        try {
            val model = try { server.resolve(modelId) } catch (e: CancellationException) {
                finish(RequestLogEntry.CLIENT_CLOSED)
                throw e
            } catch (e: Exception) {
                return failureResponse(e, dialect, cors).also { finish(it.status) }
            }
            val window = minOf(settings.maxContextTokens, model.contextLength)
            try { ContextGuard(window).check(messages) } catch (e: Exception) {
                return failureResponse(e, dialect, cors).also { finish(it.status, model.id) }
            }
            val generation = GenerationRequest(
                model.id, messages, options.copy(maxTokens = minOf(options.maxTokens ?: window, window)),
                RequestOrigin.Network(request.peerAddress ?: "unknown"), tools.takeIf { model.toolSupport.isYes }.orEmpty(),
            )
            val startedAt = System.nanoTime()
            var pieces = 0
            fun pulse(width: Int) = server.log.pulse(entry.id, ++pieces, System.nanoTime() - startedAt, width)
            if (!streams) {
                return try {
                    val done = engine.complete(generation, ::pulse)
                    finish(200, model.id, done.usage, startedAt, done.didFinish && done.reason != FinishReason.CANCELLED)
                    HttpResponse(200, cors + ("Content-Type" to "application/json"), writer.whole(model.id, done.text, done.thinking.ifEmpty { null }, done.calls, done.reason, done.usage, startedAt))
                } catch (e: CancellationException) {
                    finish(RequestLogEntry.CLIENT_CLOSED, model.id, startedAt = startedAt)
                    throw e
                } catch (e: Exception) {
                    failureResponse(e, dialect, cors).also { finish(it.status, model.id, startedAt = startedAt) }
                }
            }
            handedOver = true
            return HttpResponse(200, cors + writer.streamHeaders, abandoned = {
                finish(RequestLogEntry.CLIENT_CLOSED, model.id, startedAt = startedAt)
                server.endRequest()
            }, stream = { sink ->
                var usage = TokenUsage()
                try {
                    writer.opening(model.id)?.let { sink.write(it) }
                    var completed = false
                    engine.generate(generation).collect { event ->
                        if (event is GenerationEvent.Finished) { usage = event.usage; completed = event.reason != FinishReason.CANCELLED }
                        writer.frame(model.id, event, startedAt)?.let { sink.write(it) }
                        when (event) {
                            is GenerationEvent.Token -> pulse(event.text.length)
                            is GenerationEvent.Thinking -> pulse(event.text.length)
                            else -> Unit
                        }
                    }
                    writer.closing(model.id, usage)?.let { sink.write(it) }
                    finish(200, model.id, usage, startedAt, completed)
                } catch (e: CancellationException) {
                    finish(RequestLogEntry.CLIENT_CLOSED, model.id, usage, startedAt)
                    throw e
                } catch (e: Exception) {
                    // The status line has long gone, so the only honest signal left is an error in the stream itself.
                    finish(500, model.id, usage, startedAt)
                    sink.write(writer.failure(failureText(e)))
                } finally {
                    server.endRequest()
                }
            })
        } finally {
            if (!handedOver) server.endRequest()
        }
    }

    private fun failureText(error: Throwable) = error.message ?: "The model failed."

    /** How one dialect frames an answer, whole or in pieces. */
    private interface DialectWriter {
        val streamHeaders: Map<String, String>
        fun whole(model: String, text: String, thinking: String?, calls: List<ToolCall>, reason: FinishReason, usage: TokenUsage, startedAt: Long): ByteArray
        fun opening(model: String): ByteArray?
        fun frame(model: String, event: GenerationEvent, startedAt: Long): ByteArray?
        fun closing(model: String, usage: TokenUsage): ByteArray?
        fun failure(message: String): ByteArray
    }

    private class OpenAIWriter(private val includeUsage: Boolean, private val fingerprint: String) : DialectWriter {
        private val id = "chatcmpl-" + UUID.randomUUID().toString().take(24)
        private val created = System.currentTimeMillis() / 1000
        // A proxy that buffers would hold the whole answer until its end.
        override val streamHeaders = mapOf("Content-Type" to "text/event-stream", "Cache-Control" to "no-cache", "X-Accel-Buffering" to "no")

        private inline fun <reified T> event(value: T) = "data: ${WireJson.encodeToString(value)}\n\n".toByteArray()
        private fun chunk(model: String, delta: OpenAI.Delta, finish: String? = null) =
            event(OpenAI.ChatCompletionChunk(id, created = created, model = model, choices = listOf(OpenAI.ChunkChoice(0, delta, finish)), system_fingerprint = fingerprint))

        override fun whole(model: String, text: String, thinking: String?, calls: List<ToolCall>, reason: FinishReason, usage: TokenUsage, startedAt: Long): ByteArray {
            val message = OpenAI.Message("assistant", text.takeIf { it.isNotEmpty() || calls.isEmpty() }?.let { kotlinx.serialization.json.JsonPrimitive(it) }, thinking, OpenAI.wire(calls, false).takeIf { calls.isNotEmpty() })
            return WireJson.encodeToString(
                OpenAI.ChatCompletionResponse(id, created = created, model = model, choices = listOf(OpenAI.ChatChoice(0, message, reason.wire)), usage = OpenAI.Usage(usage), system_fingerprint = fingerprint),
            ).toByteArray()
        }

        /** The first chunk carries the role and nothing else. The SDKs open the message with it. */
        override fun opening(model: String) = chunk(model, OpenAI.Delta(role = "assistant"))

        override fun frame(model: String, event: GenerationEvent, startedAt: Long) = when (event) {
            is GenerationEvent.Token -> chunk(model, OpenAI.Delta(content = event.text))
            is GenerationEvent.Thinking -> chunk(model, OpenAI.Delta(reasoning_content = event.text))
            is GenerationEvent.CallsTools -> chunk(model, OpenAI.Delta(tool_calls = OpenAI.wire(event.calls, true)))
            is GenerationEvent.Finished -> chunk(model, OpenAI.Delta(), event.reason.wire)
        }

        /** The usage chunk comes after the one with the finish reason, and its `choices` must be empty. */
        override fun closing(model: String, usage: TokenUsage): ByteArray {
            val counts = if (!includeUsage) ByteArray(0) else event(OpenAI.ChatCompletionChunk(id, created = created, model = model, choices = emptyList(), usage = OpenAI.Usage(usage), system_fingerprint = fingerprint))
            return counts + DONE
        }

        override fun failure(message: String) = event(OpenAI.ErrorResponse(OpenAI.ErrorBody(message, "server_error"))) + DONE

        private companion object { val DONE = "data: [DONE]\n\n".toByteArray() }
    }

    /** Newline-delimited JSON. A client fed `data: ` prefixes here would read nothing at all. */
    private class OllamaWriter(private val chat: Boolean) : DialectWriter {
        override val streamHeaders = mapOf("Content-Type" to "application/x-ndjson", "Cache-Control" to "no-cache")

        /** Chat puts the text under `message.content` and generate under `response`. Clients are strict about which. */
        private fun body(model: String, text: String, thinking: String? = null, calls: List<ToolCall> = emptyList(), reason: FinishReason? = null, usage: TokenUsage? = null, startedAt: Long? = null): ByteArray {
            val nanos = startedAt?.let { System.nanoTime() - it }
            val now = Ollama.timestamp()
            // Ollama has no word for "wants a tool": the calls are the signal and the reason stays "stop".
            val why = reason?.let { if (it == FinishReason.TOOL_CALLS) "stop" else it.wire }
            val load = nanos?.let { 0L }
            return if (chat) {
                val message = Ollama.Message("assistant", text, thinking = thinking, tool_calls = Ollama.wire(calls).takeIf { calls.isNotEmpty() })
                WireJson.encodeToString(Ollama.ChatResponse(model, now, message, reason != null, why, nanos, load, usage?.promptTokens, nanos, usage?.completionTokens, nanos)).toByteArray()
            } else {
                WireJson.encodeToString(Ollama.GenerateResponse(model, now, text, thinking, reason != null, why, nanos, load, usage?.promptTokens, nanos, usage?.completionTokens, nanos)).toByteArray()
            }
        }

        override fun whole(model: String, text: String, thinking: String?, calls: List<ToolCall>, reason: FinishReason, usage: TokenUsage, startedAt: Long) =
            body(model, text, thinking, calls, reason, usage, startedAt)
        override fun opening(model: String): ByteArray? = null
        override fun frame(model: String, event: GenerationEvent, startedAt: Long) = NEWLINE.let { end ->
            when (event) {
                is GenerationEvent.Token -> body(model, event.text) + end
                is GenerationEvent.Thinking -> body(model, "", event.text) + end
                is GenerationEvent.CallsTools -> body(model, "", calls = event.calls) + end
                is GenerationEvent.Finished -> body(model, "", reason = event.reason, usage = event.usage, startedAt = startedAt) + end
            }
        }
        override fun closing(model: String, usage: TokenUsage): ByteArray? = null
        override fun failure(message: String) = WireJson.encodeToString(Ollama.ErrorResponse(message)).toByteArray() + NEWLINE

        private companion object { val NEWLINE = byteArrayOf('\n'.code.toByte()) }
    }

    // Fetching brains

    @Serializable data class PullRequest(val model: String? = null, val name: String? = null, val stream: Boolean? = null) { val resolved get() = model ?: name ?: "" }
    @Serializable private data class PullProgress(val status: String, val digest: String? = null, val total: Long? = null, val completed: Long? = null)
    @Serializable data class AddModelRequest(val repo: String, val filename: String, val contextLength: Int? = null)

    private suspend fun pull(request: HttpRequest): HttpResponse {
        val cors = server.corsHeaders()
        val wanted = decode<PullRequest>(request).getOrNull()?.resolved?.removeSuffix(":latest")
        if (wanted.isNullOrEmpty()) return errorResponse(400, "Send {\"model\":\"<id>\"}.", Dialect.OLLAMA, headers = cors)
        val record = ModelCatalog.find(wanted)
            ?: return errorResponse(404, "'$wanted' is not in the catalogue. GET /api/catalogue lists what can be pulled.", Dialect.OLLAMA, headers = cors)
        return fetch(request, record)
    }

    /**
     * Streams progress. The download belongs to the phone and carries on if the laptop hangs up: closing a tab
     * shouldn't throw away the gigabyte that already arrived.
     */
    private fun fetch(request: HttpRequest, record: ModelRecord): HttpResponse {
        val cors = server.corsHeaders()
        val source = server.brains ?: return errorResponse(501, "This server was built without model downloading.", Dialect.OLLAMA, headers = cors)
        if (!server.budget().fit(record).isDownloadable) return errorResponse(413, "${record.id} is larger than this phone can hold.", Dialect.OLLAMA, headers = cors)
        server.logImmediate(request, 200)
        return HttpResponse(200, cors + mapOf("Content-Type" to "application/x-ndjson", "Cache-Control" to "no-cache"), stream = { sink ->
            suspend fun say(progress: PullProgress) = sink.write((WireJson.encodeToString(progress) + "\n").toByteArray())
            say(PullProgress("pulling manifest"))
            try {
                source.pull(record).collect { say(PullProgress("downloading", record.id, it.totalBytes, it.receivedBytes)) }
                say(PullProgress("success"))
            } catch (e: CancellationException) { throw e } catch (e: Exception) { say(PullProgress("error: ${e.message}")) }
        })
    }

    @Serializable private data class CatalogueEntry(
        val id: String, val name: String, val parameters: String, val quantization: String, val sizeBytes: Long, val contextLength: Int, val license: String,
        val capabilities: List<String>, val fit: String, val installed: Boolean,
    )

    /** What could be fetched. `/v1/models` leaves this out on purpose: it answers "what can I use now". */
    private suspend fun catalogue(): HttpResponse {
        val installed = server.models().map { it.id }.toSet()
        val budget = server.budget()
        return json(
            ModelCatalog.all.map {
                CatalogueEntry(it.id, it.displayName, it.parameters, it.quantization, it.sizeBytes, it.contextLength, it.license, it.declaredCapabilities.ollama, budget.fit(it).wire, it.id in installed)
            },
            headers = server.corsHeaders(),
        )
    }

    @Serializable private data class SearchRow(val id: String, val owner: String, val name: String, val downloads: Int, val likes: Int, val gated: Boolean)
    @Serializable private data class FileRow(val filename: String, val sizeBytes: Long, val quantization: String, val fit: String)

    private suspend fun search(request: HttpRequest): HttpResponse {
        val cors = server.corsHeaders()
        val query = request.query["q"].orEmpty()
        if (query.length < 2) return errorResponse(400, "Pass ?q= with at least two characters.", Dialect.OLLAMA, headers = cors)
        val source = server.brains ?: return errorResponse(501, "This server was built without model downloading.", Dialect.OLLAMA, headers = cors)
        val found = try { source.repositories(query) } catch (e: CancellationException) { throw e } catch (_: Exception) {
            return errorResponse(503, "Could not reach Hugging Face.", Dialect.OLLAMA, headers = cors)
        }
        return json(found.filter { HubSearch.isListable(it) }.map { SearchRow(it.id, it.owner, it.name, it.downloads, it.likes, it.gated) }, headers = cors)
    }

    private suspend fun searchFiles(request: HttpRequest): HttpResponse {
        val cors = server.corsHeaders()
        val repo = request.query["repo"].orEmpty()
        if ('/' !in repo) return errorResponse(400, "Pass ?repo=owner/name.", Dialect.OLLAMA, headers = cors)
        val source = server.brains ?: return errorResponse(501, "This server was built without model downloading.", Dialect.OLLAMA, headers = cors)
        val files = try { source.files(repo) } catch (e: CancellationException) { throw e } catch (_: Exception) {
            return errorResponse(503, "Could not read that repository.", Dialect.OLLAMA, headers = cors)
        }
        val budget = server.budget()
        return json(files.map { FileRow(it.path, it.sizeBytes, it.quantization, budget.fit(HubSearch.estimate(it.sizeBytes)).wire) }, headers = cors)
    }

    private suspend fun addModel(request: HttpRequest): HttpResponse {
        val cors = server.corsHeaders()
        val payload = decode<AddModelRequest>(request).getOrNull()
        if (payload == null || '/' !in payload.repo || !payload.filename.endsWith(HubSearch.SUFFIX))
            return errorResponse(400, "Send {\"repo\":\"owner/name\",\"filename\":\"model.litertlm\"}.", Dialect.OLLAMA, headers = cors)
        val source = server.brains ?: return errorResponse(501, "This server was built without model downloading.", Dialect.OLLAMA, headers = cors)
        val files = try { source.files(payload.repo) } catch (e: CancellationException) { throw e } catch (_: Exception) {
            return errorResponse(503, "Could not read ${payload.repo}.", Dialect.OLLAMA, headers = cors)
        }
        val file = files.firstOrNull { it.path == payload.filename }
            ?: return errorResponse(404, "${payload.repo} does not publish ${payload.filename}, or it isn't built for phones.", Dialect.OLLAMA, headers = cors)
        return fetch(request, HubSearch.record(payload.repo, file, contextLength = payload.contextLength ?: settings.maxContextTokens))
    }

    // Small change

    private inline fun <reified T> decode(request: HttpRequest): Result<T> = runCatching { WireJson.decodeFromString<T>(request.body.decodeToString()) }

    private fun malformed(error: Throwable, dialect: Dialect): HttpResponse {
        val why = (error as? SerializationException)?.message?.lineSequence()?.firstOrNull() ?: "not valid JSON"
        return errorResponse(400, if (dialect == Dialect.OPENAI) "Malformed request body: $why" else "invalid request: $why", dialect, headers = server.corsHeaders())
    }

    private fun refuse(unsupported: List<String>, dialect: Dialect): HttpResponse? {
        if (unsupported.isEmpty()) return null
        val names = unsupported.joinToString(", ")
        return errorResponse(400, "This server's engine cannot honour $names. Remove the parameter rather than relying on it being applied.", dialect, "unsupported_parameter", server.corsHeaders())
    }
}
