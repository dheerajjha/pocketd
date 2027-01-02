package dev.pocketd.app.domain.server

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.security.SecureRandom

/** Remembers only that pairing has happened, never the code. */
interface PairedAtStore {
    fun read(): Long?
    fun write(at: Long)
}

/**
 * Six digits that trade themselves for the API key, so nobody copies 35 random characters off a phone. The digits are
 * the guessable part, so they expire and only five wrong tries are allowed.
 */
class PairingSession(private val store: PairedAtStore? = null, private val now: () -> Long = System::currentTimeMillis) {
    enum class Ending { PAIRED, TOO_MANY_TRIES, EXPIRED }

    data class Snapshot(
        val code: String? = null, val expiresAt: Long? = null, val attemptsRemaining: Int = 0, val lastFailureAddress: String? = null,
        val failureCount: Int = 0, val pairedAt: Long? = null,
        /** Why the last code left the screen. Cleared the moment a new one opens. */
        val ending: Ending? = null,
    ) {
        val isOpen get() = code != null
        val hasPaired get() = pairedAt != null
        /** A code past its time stays open until somebody tries it, so a screen has to ask this instead. */
        fun isLive(at: Long) = code != null && expiresAt != null && at < expiresAt && attemptsRemaining > 0
    }

    sealed interface Outcome {
        data object Paired : Outcome
        data class WrongCode(val attemptsRemaining: Int) : Outcome
        data object Expired : Outcome
    }

    private val random = SecureRandom()
    private val _state = MutableStateFlow(Snapshot(pairedAt = store?.read()))
    val state: StateFlow<Snapshot> = _state.asStateFlow()

    /** Always allowed. A second laptop, or a browser that forgot its key, has no other way in. */
    @Synchronized
    fun open(): String {
        val code = random.nextInt(1_000_000).toString().padStart(6, '0')
        _state.value = Snapshot(code = code, expiresAt = now() + LIFETIME_MILLIS, attemptsRemaining = MAX_ATTEMPTS, pairedAt = _state.value.pairedAt)
        return code
    }

    @Synchronized
    fun redeem(candidate: String, from: String?): Outcome {
        val current = _state.value
        if (current.code == null) return Outcome.Expired
        if (!current.isLive(now())) { close(Ending.EXPIRED); return Outcome.Expired }
        if (!constantTimeEquals(candidate, current.code)) {
            val left = current.attemptsRemaining - 1
            _state.value = current.copy(
                code = current.code.takeIf { left > 0 }, expiresAt = current.expiresAt.takeIf { left > 0 }, attemptsRemaining = left,
                failureCount = current.failureCount + 1, lastFailureAddress = from, ending = if (left == 0) Ending.TOO_MANY_TRIES else null,
            )
            return if (left == 0) Outcome.Expired else Outcome.WrongCode(left)
        }
        val at = now()
        store?.write(at)
        _state.value = current.copy(pairedAt = at)
        close(Ending.PAIRED)
        return Outcome.Paired
    }

    /** Takes the code away when the server stops, so none is left open for a listener that isn't there. */
    @Synchronized
    fun close(ending: Ending? = null) {
        _state.value = _state.value.copy(code = null, expiresAt = null, attemptsRemaining = 0, ending = ending)
    }

    companion object {
        const val LIFETIME_MILLIS = 600_000L
        const val MAX_ATTEMPTS = 5
    }
}

/** Takes the same time to say no however much of the start was right. */
fun constantTimeEquals(a: String, b: String): Boolean = java.security.MessageDigest.isEqual(a.toByteArray(), b.toByteArray())
