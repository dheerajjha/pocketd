@file:Suppress("PropertyName")

package dev.pocketd.app.domain.server

import dev.pocketd.app.domain.brain.ModelCapabilities
import dev.pocketd.app.domain.brain.ModelRecord
import dev.pocketd.app.domain.brain.declaredCapabilities
import dev.pocketd.app.domain.inference.ChatMessage
import dev.pocketd.app.domain.inference.GenerationOptions
import dev.pocketd.app.domain.inference.Role
import dev.pocketd.app.domain.inference.TokenUsage
import dev.pocketd.app.domain.inference.ToolCall
import dev.pocketd.app.domain.inference.ToolSpec
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import java.time.Instant
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.util.Base64
import java.util.UUID

/** Unknown fields are somebody's newer client, not an error; empty ones are left off the wire. */
val WireJson = Json { ignoreUnknownKeys = true; encodeDefaults = true; explicitNulls = false }

private fun JsonElement?.string() = (this as? JsonPrimitive)?.contentOrNull
private fun JsonElement?.obj() = this as? JsonObject

/** `"stop": "###"` and `"stop": ["###"]` are both valid, and clients send both. */
private fun JsonElement?.strings(): List<String> = when (this) {
    is JsonArray -> mapNotNull { it.string() }
    is JsonPrimitive -> listOfNotNull(contentOrNull)
    else -> emptyList()
}

private fun decodeBase64(text: String): ByteArray? = try { Base64.getMimeDecoder().decode(text).takeIf { it.isNotEmpty() } } catch (_: IllegalArgumentException) { null }

/** Both dialects describe a function the same way. */
private fun toolSpecs(tools: JsonElement?): List<ToolSpec> = (tools as? JsonArray).orEmpty().mapNotNull { entry ->
    val function = entry.obj()?.get("function").obj() ?: return@mapNotNull null
    ToolSpec(function["name"].string()?.takeIf { it.isNotEmpty() } ?: return@mapNotNull null, function["description"].string(), function["parameters"].obj()?.toString())
}

/** OpenAI sends arguments as text holding JSON, Ollama as the object itself. */
private fun toolCalls(calls: JsonElement?): List<ToolCall> = (calls as? JsonArray).orEmpty().mapNotNull { entry ->
    val function = entry.obj()?.get("function").obj() ?: return@mapNotNull null
    val arguments = when (val a = function["arguments"]) { is JsonObject -> a.toString(); is JsonPrimitive -> a.contentOrNull ?: "{}"; else -> "{}" }
    ToolCall(entry.obj()?.get("id").string() ?: newCallId(), function["name"].string() ?: return@mapNotNull null, arguments)
}

fun newCallId() = "call_" + UUID.randomUUID().toString().replace("-", "").take(24)

object OpenAI {
    @Serializable data class StreamOptions(val include_usage: Boolean? = null)

    @Serializable
    data class Message(
        val role: String, val content: JsonElement? = null, val reasoning_content: String? = null,
        val tool_calls: JsonArray? = null, val tool_call_id: String? = null, val name: String? = null,
    ) {
        constructor(role: String, text: String?) : this(role, text?.let { JsonPrimitive(it) })

        val text: String
            get() = when (content) {
                is JsonArray -> content.mapNotNull { part -> part.obj()?.takeIf { it["type"].string() == "text" }?.get("text").string() }.joinToString("\n")
                else -> content.string().orEmpty()
            }

        val images: List<ByteArray>
            get() = (content as? JsonArray).orEmpty().mapNotNull { part ->
                part.obj()?.takeIf { it["type"].string() == "image_url" }?.get("image_url")?.let { it.obj()?.get("url") ?: it }.string()?.let(::decodeDataUri)
            }
    }

    /** Only `data:` URIs. Fetching an address would make the phone send requests on a caller's behalf. */
    fun decodeDataUri(url: String): ByteArray? {
        if (!url.startsWith("data:")) return null
        val comma = url.indexOf(',')
        if (comma < 0 || ";base64" !in url.substring(0, comma)) return null
        return decodeBase64(url.substring(comma + 1))
    }

    @Serializable
    data class ChatCompletionRequest(
        val model: String = "",
        val messages: List<Message>,
        val stream: Boolean? = null,
        val stream_options: StreamOptions? = null,
        val temperature: Double? = null,
        val top_p: Double? = null,
        val max_tokens: Int? = null,
        val max_completion_tokens: Int? = null,
        val stop: JsonElement? = null,
        val seed: Long? = null,
        val top_k: Int? = null,
        val repeat_penalty: Double? = null,
        val frequency_penalty: Double? = null,
        val presence_penalty: Double? = null,
        val min_p: Double? = null,
        val reasoning_effort: String? = null,
        val tools: JsonElement? = null,
        val tool_choice: JsonElement? = null,
    ) {
        /**
         * What this request set that the engine cannot do. Refused rather than dropped: a client that gets a 200 can't
         * discover that its answer was sampled some other way, and one that gets a 400 knows in one request.
         */
        fun unsupported(): List<String> = buildList {
            if (min_p != null && min_p != 0.0) add("min_p")
            if (tool_choice != null && tool_choice != JsonNull && tool_choice.string() !in setOf("auto", "none")) add("tool_choice")
        }

        fun toolSpecs() = if (tool_choice.string() == "none") emptyList() else toolSpecs(tools)

        fun options() = GenerationOptions(
            temperature, top_p, top_k, repeat_penalty, presence_penalty, frequency_penalty,
            max_completion_tokens ?: max_tokens, stop.strings(), seed, think = if (reasoning_effort == "none") false else null,
        )

        fun chatMessages(): List<ChatMessage> {
            val names = HashMap<String, String>()
            return messages.map { message ->
                val calls = toolCalls(message.tool_calls)
                calls.forEach { names[it.id] = it.name }
                ChatMessage(Role.of(message.role), message.text, message.images, calls, message.name ?: message.tool_call_id?.let { names[it] ?: it })
            }
        }
    }

    @Serializable
    data class CompletionRequest(
        val model: String = "", val prompt: JsonElement, val stream: Boolean? = null, val stream_options: StreamOptions? = null, val temperature: Double? = null,
        val top_p: Double? = null, val max_tokens: Int? = null, val stop: JsonElement? = null, val seed: Long? = null, val top_k: Int? = null,
        val repeat_penalty: Double? = null, val frequency_penalty: Double? = null, val presence_penalty: Double? = null, val min_p: Double? = null,
    ) {
        /** Only brains tuned to chat fit on a phone, so an old-style completion is one question. */
        fun asChat() = ChatCompletionRequest(
            model, listOf(Message("user", prompt.strings().joinToString("\n"))), stream, stream_options, temperature, top_p, max_tokens, null, stop, seed, top_k,
            repeat_penalty, frequency_penalty, presence_penalty, min_p,
        )
    }

    @Serializable data class Usage(val prompt_tokens: Int, val completion_tokens: Int, val total_tokens: Int) {
        constructor(usage: TokenUsage) : this(usage.promptTokens, usage.completionTokens, usage.totalTokens)
    }
    @Serializable data class ChatChoice(val index: Int, val message: Message, val finish_reason: String? = null)
    @Serializable data class ChatCompletionResponse(
        val id: String, val `object`: String = "chat.completion", val created: Long, val model: String, val choices: List<ChatChoice>,
        val usage: Usage, val system_fingerprint: String? = null,
    )
    @Serializable data class Delta(val role: String? = null, val content: String? = null, val reasoning_content: String? = null, val tool_calls: JsonArray? = null)
    @Serializable data class ChunkChoice(val index: Int, val delta: Delta, val finish_reason: String? = null)
    /** The chunk that carries [usage] must have an empty `choices`, and only comes when the client asked. */
    @Serializable data class ChatCompletionChunk(
        val id: String, val `object`: String = "chat.completion.chunk", val created: Long, val model: String, val choices: List<ChunkChoice>,
        val usage: Usage? = null, val system_fingerprint: String? = null,
    )
    /** `capabilities` and `context_length` aren't in OpenAI's schema. A client that wants to know has nowhere else to look. */
    @Serializable data class Model(
        val id: String, val `object`: String = "model", val created: Long, val owned_by: String = "pocketd",
        val capabilities: List<String>? = null, val context_length: Int? = null,
    )
    @Serializable data class ModelList(val `object`: String = "list", val data: List<Model>)
    @Serializable data class ErrorBody(val message: String, val type: String, val code: String? = null)
    @Serializable data class ErrorResponse(val error: ErrorBody)

    fun wire(calls: List<ToolCall>, streaming: Boolean) = JsonArray(calls.mapIndexed { index, call ->
        JsonObject(buildMap {
            if (streaming) put("index", JsonPrimitive(index))
            put("id", JsonPrimitive(call.id))
            put("type", JsonPrimitive("function"))
            put("function", JsonObject(mapOf("name" to JsonPrimitive(call.name), "arguments" to JsonPrimitive(call.argumentsJson))))
        })
    })
}

/**
 * Ollama's wire format, close enough that a client written for a desktop Ollama needs only its host changed. Durations
 * are nanoseconds, and several clients show them without checking for zero.
 */
object Ollama {
    @Serializable
    data class Message(
        val role: String, val content: String = "", val images: List<String>? = null, val thinking: String? = null,
        val tool_calls: JsonArray? = null, val tool_name: String? = null,
    ) {
        /** Bare base64, unlike OpenAI's typed parts. */
        val imageData get() = images.orEmpty().mapNotNull { decodeBase64(it) }
        fun chat() = ChatMessage(Role.of(role), content, imageData, toolCalls(tool_calls), tool_name)
    }

    @Serializable
    data class Options(
        val temperature: Double? = null, val top_p: Double? = null, val top_k: Int? = null, val repeat_penalty: Double? = null,
        val presence_penalty: Double? = null, val frequency_penalty: Double? = null, val num_predict: Int? = null, val stop: JsonElement? = null,
        val seed: Long? = null, val min_p: Double? = null,
    ) {
        fun unsupported() = if (min_p != null && min_p != 0.0) listOf("min_p") else emptyList()
        /** -1 is Ollama's "unlimited". Passed on as a budget it would cut every answer to nothing. */
        fun options() = GenerationOptions(
            temperature, top_p, top_k, repeat_penalty, presence_penalty, frequency_penalty, num_predict?.takeIf { it > 0 }, stop.strings(), seed,
        )
    }

    @Serializable data class ChatRequest(
        val model: String = "", val messages: List<Message> = emptyList(), val stream: Boolean? = null, val options: Options? = null,
        val think: JsonElement? = null, val tools: JsonElement? = null,
    ) { fun toolSpecs() = toolSpecs(tools) }

    @Serializable data class GenerateRequest(
        val model: String = "", val prompt: String = "", val system: String? = null, val images: List<String>? = null, val stream: Boolean? = null,
        val options: Options? = null, val think: JsonElement? = null,
    )

    /** `true`, `false` or a level such as `"low"`. */
    fun think(value: JsonElement?): Boolean? = value.string()?.let { it != "false" }

    @Serializable data class ChatResponse(
        val model: String, val created_at: String, val message: Message, val done: Boolean, val done_reason: String? = null,
        val total_duration: Long? = null, val load_duration: Long? = null, val prompt_eval_count: Int? = null, val prompt_eval_duration: Long? = null,
        val eval_count: Int? = null, val eval_duration: Long? = null,
    )
    @Serializable data class GenerateResponse(
        val model: String, val created_at: String, val response: String, val thinking: String? = null, val done: Boolean, val done_reason: String? = null,
        val total_duration: Long? = null, val load_duration: Long? = null, val prompt_eval_count: Int? = null, val prompt_eval_duration: Long? = null,
        val eval_count: Int? = null, val eval_duration: Long? = null,
    )
    /** `parent_model` and `families` have no `omitempty` in Ollama's own definition, so strict clients require them. */
    @Serializable data class ModelDetails(
        val parent_model: String = "", val format: String, val family: String, val families: List<String>, val parameter_size: String,
        val quantization_level: String, val context_length: Int? = null,
    )
    @Serializable data class TagEntry(
        val name: String, val model: String, val modified_at: String, val size: Long, val digest: String, val details: ModelDetails, val capabilities: List<String>,
    )
    @Serializable data class TagsResponse(val models: List<TagEntry>)
    @Serializable data class VersionResponse(val version: String)
    @Serializable data class ProcessEntry(
        val name: String, val model: String, val size: Long, val digest: String, val details: ModelDetails, val expires_at: String, val size_vram: Long, val context_length: Int,
    )
    @Serializable data class ProcessResponse(val models: List<ProcessEntry>)
    @Serializable data class ShowRequest(val name: String? = null, val model: String? = null) { val resolved get() = model ?: name ?: "" }
    @Serializable data class ShowResponse(val license: String, val details: ModelDetails, val model_info: Map<String, Int>, val capabilities: List<String>)
    @Serializable data class ErrorResponse(val error: String)

    private val stamp = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'").withZone(ZoneOffset.UTC)
    fun timestamp(at: Instant = Instant.now()): String = stamp.format(at)

    fun details(model: ModelRecord): ModelDetails {
        val family = model.id.substringBefore('-')
        return ModelDetails(format = "litertlm", family = family, families = listOf(family), parameter_size = model.parameters, quantization_level = model.quantization, context_length = model.contextLength)
    }

    /** Clients use it only as a cache key, so a stable hash of what is served is enough and honest. */
    fun digest(model: ModelRecord): String = java.security.MessageDigest.getInstance("SHA-256").digest("${model.id}:${model.sizeBytes}".toByteArray()).joinToString("") { "%02x".format(it) }

    fun tag(model: ModelRecord, capabilities: ModelCapabilities = model.declaredCapabilities) =
        TagEntry(model.id, model.id, timestamp(), model.sizeBytes, digest(model), details(model), capabilities.ollama)

    fun wire(calls: List<ToolCall>) = JsonArray(calls.map { call ->
        val arguments = runCatching { WireJson.parseToJsonElement(call.argumentsJson) }.getOrDefault(JsonObject(emptyMap()))
        JsonObject(mapOf("function" to JsonObject(mapOf("name" to JsonPrimitive(call.name), "arguments" to arguments))))
    })
}
