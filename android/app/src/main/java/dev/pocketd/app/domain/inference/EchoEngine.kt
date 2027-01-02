package dev.pocketd.app.domain.inference

import dev.pocketd.app.domain.brain.ModelRecord
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import java.util.concurrent.atomic.AtomicInteger

/**
 * Answers with the question. The tests use it to exercise the whole HTTP surface without weights: they are about status
 * codes, framing and keys, and none of that should need a download.
 */
class EchoEngine(
    private var model: ModelRecord? = ModelRecord.echo,
    private val chunkSize: Int = 4,
    private val delayMillis: Long = 0,
    private val defaults: SamplingParameters = SamplingParameters(),
    private val scripted: List<GenerationEvent>? = null,
) : InferenceEngine {
    override val backendName = "echo"
    @Volatile var lastSampling: SamplingParameters? = null
        private set
    @Volatile var lastRequest: GenerationRequest? = null
        private set
    private val running = AtomicInteger()
    /** A cancelled stream that kept going would show up here. */
    val activeStreams get() = running.get()

    override suspend fun loadedModel() = model
    override suspend fun load(model: ModelRecord) { this.model = model }
    override suspend fun unload() { model = null }

    override fun generate(request: GenerationRequest): Flow<GenerationEvent> = flow {
        val loaded = model ?: throw InferenceException.NoModelLoaded()
        if (request.modelId.isNotEmpty() && request.modelId != loaded.id) throw InferenceException.ModelMismatch(request.modelId, loaded.id)
        lastSampling = defaults.overriding(request.options)
        lastRequest = request
        running.incrementAndGet()
        try {
            if (scripted != null) { scripted.forEach { emit(it) }; return@flow }
            val reply = request.messages.lastOrNull { it.role == Role.USER }?.content.orEmpty()
            val limited = request.options.maxTokens?.let { reply.take(it) } ?: reply
            for (chunk in limited.chunked(chunkSize)) {
                if (delayMillis > 0) delay(delayMillis)
                emit(GenerationEvent.Token(chunk))
            }
            val usage = TokenUsage(request.messages.sumOf { it.content.length / 4 }, limited.length / 4)
            emit(GenerationEvent.Finished(if (limited.length < reply.length) FinishReason.LENGTH else FinishReason.STOP, usage))
        } finally {
            running.decrementAndGet()
        }
    }
}
