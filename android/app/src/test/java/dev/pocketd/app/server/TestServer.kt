package dev.pocketd.app.server

import dev.pocketd.app.domain.brain.ModelRecord
import dev.pocketd.app.domain.inference.EchoEngine
import dev.pocketd.app.domain.inference.InferenceEngine
import dev.pocketd.app.domain.server.Binding
import dev.pocketd.app.domain.server.ServerConfiguration
import dev.pocketd.app.domain.server.WireJson
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import java.util.concurrent.TimeUnit

/** A real listener on a port the system picks, spoken to over HTTP. Calling the routes directly would pass with the framing, headers and statuses all wrong. */
class TestServer(
    configuration: ServerConfiguration = configuration(),
    engine: InferenceEngine = EchoEngine(),
    models: List<ModelRecord> = listOf(ModelRecord.echo),
    brains: BrainSource? = null,
) : AutoCloseable {
    val server = InferenceServer(configuration, engine, "1.0.0", brains = brains) { models }
    val key = configuration.apiKey
    val base: String

    init {
        runBlocking { server.start() }
        base = "http://127.0.0.1:${(server.state.value as ServerState.Running).port}"
    }

    override fun close() = runBlocking { server.stop() }

    fun open(method: String, path: String, body: String? = null, key: String? = this.key, headers: Map<String, String> = emptyMap()): Response {
        val request = Request.Builder().url(base + path)
            .method(method, body?.toRequestBody("application/json".toMediaType()) ?: if (method in setOf("POST")) ByteArray(0).toRequestBody() else null)
        key?.let { request.header("Authorization", "Bearer $it") }
        headers.forEach { (name, value) -> request.header(name, value) }
        return client.newCall(request.build()).execute()
    }

    fun send(method: String, path: String, body: String? = null, key: String? = this.key, headers: Map<String, String> = emptyMap()): Reply =
        open(method, path, body, key, headers).use { Reply(it.code, it.body.string(), it.headers.toMap().mapKeys { (name, _) -> name.lowercase() }) }

    fun lines(path: String, body: String): List<String> = send("POST", path, body).text.lines()

    /** The JSON payloads of a stream of server-sent events, without the closing `[DONE]`. */
    fun events(path: String, body: String): List<JsonObject> =
        lines(path, body).filter { it.startsWith("data: ") }.map { it.removePrefix("data: ") }.filter { it != "[DONE]" }.map { WireJson.parseToJsonElement(it).jsonObject }

    data class Reply(val status: Int, val text: String, val headers: Map<String, String>) {
        val json: JsonElement get() = WireJson.parseToJsonElement(text)
    }

    companion object {
        val client = OkHttpClient.Builder().readTimeout(60, TimeUnit.SECONDS).build()
        fun configuration(auth: Boolean = true, context: Int = 4096) =
            ServerConfiguration(port = 0, binding = Binding.LOOPBACK, requiresAuth = auth, maxContextTokens = context)

        fun waitUntil(seconds: Int = 5, condition: () -> Boolean): Boolean {
            val end = System.nanoTime() + seconds * 1_000_000_000L
            while (System.nanoTime() < end) { if (condition()) return true; Thread.sleep(10) }
            return condition()
        }
    }
}

/** `json["choices", 0, "message", "content"]`, or null anywhere along the way. */
operator fun JsonElement.get(vararg path: Any): JsonElement? = path.fold(this as JsonElement?) { at, step ->
    when (step) { is String -> (at as? JsonObject)?.get(step); is Int -> (at as? JsonArray)?.jsonArray?.getOrNull(step); else -> null }
}
fun JsonElement.text(vararg path: Any): String? = get(*path)?.jsonPrimitive?.content

fun chat(text: String, stream: Boolean? = null, model: String = "echo", extra: String = "") =
    """{"model":"$model","messages":[{"role":"user","content":"$text"}]${stream?.let { ",\"stream\":$it" }.orEmpty()}$extra}"""
