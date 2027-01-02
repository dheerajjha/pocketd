package dev.pocketd.app.engine

import android.util.Log
import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.Content
import com.google.ai.edge.litertlm.Contents
import com.google.ai.edge.litertlm.Conversation
import com.google.ai.edge.litertlm.ConversationConfig
import com.google.ai.edge.litertlm.Engine
import com.google.ai.edge.litertlm.EngineConfig
import com.google.ai.edge.litertlm.LogSeverity
import com.google.ai.edge.litertlm.Message
import com.google.ai.edge.litertlm.MessageCallback
import com.google.ai.edge.litertlm.ModelInfo
import com.google.ai.edge.litertlm.OpenApiTool
import com.google.ai.edge.litertlm.RepetitionPenaltyConfig
import com.google.ai.edge.litertlm.SamplerConfig
import com.google.ai.edge.litertlm.ThinkingConfig
import com.google.ai.edge.litertlm.ToolProvider
import com.google.ai.edge.litertlm.tool
import com.google.gson.Gson
import com.google.gson.JsonParser
import dev.pocketd.app.BuildConfig
import dev.pocketd.app.domain.brain.ModelRecord
import dev.pocketd.app.domain.inference.ChatMessage
import dev.pocketd.app.domain.inference.ContextGuard
import dev.pocketd.app.domain.inference.FinishReason
import dev.pocketd.app.domain.inference.GenerationEvent
import dev.pocketd.app.domain.inference.GenerationRequest
import dev.pocketd.app.domain.inference.InferenceEngine
import dev.pocketd.app.domain.inference.InferenceException
import dev.pocketd.app.domain.inference.ReasoningFilter
import dev.pocketd.app.domain.inference.Role
import dev.pocketd.app.domain.inference.SamplingParameters
import dev.pocketd.app.domain.inference.StopScreen
import dev.pocketd.app.domain.inference.TokenUsage
import dev.pocketd.app.domain.inference.ToolCall
import dev.pocketd.app.domain.server.newCallId
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.File
import kotlin.random.Random

/** What the engine needs from the rest of the app. */
interface EngineHost {
    fun file(model: ModelRecord): File
    val cacheDir: File
    /** Set while the graphics chip is being tried. If the process dies during it, the next launch finds it still set. */
    var gpuInDoubt: Boolean
    fun loaded(model: ModelRecord, millis: Long, onGpu: Boolean) {}
    fun failed(model: ModelRecord, error: Exception) {}
}

/** The settings a brain is loaded with. A change to any of them means loading it again, which happens when next needed. */
data class EngineSettings(val contextTokens: Int = 4096, val sampling: SamplingParameters = SamplingParameters(), val thinksForOthers: Boolean = true, val usesGpu: Boolean = false)

/**
 * LiteRT-LM behind [InferenceEngine]. One brain in memory, one answer at a time.
 *
 * Two things about the library shape this file. Closing a conversation that is still writing blocks until the answer is
 * finished, minutes later, so a stop always cancels first and closes after the last callback. And a conversation keeps
 * what it has read, so the last one is held on to: the next question in the same chat reads only itself.
 */
class LiteRtEngine(private val host: EngineHost) : InferenceEngine {
    override val backendName = "litert-lm"
    /** Held for the length of a load or an answer. */
    private val gate = Mutex()
    @Volatile private var resident: Resident? = null
    @Volatile private var running: Conversation? = null
    @Volatile private var settings = EngineSettings()

    private class Resident(val record: ModelRecord, val engine: Engine, val window: Int, val requested: Int, val onGpu: Boolean) { var chat: OpenChat? = null }
    /** A conversation whose reading can be reused, and exactly what is in it. */
    private class OpenChat(val conversation: Conversation, val key: Any, val transcript: List<ChatMessage>)

    fun update(new: EngineSettings) { settings = new }

    val isOnGpu get() = resident?.onGpu == true
    val contextWindow get() = resident?.window

    override suspend fun loadedModel() = resident?.record

    override suspend fun load(model: ModelRecord) { gate.withLock { ensure(model) } }

    override suspend fun unload() {
        interrupt()
        gate.withLock { withContext(Dispatchers.IO + NonCancellable) { release() } }
    }

    override suspend fun interrupt() { running?.let { runCatching { it.cancelProcess() } } }

    private fun release() {
        val old = resident ?: return
        resident = null
        old.chat?.let { runCatching { it.conversation.close() } }
        runCatching { old.engine.close() }
    }

    private suspend fun ensure(model: ModelRecord): Resident {
        val want = settings
        val here = resident
        if (here != null && here.record.id == model.id && here.requested == want.contextTokens && (here.onGpu == want.usesGpu || gpuRefused == model.id)) return here
        val file = host.file(model)
        if (!file.exists()) throw InferenceException.ModelNotFound(model.id)
        return withContext(Dispatchers.IO) {
            release()
            val started = System.nanoTime()
            try {
                // The first touch of the library, so opening the app doesn't wait for it to be read from storage.
                Engine.setNativeMinLogSeverity(if (BuildConfig.DEBUG) LogSeverity.WARNING else LogSeverity.ERROR)
                // Some brains are built for one window and can't be given another.
                val fixed = ModelInfo.from(file.path).use { if (it.isDynamicContext()) null else it.maxContextTokens().takeIf { n -> n > 0 } }
                val window = minOf(want.contextTokens, fixed ?: model.contextLength)
                val (engine, onGpu) = open(model, file, window, want.usesGpu)
                Resident(model, engine, window, want.contextTokens, onGpu).also {
                    resident = it
                    host.loaded(model, (System.nanoTime() - started) / 1_000_000, onGpu)
                }
            } catch (e: Exception) {
                val known = translate(e)
                host.failed(model, known)
                throw known
            }
        }
    }

    private var gpuRefused: String? = null

    private fun open(model: ModelRecord, file: File, window: Int, gpu: Boolean): Pair<Engine, Boolean> {
        fun start(backend: Backend): Engine {
            val vision = if (model.vision) (if (backend is Backend.GPU) Backend.GPU() else Backend.CPU()) else null
            val engine = Engine(EngineConfig(file.path, backend, vision, null, window, null, host.cacheDir.path))
            engine.initialize()
            return engine
        }
        if (gpu && !host.gpuInDoubt) {
            host.gpuInDoubt = true
            try {
                return start(Backend.GPU()).also { host.gpuInDoubt = false; gpuRefused = null } to true
            } catch (e: Exception) {
                host.gpuInDoubt = false
                Log.w(TAG, "no graphics chip for ${model.id}: ${e.message?.lineSequence()?.firstOrNull()}")
            }
        }
        if (gpu) gpuRefused = model.id
        return start(Backend.CPU()) to false
    }

    override fun generate(request: GenerationRequest): Flow<GenerationEvent> = flow {
        gate.withLock {
            val record = resident?.record ?: throw InferenceException.NoModelLoaded()
            if (request.modelId.isNotEmpty() && request.modelId != record.id) throw InferenceException.ModelMismatch(request.modelId, record.id)
            val brain = ensure(record)
            val limit = minOf(request.options.maxTokens ?: brain.window, brain.window)
            val fitted = if (request.origin.isThisPhone) ContextGuard(brain.window, ContextGuard.replyReserve(brain.window, request.options.maxTokens)).trimmed(request.messages) else request.messages
            val thinks = record.thinks && if (request.origin.isThisPhone) false else request.options.think ?: settings.thinksForOthers
            val sampling = settings.sampling.overriding(request.options)
            val key = listOf(request.origin, fitted.firstOrNull { it.role == Role.SYSTEM }?.content, sampling.copy(seed = null), thinks, request.tools)

            val (conversation, next) = conversation(brain, fitted, key, sampling, thinks, request)
            val chunks = Channel<Message>(Channel.UNLIMITED)
            val ended = CompletableDeferred<Unit>()
            running = conversation
            var keep = false
            var submitted = false
            val answer = StringBuilder()
            val calls = mutableListOf<ToolCall>()
            try {
                conversation.sendMessageStream(
                    next,
                    object : MessageCallback {
                        override fun onMessage(message: Message) { chunks.trySend(message) }
                        override fun onDone() { ended.complete(Unit); chunks.close() }
                        override fun onError(throwable: Throwable) { ended.complete(Unit); chunks.close(throwable) }
                    },
                    repetitionPenaltyConfig = penalties(sampling),
                    maxOutputToken = limit,
                )
                submitted = true
                val stops = StopScreen(request.options.stop)
                val reasoning = if (request.origin.isThisPhone) ReasoningFilter() else null
                var produced = 0
                var thought = false
                var full = false
                var finished = false
                suspend fun show(text: String) { if (text.isNotEmpty()) { answer.append(text); emit(GenerationEvent.Token(text)) } }
                for (message in chunks) {
                    if (message.finishReason != null) { finished = true; full = message.finishReason == "max_tokens"; continue }
                    produced++
                    message.channels.values.forEach { if (it.isNotEmpty()) { thought = true; if (thinks) emit(GenerationEvent.Thinking(it)) } }
                    calls += message.toolCalls.map { ToolCall(newCallId(), it.name, Gson().toJson(it.arguments)) }
                    val text = message.contents.contents.filterIsInstance<Content.Text>().joinToString("") { it.text }
                    show(stops.feed(reasoning?.feed(text) ?: text))
                    if (stops.stopped) break
                }
                if (!finished && !stops.stopped) throw kotlinx.coroutines.CancellationException("Generation interrupted")
                if (!stops.stopped) show(stops.feed(reasoning?.finish().orEmpty()) + stops.finish())
                if (calls.isNotEmpty()) emit(GenerationEvent.CallsTools(calls))
                currentCoroutineContext().ensureActive()
                // The engine says "stop" both for a finished answer and for one that ran into the limit it was given.
                val reason = when { calls.isNotEmpty() -> FinishReason.TOOL_CALLS; stops.stopped -> FinishReason.STOP; full || produced >= limit -> FinishReason.LENGTH; else -> FinishReason.STOP }
                if (stops.stopped) { conversation.cancelProcess(); ended.await() }
                val held = runCatching { conversation.getTokenCount() }.getOrDefault(0)
                // After thinking the engine rewinds past the whole turn, so what it holds is the prompt alone.
                val prompt = if (thought) held else held - produced
                keep = reason == FinishReason.STOP && !stops.stopped && !thought && answer.isNotEmpty()
                emit(GenerationEvent.Finished(reason, TokenUsage(maxOf(0, prompt), produced)))
            } catch (e: Exception) {
                keep = false
                throw translate(e)
            } finally {
                withContext(NonCancellable + Dispatchers.IO) {
                    // A synchronous failure never installed the callback. No onDone can release that wait.
                    if (submitted && !ended.isCompleted) { runCatching { conversation.cancelProcess() }; ended.await() }
                    running = null
                    if (keep) brain.chat = OpenChat(conversation, key, fitted + ChatMessage.assistant(answer.toString()))
                    else runCatching { conversation.close() }
                }
            }
        }
    }.flowOn(Dispatchers.IO)

    /** The open chat when this request only adds to it, and otherwise a new one that starts by reading everything. */
    private fun conversation(brain: Resident, messages: List<ChatMessage>, key: Any, sampling: SamplingParameters, thinks: Boolean, request: GenerationRequest): Pair<Conversation, Message> {
        val last = messages.lastOrNull() ?: throw InferenceException.Backend("There is no message to answer.")
        val open = brain.chat
        brain.chat = null
        if (open != null) {
            // A seed promises the same answer every time, which only a conversation that has drawn nothing yet can keep.
            if (sampling.seed == null && open.key == key && open.transcript.size == messages.size - 1 && open.transcript.indices.all { same(open.transcript[it], messages[it]) }) return open.conversation to native(last)
            runCatching { open.conversation.close() }
        }
        val system = messages.firstOrNull { it.role == Role.SYSTEM }
        val history = messages.dropLast(1).filter { it !== system }
        val config = ConversationConfig(
            systemInstruction = system?.content?.takeIf { it.isNotEmpty() }?.let { Contents.of(it) },
            initialMessages = history.map(::native),
            tools = request.tools.map { spec -> provider(spec.name, spec.description, spec.parametersJson) },
            samplerConfig = SamplerConfig(
                topK = when { sampling.temperature == 0.0 -> 1; sampling.topK == 0 -> WHOLE_VOCABULARY; else -> sampling.topK },
                topP = sampling.topP, temperature = sampling.temperature, seed = sampling.seed?.toInt() ?: Random.nextInt(),
            ),
            automaticToolCalling = false,
            thinkingConfig = ThinkingConfig(enableThinking = thinks),
        )
        return brain.engine.createConversation(config) to native(last)
    }

    /** Reuse only the exact input already read, including tools and image bytes. */
    private fun same(a: ChatMessage, b: ChatMessage) = a.role == b.role && a.content == b.content && a.toolCalls == b.toolCalls && a.toolName == b.toolName && a.images.size == b.images.size && a.images.indices.all { a.images[it].contentEquals(b.images[it]) }

    private fun native(message: ChatMessage): Message = when (message.role) {
        Role.SYSTEM -> Message.system(message.content)
        Role.USER -> Message.user(Contents.of(message.images.map { Content.ImageBytes(it) } + Content.Text(message.content)))
        Role.ASSISTANT -> Message.model(
            if (message.content.isEmpty() && message.toolCalls.isNotEmpty()) Contents.of(emptyList()) else Contents.of(message.content),
            message.toolCalls.map { com.google.ai.edge.litertlm.ToolCall(it.name, arguments(it.argumentsJson)) },
        )
        Role.TOOL -> Message.tool(Contents.of(Content.ToolResponse(message.toolName ?: "tool", result(message.content))))
    }

    @Suppress("UNCHECKED_CAST")
    private fun arguments(json: String): Map<String, Any?> = runCatching { Gson().fromJson(json, Map::class.java) as Map<String, Any?> }.getOrDefault(emptyMap())
    private fun result(text: String): Any = runCatching { Gson().fromJson(text, Map::class.java) }.getOrNull() ?: text

    private fun provider(name: String, description: String?, parameters: String?): ToolProvider = tool(object : OpenApiTool {
        override fun getToolDescriptionJsonString(): String = com.google.gson.JsonObject().apply {
            addProperty("name", name)
            description?.let { addProperty("description", it) }
            parameters?.let { add("parameters", JsonParser.parseString(it)) }
        }.toString()
        // Never reached: a client's tools run on the client.
        override fun execute(paramsJsonString: String) = "{}"
    })

    private fun penalties(s: SamplingParameters) = RepetitionPenaltyConfig(
        repetitionPenalty = maxOf(1.0, s.repeatPenalty).toFloat().takeIf { it > 1f }, presencePenalty = s.presencePenalty.toFloat().takeIf { it != 0f },
        frequencyPenalty = s.frequencyPenalty.toFloat().takeIf { it != 0f }, windowSize = 64,
    )

    private fun translate(error: Exception): Exception {
        if (error is InferenceException) return error
        val text = error.message.orEmpty()
        return when {
            error is java.util.concurrent.CancellationException -> error
            "too long" in text || "maximum number of tokens" in text -> InferenceException.ContextExhausted()
            "Status Code: 8" in text || "RESOURCE_EXHAUSTED" in text || "memory" in text.lowercase() -> InferenceException.OutOfMemory()
            else -> InferenceException.Backend(text.lineSequence().firstOrNull { it.isNotBlank() }?.take(300) ?: "The model failed.")
        }
    }

    private companion object {
        const val TAG = "Pocketd"
        const val WHOLE_VOCABULARY = 1_000_000
    }
}
