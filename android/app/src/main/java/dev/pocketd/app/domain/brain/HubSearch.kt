package dev.pocketd.app.domain.brain

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive

/** Reading Hugging Face: what its API sends, and what of it this phone should be shown. */
object HubSearch {
    val json = Json { ignoreUnknownKeys = true }

    @Serializable
    data class Repository(
        val id: String,
        val downloads: Int = 0,
        val likes: Int = 0,
        /** `false`, `"auto"` or `"manual"`. Anything but false wants an account Pocketd doesn't have. */
        @SerialName("gated") val gatedFlag: JsonElement = JsonPrimitive(false),
        @SerialName("pipeline_tag") val pipelineTag: String? = null,
        val tags: List<String> = emptyList(),
        val siblings: List<Sibling> = emptyList(),
    ) {
        val gated get() = (gatedFlag as? JsonPrimitive)?.content != "false"
        val owner get() = id.substringBefore('/')
        val name get() = id.substringAfterLast('/')
    }

    @Serializable data class Sibling(val rfilename: String)

    @Serializable
    data class File(val path: String, @SerialName("size") val sizeBytes: Long = 0) {
        val stem get() = path.substringAfterLast('/').removeSuffix(SUFFIX)
        /** `Phi-4-mini_q8_ekv4096.litertlm` → `q8`. Best effort: the name is the only place it is written. */
        val quantization: String
            get() = stem.split('_', '-', '.').lastOrNull { QUANTIZATION.matches(it) } ?: "unknown"
    }

    const val SUFFIX = ".litertlm"
    private val QUANTIZATION = Regex("(?i)(mixed)?(w?i?q?int|q|wi|int|fp|f)\\d{1,2}[a-z0-9]*")

    fun repositories(body: String): List<Repository> = json.decodeFromString(body)

    fun files(body: String): List<File> =
        json.decodeFromString<List<File>>(body).filter { it.path.endsWith(SUFFIX) && isForPhones(it.path) }.sortedBy { it.sizeBytes }

    /** Builds compiled for one chip, for a browser or for a Mac. They don't load on an ordinary phone's processor. */
    private val otherHardware = Regex(
        "(?i)(qualcomm|snapdragon|tensor|mediatek|intel|samsung|exynos|coreai|web|npu|aot|mac)|(^|[_.-])(gpu|sm\\d{4}|mt\\d{4}|qcs\\d+)([_.-]|$)",
    )

    fun isForPhones(path: String) = !otherHardware.containsMatchIn(path.substringAfterLast('/').removeSuffix(SUFFIX))

    private val blocked = listOf("uncensored", "abliterated", "nsfw", "erotic")
    private val chatPipelines = setOf("text-generation", "image-text-to-text", "text2text-generation", "conversational")
    private val otherPipelines = setOf(
        "text-to-speech", "text-to-audio", "automatic-speech-recognition", "audio-to-audio", "audio-classification",
        "feature-extraction", "sentence-similarity", "text-ranking", "text-classification", "token-classification",
        "fill-mask", "zero-shot-classification", "text-to-image", "image-to-image", "image-classification",
        "image-feature-extraction", "object-detection", "image-segmentation", "depth-estimation", "text-to-video",
        "voice-activity-detection", "translation",
    )
    private val otherWords = setOf("tts", "asr", "ocr", "clip", "vae", "sd", "stt")
    private val otherFragments = listOf("whisper", "embedding", "embed", "rerank", "diffusion", "parakeet", "moonshine", "kokoro")

    /** Whether somebody could talk to it. The name is checked too, because a pipeline tag is only the publisher's claim. */
    fun isChatModel(repository: Repository): Boolean {
        val name = repository.name.lowercase()
        if (name.split(Regex("[^\\p{L}\\p{N}]+")).any { it in otherWords } || otherFragments.any { it in name }) return false
        repository.pipelineTag?.lowercase()?.let { return it in chatPipelines }
        val tags = repository.tags.map { it.lowercase() }
        return tags.any { it in chatPipelines } || tags.none { it in otherPipelines }
    }

    fun isListable(repository: Repository) =
        blocked.none { it in repository.id.lowercase() } && isChatModel(repository) &&
            repository.siblings.any { it.rfilename.endsWith(SUFFIX) && isForPhones(it.rfilename) }

    /** The parameter count a name states, in billions: `Phi-4-3.8B` → 3.8, `SmolLM2-360M` → 0.36. Nothing for `8bit`. */
    fun statedBillions(name: String): Double? =
        Regex("(?<![\\d.])(\\d+(?:\\.\\d+)?)([BbMm])(?!\\p{L})").find(name)?.let {
            val value = it.groupValues[1].toDoubleOrNull() ?: return null
            if (it.groupValues[2].equals("m", ignoreCase = true)) value / 1000 else value
        }

    /** What a repository's name alone says about this phone, before anybody has opened it. Null when it says no size. */
    fun fit(repository: Repository, budget: DeviceBudget): Fit? {
        val billions = statedBillions(repository.name) ?: return null
        fun verdict(bytesPerWeight: Double) = budget.fit(estimate((billions * 1e9 * bytesPerWeight).toLong()))
        return when {
            verdict(SMALLEST_BYTES_PER_WEIGHT) != Fit.COMFORTABLE -> Fit.WILL_NOT_FIT
            verdict(TYPICAL_BYTES_PER_WEIGHT) == Fit.COMFORTABLE -> Fit.COMFORTABLE
            else -> Fit.TIGHT
        }
    }

    private const val SMALLEST_BYTES_PER_WEIGHT = 0.55
    private const val TYPICAL_BYTES_PER_WEIGHT = 1.0

    fun estimate(fileBytes: Long) = (fileBytes * ModelRecord.HEURISTIC_MULTIPLIER).toLong() + ModelRecord.HEURISTIC_RUNTIME_BYTES

    /** Results as this phone should see them: nothing it can't talk to or hold, best fit first, then most downloaded. */
    fun ranked(found: List<Repository>, budget: DeviceBudget): List<Repository> =
        found.filter(::isListable)
            .map { it to fit(it, budget) }
            .filter { it.second != Fit.WILL_NOT_FIT }
            .sortedWith(compareBy<Pair<Repository, Fit?>> { when (it.second) { Fit.COMFORTABLE -> 0; Fit.TIGHT -> 1; else -> 2 } }.thenByDescending { it.first.downloads })
            .map { it.first }

    /** A chosen file as a brain. Nobody has checked it, so it is never claimed to read anybody's day. */
    fun record(repository: String, file: File, revision: String = "main", vision: Boolean = false, contextLength: Int = 4096) = ModelRecord(
        id = identifier(repository, file.path), displayName = file.stem.replace('_', ' '), repoId = repository, filename = file.path,
        revision = revision, parameters = "—", quantization = file.quantization, sizeBytes = file.sizeBytes,
        contextLength = ModelRecord.usableContext(contextLength), license = "See the model card on Hugging Face", vision = vision,
    )

    /** Safe as a file name and as a model name in a request. */
    fun identifier(repository: String, filename: String): String =
        "${repository.substringBefore('/')}-${filename.substringAfterLast('/').removeSuffix(SUFFIX)}".lowercase()
            .map { if (it in 'a'..'z' || it in '0'..'9' || it == '-' || it == '.') it else '-' }.joinToString("")
}
