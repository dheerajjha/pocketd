package dev.pocketd.app.domain.brain

import kotlin.math.exp

enum class DownloadError { OFFLINE, INTERRUPTED, NEEDS_ACCOUNT, NOT_FOUND, SERVER, NO_SPACE, TOO_BIG, INCOMPLETE, DAMAGED }

class DownloadException(val error: DownloadError, detail: String = error.name) : Exception(detail) {
    /** A pause keeps its bytes and the next tap carries on from them. Anything else has to be looked at. */
    val resumable get() = error == DownloadError.OFFLINE || error == DownloadError.INTERRUPTED
}

data class DownloadProgress(val receivedBytes: Long, val totalBytes: Long, val secondsLeft: Double? = null) {
    val fraction get() = if (totalBytes > 0) (receivedBytes.toDouble() / totalBytes).coerceIn(0.0, 1.0) else 0.0
}

/** Everything a screen needs to know about one brain on its way, kept with the record so nothing arrives nameless. */
data class ModelTransfer(val record: ModelRecord, val state: State, val progress: DownloadProgress? = null) {
    sealed interface State {
        /** Started, and the first byte hasn't landed. A bar stuck at 0% looks broken; "Starting…" looks like what it is. */
        data object Waiting : State
        data object Running : State
        data object Checking : State
        data class Paused(val error: DownloadError) : State
        data class Failed(val error: DownloadError) : State
    }

    val isActive get() = state == State.Waiting || state == State.Running || state == State.Checking
    val fraction get() = progress?.fraction ?: 0.0
}

/** At most five progress reports a second. The first and the last always go through. */
class ProgressThrottle(private val everyMillis: Long = 200) {
    private var last: Long? = null
    fun admits(received: Long, total: Long, now: Long): Boolean {
        val before = last
        if (before != null && !(total in 1..received) && now - before < everyMillis) return false
        last = now
        return true
    }
}

/**
 * A download's speed, averaged over roughly the last [timeConstant] seconds so the time left can be read. It says
 * nothing for the first couple of seconds, because a figure it would have to take back is worse than none.
 */
class TransferPace(private val timeConstant: Double = 6.0, private val warmUp: Double = 2.0) {
    private var startedAt: Double? = null
    private var startBytes = 0L
    private var lastAt = 0.0
    private var lastBytes = 0L
    private var smoothed: Double? = null

    fun observe(bytes: Long, atSeconds: Double) {
        val started = startedAt
        if (started == null) {
            startedAt = atSeconds; startBytes = bytes; lastAt = atSeconds; lastBytes = bytes
            return
        }
        val elapsed = atSeconds - lastAt
        if (elapsed <= 0) return
        val current = smoothed
        smoothed = if (atSeconds - started <= warmUp || current == null) {
            maxOf(0, bytes - startBytes) / (atSeconds - started)
        } else {
            // Weighted by time, not by callback: ten callbacks in a burst count for as long as they took.
            current + (1 - exp(-elapsed / timeConstant)) * (maxOf(0, bytes - lastBytes) / elapsed - current)
        }
        lastAt = atSeconds
        lastBytes = bytes
    }

    val bytesPerSecond: Double?
        get() = smoothed?.takeIf { it > 0 && lastAt - (startedAt ?: lastAt) >= warmUp }

    fun secondsLeft(received: Long, total: Long): Double? = bytesPerSecond?.let { maxOf(0, total - received) / it }

    companion object {
        /** Ordinary home Wi-Fi rather than a good day on it, so "about 8 min" errs long. */
        const val ASSUMED_WIFI_BYTES_PER_SECOND = 5_000_000.0
        fun expectedMinutes(bytes: Long): Int = maxOf(1, Math.ceil(bytes / ASSUMED_WIFI_BYTES_PER_SECOND / 60).toInt())
    }
}
