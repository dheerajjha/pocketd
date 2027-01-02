package dev.pocketd.app.server

import dev.pocketd.app.domain.brain.DeviceBudget
import dev.pocketd.app.domain.brain.DownloadProgress
import dev.pocketd.app.domain.brain.HubSearch
import dev.pocketd.app.domain.brain.ModelCapabilities
import dev.pocketd.app.domain.brain.ModelRecord
import dev.pocketd.app.domain.brain.declaredCapabilities
import dev.pocketd.app.domain.inference.InferenceEngine
import dev.pocketd.app.domain.inference.InferenceException
import dev.pocketd.app.domain.server.Binding
import dev.pocketd.app.domain.server.Ollama
import dev.pocketd.app.domain.server.OpenAI
import dev.pocketd.app.domain.server.PairingSession
import dev.pocketd.app.domain.server.RequestLog
import dev.pocketd.app.domain.server.RequestLogEntry
import dev.pocketd.app.domain.server.ServeCondition
import dev.pocketd.app.domain.server.ServerConfiguration
import dev.pocketd.app.domain.server.WireJson
import dev.pocketd.app.domain.server.constantTimeEquals
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.encodeToString
import java.io.IOException
import java.net.InetAddress
import java.util.concurrent.atomic.AtomicInteger

enum class Dialect { OPENAI, OLLAMA }

sealed interface ServerState {
    data object Stopped : ServerState
    data object Starting : ServerState
    data class Running(val host: String, val port: Int) : ServerState
    data class Failed(val reason: Reason) : ServerState
    enum class Reason { PORT_TAKEN, OTHER }
}

/** Finding and fetching brains on another device's behalf. The app supplies it; the tests leave it out. */
interface BrainSource {
    fun pull(record: ModelRecord): Flow<DownloadProgress>
    suspend fun repositories(query: String): List<HubSearch.Repository>
    suspend fun files(repository: String): List<HubSearch.File>
}

/** The phone as an inference endpoint: the listener's life, who may use it, and what it is willing to take on. */
class InferenceServer(
    configuration: ServerConfiguration,
    val engine: InferenceEngine,
    val version: String,
    val pairing: PairingSession = PairingSession(),
    val log: RequestLog = RequestLog(),
    val brains: BrainSource? = null,
    val budget: () -> DeviceBudget = { DeviceBudget(8L shl 30) },
    /** The address another device should use. */
    private val localAddress: () -> String? = { null },
    val models: suspend () -> List<ModelRecord>,
) {
    @Volatile var configuration: ServerConfiguration = configuration
        private set
    /** Set from the phone's heat and battery. The server keeps listening while paused: a refusal with a reason is more use than a dead address. */
    @Volatile var condition: ServeCondition = ServeCondition.OK

    private val active = AtomicInteger()
    val activeRequests get() = active.get()

    private val _state = MutableStateFlow<ServerState>(ServerState.Stopped)
    val state: StateFlow<ServerState> = _state.asStateFlow()
    private val lifecycle = Mutex()
    private var http: HttpServer? = null
    private val routes = Routes(this)

    val fingerprint = "pocketd-$version"

    fun unavailable() { if (_state.value !is ServerState.Running) _state.value = ServerState.Failed(ServerState.Reason.OTHER) }

    suspend fun start() = lifecycle.withLock { startLocked() }

    private suspend fun startLocked() {
        if (_state.value is ServerState.Running && http?.isListening == true) return
        http?.stop()
        _state.value = ServerState.Starting
        val address = if (configuration.binding == Binding.LOOPBACK) InetAddress.getByName(LOOPBACK) else null
        lateinit var server: HttpServer
        server = HttpServer(address, configuration.port, configuration.stallSeconds * 1000L, onClosed = { if (http === server) _state.value = ServerState.Stopped }) { routes.handle(it) }
        val port = try { withContext(Dispatchers.IO) { server.start() } } catch (e: Exception) {
            server.stop()
            _state.value = ServerState.Failed(if (e is java.net.BindException) ServerState.Reason.PORT_TAKEN else ServerState.Reason.OTHER)
            throw e
        }
        http = server
        active.set(0)
        _state.value = ServerState.Running(host(), port)
    }

    suspend fun stop() = lifecycle.withLock { stopLocked() }

    private suspend fun stopLocked() {
        val server = http
        http = null
        withContext(Dispatchers.IO) { server?.stop() }
        active.set(0)
        _state.value = ServerState.Stopped
    }

    /** A new key takes effect on the next request. Only a different port or reach needs the listener again. */
    suspend fun apply(new: ServerConfiguration) = lifecycle.withLock {
        val rebinds = new.port != configuration.port || new.binding != configuration.binding
        configuration = new
        if (rebinds && _state.value is ServerState.Running) { stopLocked(); startLocked() }
    }

    /** The phone changed network, so the address on screen has to change with it. */
    fun refreshAddress() {
        (_state.value as? ServerState.Running)?.let { _state.value = it.copy(host = host()) }
    }

    private fun host() = if (configuration.binding == Binding.LOOPBACK) LOOPBACK else localAddress() ?: LOOPBACK

    val port get() = (_state.value as? ServerState.Running)?.port ?: configuration.port
    val pairedHost get() = (_state.value as? ServerState.Running)?.host ?: localAddress() ?: LOOPBACK

    // Shared by both dialects.

    /** One processor, one answer: a second request at once wouldn't be faster, it would make both slower and the phone hot. */
    fun beginRequest(): Boolean {
        while (true) {
            val now = active.get()
            if (now >= configuration.maxConcurrentRequests) return false
            if (active.compareAndSet(now, now + 1)) return true
        }
    }

    fun endRequest() { active.updateAndGet { maxOf(0, it - 1) } }

    fun isAuthorized(request: HttpRequest): Boolean {
        if (!configuration.requiresAuth) return true
        val presented = request.header("Authorization")?.removePrefix("Bearer ")?.trim() ?: request.header("X-API-Key") ?: return false
        return constantTimeEquals(presented, configuration.apiKey)
    }

    fun corsHeaders(): Map<String, String> = if (!configuration.allowCors) emptyMap() else mapOf(
        "Access-Control-Allow-Origin" to "*",
        "Access-Control-Allow-Headers" to "Authorization, Content-Type, X-API-Key",
        "Access-Control-Allow-Methods" to "GET, POST, OPTIONS",
    )

    /**
     * The brain a request asked for, loaded if it is here and not in memory. Clients written for a desktop assume
     * switching is free. On a phone it costs seconds, but refusing would break every one of them.
     */
    suspend fun resolve(requested: String): ModelRecord {
        val loaded = engine.loadedModel()
        if (requested.isEmpty()) return loaded ?: (models().firstOrNull() ?: throw InferenceException.NoModelLoaded()).also { engine.load(it) }
        // Ollama's clients add a tag to names that have none.
        val id = requested.removeSuffix(":latest")
        if (loaded?.id == id) return loaded
        val match = models().firstOrNull { it.id == id } ?: throw InferenceException.ModelNotFound(requested)
        engine.load(match)
        return match
    }

    /** What a brain declares, with what the one in memory can do right now laid over it. */
    fun capabilities(model: ModelRecord, resident: ModelRecord?): ModelCapabilities {
        val declared = model.declaredCapabilities
        if (resident?.id != model.id) return declared
        return declared.copy(effectiveContextLength = minOf(model.contextLength, configuration.maxContextTokens), visionActive = model.vision)
    }

    fun logImmediate(request: HttpRequest, status: Int) =
        log.record(RequestLogEntry(method = request.method, path = request.path, clientAddress = request.peerAddress, status = status))

    companion object { const val LOOPBACK = "127.0.0.1" }
}

inline fun <reified T> json(value: T, status: Int = 200, headers: Map<String, String> = emptyMap()) =
    HttpResponse(status, headers + ("Content-Type" to "application/json"), WireJson.encodeToString(value).toByteArray())

/**
 * An error in the dialect the caller spoke. A client that expects Ollama's flat shape and gets OpenAI's nested one
 * reports "unknown error" and hides the reason.
 */
fun errorResponse(status: Int, message: String, dialect: Dialect, type: String = "invalid_request_error", headers: Map<String, String> = emptyMap()) = when (dialect) {
    Dialect.OPENAI -> json(OpenAI.ErrorResponse(OpenAI.ErrorBody(message, type)), status, headers)
    Dialect.OLLAMA -> json(Ollama.ErrorResponse(message), status, headers)
}

fun failureResponse(error: Throwable, dialect: Dialect, headers: Map<String, String>): HttpResponse = when (error) {
    is CancellationException -> throw error
    is InferenceException.ModelNotFound -> errorResponse(404, "Model '${error.id}' is not installed.", dialect, "model_not_found", headers)
    is InferenceException.NoModelLoaded -> errorResponse(503, "No model is loaded.", dialect, "model_not_loaded", headers)
    is InferenceException.ContextExhausted -> errorResponse(413, "Prompt exceeds the configured context window.", dialect, "context_length_exceeded", headers)
    is InferenceException.OutOfMemory -> errorResponse(503, "The phone doesn't have enough free memory for that model.", dialect, "insufficient_memory", headers)
    else -> errorResponse(500, error.message ?: "The model failed.", dialect, "server_error", headers)
}
