package dev.pocketd.app.domain.inference

import kotlinx.serialization.Serializable

/** The sampler with no holes in it. A request is laid over this, so a field it leaves out keeps the server's setting. */
@Serializable
data class SamplingParameters(
    /** Zero always takes the likeliest token. */
    val temperature: Double = 0.8,
    val topP: Double = 0.95,
    /** Zero means the whole vocabulary. */
    val topK: Int = 40,
    /** One turns it off. Every brain here is small, and at 1.0 small ones fall into loops. */
    val repeatPenalty: Double = 1.1,
    val presencePenalty: Double = 0.0,
    val frequencyPenalty: Double = 0.0,
    /** Null draws a fresh one for each answer. */
    val seed: Long? = null,
) {
    /**
     * The values come straight off a socket, so this is also where they are made safe: NaN is read as having said
     * nothing, and the rest are held to what the engine accepts.
     */
    fun overriding(options: GenerationOptions) = copy(
        temperature = options.temperature?.takeIf { it.isFinite() }?.coerceAtLeast(0.0) ?: temperature,
        topP = options.topP?.takeIf { it.isFinite() }?.coerceIn(0.0, 1.0) ?: topP,
        topK = options.topK?.coerceAtLeast(0) ?: topK,
        repeatPenalty = options.repeatPenalty?.takeIf { it.isFinite() }?.coerceAtLeast(0.0) ?: repeatPenalty,
        presencePenalty = options.presencePenalty?.takeIf { it.isFinite() }?.coerceIn(-2.0, 2.0) ?: presencePenalty,
        frequencyPenalty = options.frequencyPenalty?.takeIf { it.isFinite() }?.coerceIn(-2.0, 2.0) ?: frequencyPenalty,
        seed = options.seed ?: seed,
    )
}
