package dev.pocketd.app.domain.server

import dev.pocketd.app.domain.inference.SamplingParameters
import kotlinx.serialization.Serializable
import java.security.SecureRandom

@Serializable
enum class Binding { /** Only apps on this phone. */ LOOPBACK, /** Every device on the same network. */ LOCAL_NETWORK }

/** How hot the phone may get before it stops answering. The right answer depends on where it is, which Pocketd can't see. */
@Serializable
enum class ThermalTolerance(val pausesAt: ThermalLevel?) {
    PAUSES_WHEN_HOT(ThermalLevel.SERIOUS), PAUSES_ONLY_WHEN_CRITICAL(ThermalLevel.CRITICAL), NEVER(null)
}

@Serializable
data class ServerConfiguration(
    /** Ollama's own default, so a client already pointed at a desktop needs only its host changed. */
    val port: Int = DEFAULT_PORT,
    val binding: Binding = Binding.LOCAL_NETWORK,
    /** Can be turned off, and never starts off: a model on an open port is a stranger's free computer. */
    val requiresAuth: Boolean = true,
    val apiKey: String = generateApiKey(),
    val allowCors: Boolean = true,
    /** One processor and one heat limit. Two answers at once are both slower than two in turn. */
    val maxConcurrentRequests: Int = 1,
    /** Prompt and answer together, whatever the weights claim to support. This is what uses up a phone's memory. */
    val maxContextTokens: Int = 4096,
    /** Holds the processor and Wi-Fi awake so other devices are answered with the screen off. Costs battery. */
    val keepAwakeWhileServing: Boolean = true,
    val pauseBelowBattery: Double = 0.15,
    val thermalTolerance: ThermalTolerance = ThermalTolerance.PAUSES_WHEN_HOT,
    /** Whether a brain that can think first does so for other devices. The phone's own answers never do. */
    val thinksForOthers: Boolean = true,
    /** Runs the brain on the graphics chip where the phone and the brain both allow it. */
    val usesGpu: Boolean = false,
    /** What a request gets for every sampling field it leaves out. */
    val sampling: SamplingParameters = SamplingParameters(),
) {
    /** How long a client may stop reading before it is dropped: a full context at three tokens a second. */
    val stallSeconds get() = maxOf(120, maxContextTokens / 3)

    companion object {
        const val DEFAULT_PORT = 11434
        private const val ALPHABET = "abcdefghijklmnopqrstuvwxyz0123456789"
        fun generateApiKey(random: SecureRandom = SecureRandom()) = "pk-" + String(CharArray(32) { ALPHABET[random.nextInt(ALPHABET.length)] })
    }
}

/** How hot the phone says it is, in the iPhone app's four steps. */
enum class ThermalLevel { NOMINAL, FAIR, SERIOUS, CRITICAL }

/** Why the server is turning work away, when it is. */
enum class ServeCondition(val wire: String) {
    OK("ok"), THERMAL("thermal"), BATTERY("battery");

    val isServing get() = this == OK

    /** For whoever is reading a 503 in a terminal. What the phone says to its owner is in the app's strings. */
    val message
        get() = when (this) {
            OK -> "Serving."
            THERMAL -> "The phone is too hot to generate right now. It will resume when it cools."
            BATTERY -> "The phone's battery is below the level set for serving. Charge it, or lower the floor in Pocketd's Server settings."
        }

    val retryAfterSeconds get() = when (this) { OK -> 0; THERMAL -> 60; BATTERY -> 300 }

    companion object {
        /** Coming back is harder than stopping. Resuming the moment a reading crosses the line makes a phone near it flap. */
        fun evaluate(
            thermal: ThermalLevel, tolerance: ThermalTolerance = ThermalTolerance.PAUSES_WHEN_HOT,
            batteryLevel: Double, charging: Boolean, floor: Double, current: ServeCondition,
        ): ServeCondition {
            tolerance.pausesAt?.let { pauseAt ->
                if (thermal >= pauseAt) return THERMAL
                if (current == THERMAL && thermal.ordinal >= pauseAt.ordinal - 1) return THERMAL
            }
            if (!charging && batteryLevel >= 0) {
                if (current == BATTERY) return if (batteryLevel >= floor + 0.05 - 1e-9) OK else BATTERY
                if (batteryLevel < floor) return BATTERY
            }
            return OK
        }
    }
}
