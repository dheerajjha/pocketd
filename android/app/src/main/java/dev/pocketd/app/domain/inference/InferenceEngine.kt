package dev.pocketd.app.domain.inference

import dev.pocketd.app.domain.brain.ModelRecord
import kotlinx.coroutines.flow.Flow

enum class Role(val wire: String) {
    SYSTEM("system"), USER("user"), ASSISTANT("assistant"), TOOL("tool");
    companion object { fun of(wire: String) = entries.firstOrNull { it.wire == wire } ?: USER }
}

/** A function a client offers the model, exactly as it described it. Pocketd passes it on and never runs it. */
data class ToolSpec(val name: String, val description: String?, val parametersJson: String?)

/** The model asking for a function to be run. [argumentsJson] is a JSON object. */
data class ToolCall(val id: String, val name: String, val argumentsJson: String)

data class ChatMessage(
    val role: Role,
    val content: String,
    /** Encoded picture bytes, as they arrived. */
    val images: List<ByteArray> = emptyList(),
    val toolCalls: List<ToolCall> = emptyList(),
    /** On a [Role.TOOL] turn, the function this answers. */
    val toolName: String? = null,
) {
    companion object {
        fun system(text: String) = ChatMessage(Role.SYSTEM, text)
        fun user(text: String) = ChatMessage(Role.USER, text)
        fun assistant(text: String) = ChatMessage(Role.ASSISTANT, text)
    }
}

/**
 * Who is asking. It comes from the accepted connection and nothing a caller can write, and it defaults to the case with
 * the fewest rights, so a call site that forgets to say gets nothing personal.
 */
sealed interface RequestOrigin {
    /** The conversation in the app, with a person holding the phone. */
    data object OnDeviceChat : RequestOrigin
    /** A brief or routine the person set up, running without them. It may read their day and never change it. */
    data object Scheduled : RequestOrigin
    /** Another device, or another app on this phone. The chat page Pocketd serves counts as this too. */
    data class Network(val host: String) : RequestOrigin

    val mayReachPersonalData get() = this !is Network
    val mayWritePersonalData get() = this == OnDeviceChat
    /** The phone's own screens never think first and lose old turns rather than fail. A client gets the raw protocol. */
    val isThisPhone get() = this !is Network
}

/** What a caller said about sampling. Every field is optional so that silence keeps the server's own setting. */
data class GenerationOptions(
    val temperature: Double? = null,
    val topP: Double? = null,
    val topK: Int? = null,
    val repeatPenalty: Double? = null,
    val presencePenalty: Double? = null,
    val frequencyPenalty: Double? = null,
    val maxTokens: Int? = null,
    val stop: List<String> = emptyList(),
    val seed: Long? = null,
    /** Whether this request asked for the model's working, where the protocol has a way to ask. */
    val think: Boolean? = null,
)

data class GenerationRequest(
    /** Empty means "whichever is loaded". */
    val modelId: String,
    val messages: List<ChatMessage>,
    val options: GenerationOptions = GenerationOptions(),
    val origin: RequestOrigin = RequestOrigin.Network("unknown"),
    val tools: List<ToolSpec> = emptyList(),
)

enum class FinishReason(val wire: String) { STOP("stop"), LENGTH("length"), TOOL_CALLS("tool_calls"), CANCELLED("cancelled") }

data class TokenUsage(val promptTokens: Int = 0, val completionTokens: Int = 0) { val totalTokens get() = promptTokens + completionTokens }

sealed interface GenerationEvent {
    data class Token(val text: String) : GenerationEvent
    /** The model's working, kept apart from its answer. */
    data class Thinking(val text: String) : GenerationEvent
    data class CallsTools(val calls: List<ToolCall>) : GenerationEvent
    /** Exactly one of these ends a stream that didn't fail. */
    data class Finished(val reason: FinishReason, val usage: TokenUsage) : GenerationEvent
}

sealed class InferenceException(message: String) : Exception(message) {
    class NoModelLoaded : InferenceException("no model loaded")
    class ModelNotFound(val id: String) : InferenceException("model $id not found")
    class ModelMismatch(val requested: String, val loaded: String) : InferenceException("requested $requested, loaded $loaded")
    class ContextExhausted : InferenceException("prompt exceeds the context window")
    class OutOfMemory : InferenceException("not enough memory")
    class Backend(detail: String) : InferenceException(detail)
}

/**
 * The seam between the HTTP surface and whatever runs the weights. Everything above it is plain Kotlin and tested on
 * this Mac; everything below it is LiteRT-LM.
 */
interface InferenceEngine {
    val backendName: String
    suspend fun loadedModel(): ModelRecord?
    /** Brings a brain into memory and lets the last one go. A phone has room for one. */
    suspend fun load(model: ModelRecord)
    suspend fun unload()
    /**
     * Cancelling the collector frees the engine promptly, including while the prompt is still being read. Stop is the
     * one control anybody has over a brain that has gone on too long.
     */
    fun generate(request: GenerationRequest): Flow<GenerationEvent>
    /** Stops whatever is generating, for the phone's own decisions: switching brains, freeing the memory. */
    suspend fun interrupt() {}
}

data class Completion(
    val text: String, val thinking: String, val calls: List<ToolCall>, val reason: FinishReason, val usage: TokenUsage, val didFinish: Boolean,
)

suspend fun InferenceEngine.complete(request: GenerationRequest, onPiece: (Int) -> Unit = {}): Completion {
    val text = StringBuilder()
    val thinking = StringBuilder()
    val calls = mutableListOf<ToolCall>()
    var end: GenerationEvent.Finished? = null
    generate(request).collect { event ->
        when (event) {
            is GenerationEvent.Token -> { text.append(event.text); onPiece(event.text.length) }
            is GenerationEvent.Thinking -> { thinking.append(event.text); onPiece(event.text.length) }
            is GenerationEvent.CallsTools -> calls += event.calls
            is GenerationEvent.Finished -> end = event
        }
    }
    return Completion(text.toString(), thinking.toString(), calls, end?.reason ?: FinishReason.STOP, end?.usage ?: TokenUsage(), end != null)
}
