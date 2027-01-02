package dev.pocketd.app.domain.server

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import java.util.UUID

data class RequestLogEntry(
    val id: UUID = UUID.randomUUID(),
    val at: Long = System.currentTimeMillis(),
    val method: String,
    val path: String,
    val clientAddress: String?,
    /** Zero while a reply is still being written. */
    val status: Int = 0,
    val model: String? = null,
    val promptTokens: Int? = null,
    val completionTokens: Int? = null,
    val seconds: Double? = null,
    val streamed: Boolean = false,
    /** Whether the brain reached its own end. Never an answer, and never read from the status alone. */
    val generationCompleted: Boolean = false,
) {
    val tokensPerSecond: Double? get() = if (completionTokens != null && completionTokens > 0 && seconds != null && seconds > 0) completionTokens / seconds else null

    /** The request in the phone owner's words. "POST /api/chat, 503" is the wire's account of the same thing. */
    val kind: Kind
        get() = when {
            path in setOf("/v1/chat/completions", "/v1/completions", "/api/chat", "/api/generate") -> Kind.QUESTION
            path == "/pair" -> Kind.PAIRING
            path in setOf("/", "/chat", "/setup") -> Kind.CHAT_PAGE
            path == "/health" || path == "/api/version" -> Kind.STATUS_CHECK
            path == "/api/pull" || path == "/api/models/add" -> Kind.BRAIN_DOWNLOAD
            path == "/api/search" || path == "/api/search/files" -> Kind.BRAIN_SEARCH
            path.startsWith("/v1/models") || path in setOf("/api/tags", "/api/ps", "/api/show", "/api/catalogue") -> Kind.BRAIN_LIST
            path in setOf("/v1/embeddings", "/api/embed", "/api/embeddings") -> Kind.UNSUPPORTED
            else -> Kind.OTHER
        }

    val outcome: Outcome
        get() = when (status) {
            0 -> Outcome.ANSWERING
            in 200..299 -> if (path == "/pair") Outcome.PAIRED else Outcome.ANSWERED
            400 -> Outcome.NOT_UNDERSTOOD
            401 -> Outcome.WRONG_KEY
            403 -> if (path == "/pair") Outcome.WRONG_CODE else Outcome.REFUSED
            404 -> Outcome.NOT_FOUND
            413 -> Outcome.TOO_LONG
            CLIENT_CLOSED -> Outcome.STOPPED_EARLY
            501 -> Outcome.NOT_SUPPORTED
            503 -> Outcome.BUSY
            else -> Outcome.FAILED
        }

    enum class Kind { QUESTION, PAIRING, CHAT_PAGE, STATUS_CHECK, BRAIN_DOWNLOAD, BRAIN_SEARCH, BRAIN_LIST, UNSUPPORTED, OTHER }
    enum class Outcome { ANSWERING, ANSWERED, PAIRED, NOT_UNDERSTOOD, WRONG_KEY, WRONG_CODE, REFUSED, NOT_FOUND, TOO_LONG, STOPPED_EARLY, NOT_SUPPORTED, BUSY, FAILED }

    companion object {
        /** nginx's word for it: the reader left before the end. Never sent, because nobody is there to read it. */
        const val CLIENT_CLOSED = 499
    }
}

/** What the server has been asked, newest first. In memory only, and only so much of it: nothing here is written down. */
class RequestLog(private val capacity: Int = 200) {
    private val _entries = MutableStateFlow<List<RequestLogEntry>>(emptyList())
    val entries: StateFlow<List<RequestLogEntry>> = _entries.asStateFlow()

    // Only the visible arc needs the rhythm of the answer. Nothing to replay, store, or send to analytics.
    // A slow display may miss a beat; it must never slow the client down.
    data class Pulse(val request: UUID, val pieces: Int, val elapsedNanos: Long, val width: Int)
    private val _pulses = MutableSharedFlow<Pulse>(extraBufferCapacity = 48, onBufferOverflow = BufferOverflow.DROP_OLDEST)
    val pulses = _pulses.asSharedFlow()
    fun pulse(id: UUID, pieces: Int, elapsedNanos: Long, width: Int) {
        _pulses.tryEmit(Pulse(id, pieces, elapsedNanos, width.coerceIn(0, 12)))
    }

    fun record(entry: RequestLogEntry) = _entries.update { (listOf(entry) + it).take(capacity) }
    fun update(id: UUID, change: (RequestLogEntry) -> RequestLogEntry) = _entries.update { list -> list.map { if (it.id == id) change(it) else it } }
    fun clear() { _entries.value = emptyList() }
}
