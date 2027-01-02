package dev.pocketd.app.domain.brain

import kotlinx.serialization.Serializable

/** Three answers, because for a brain nobody has checked "unknown" is the truth and "no" is a lie. */
@Serializable
enum class Support { YES, NO, UNKNOWN; val isYes get() = this == YES }

/**
 * A brain the server can serve. [id] is what clients send as `"model"`, so it is short, lowercase and the same after a
 * reinstall.
 */
@Serializable
data class ModelRecord(
    val id: String,
    val displayName: String,
    /** Hugging Face repository, e.g. `litert-community/gemma-4-E2B-it-litert-lm`. */
    val repoId: String,
    val filename: String,
    /** The commit to download from. Curated brains are pinned to the one that was tested. */
    val revision: String = "main",
    val parameters: String,
    val quantization: String,
    /** Exact bytes on disk, which a finished download is checked against. */
    val sizeBytes: Long,
    /** The longest context the weights support. What is served is capped separately. */
    val contextLength: Int,
    val license: String,
    val vision: Boolean = false,
    /** Whether the brain was trained to call tools, which is also what reading somebody's day needs. */
    val toolSupport: Support = Support.UNKNOWN,
    val thinks: Boolean = false,
    /** Peak memory seen on a phone at [MEASURED_CONTEXT] tokens. Null until somebody has measured it. */
    val measuredBytes: Long? = null,
) {
    /** What it needs in memory. A measurement where there is one, otherwise a cautious share of the file size. */
    val estimatedResidentBytes: Long
        get() = measuredBytes ?: ((sizeBytes * HEURISTIC_MULTIPLIER).toLong() + HEURISTIC_RUNTIME_BYTES)

    fun downloadUrl(hub: String = HUB): String = "$hub/$repoId/resolve/$revision/$filename?download=true"

    companion object {
        const val HUB = "https://huggingface.co"
        const val MEASURED_CONTEXT = 4096
        const val HEURISTIC_MULTIPLIER = 1.25
        /** Mostly the conversation itself. SmolLM2 360M was seen to hold 870 MB for a 374 MB file. */
        const val HEURISTIC_RUNTIME_BYTES = 512L * 1024 * 1024

        /** A context the engine can be given, whatever a request body or an old file says. */
        fun usableContext(requested: Int) = requested.coerceIn(512, 1_048_576)

        val echo = ModelRecord(
            id = "echo", displayName = "Echo (test)", repoId = "pocketd/echo", filename = "echo.litertlm",
            parameters = "0B", quantization = "none", sizeBytes = 0, contextLength = 8192, license = "MIT",
        )
    }
}

/** What a brain says it can do, and what the one in memory can do right now. Two different questions. */
data class ModelCapabilities(
    val vision: Support,
    val tools: Support,
    val visionActive: Boolean = false,
    val contextLength: Int,
    val effectiveContextLength: Int? = null,
) {
    /**
     * Ollama's `capabilities`, which clients read to decide which controls to show. It is the declared side: the server
     * loads a brain when a request names it, so a picture sent to one that isn't in memory still works.
     */
    val ollama: List<String>
        get() = buildList {
            add("completion")
            if (vision.isYes) add("vision")
            if (tools.isYes) add("tools")
        }
}

val ModelRecord.declaredCapabilities
    get() = ModelCapabilities(if (vision) Support.YES else Support.NO, toolSupport, contextLength = contextLength)

/** Whether a brain can read your day. The one question somebody choosing a brain needs answered. */
enum class DayAccess { READS_YOUR_DAY, CHAT_ONLY; val readsYourDay get() = this == READS_YOUR_DAY }

/** Only a vetted yes counts, and the catalogue outranks what an older build wrote to disk. */
val ModelRecord.dayAccess: DayAccess
    get() = if ((ModelCatalog.find(id)?.toolSupport ?: toolSupport).isYes) DayAccess.READS_YOUR_DAY else DayAccess.CHAT_ONLY
