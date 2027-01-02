package dev.pocketd.app.data

import android.content.Context
import android.os.StatFs
import dev.pocketd.app.domain.brain.DownloadError
import dev.pocketd.app.domain.brain.DownloadException
import dev.pocketd.app.domain.brain.DownloadProgress
import dev.pocketd.app.domain.brain.HubSearch
import dev.pocketd.app.domain.brain.ModelCatalog
import dev.pocketd.app.domain.brain.ModelRecord
import dev.pocketd.app.domain.brain.ProgressThrottle
import dev.pocketd.app.domain.brain.TransferPace
import dev.pocketd.app.domain.server.WireJson
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.runInterruptible
import kotlinx.coroutines.withContext
import kotlinx.serialization.encodeToString
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.net.UnknownHostException
import java.security.MessageDigest
import java.util.concurrent.TimeUnit

/** The brain files on this phone and the list that describes them. Kept out of backups: gigabytes that can be fetched again. */
class ModelStore(context: Context, private val hub: () -> String = { ModelRecord.HUB }) {
    private val directory = File(context.noBackupFilesDir, "models").apply { mkdirs() }
    private val manifest = File(directory, "manifest.json")
    private val _installed = MutableStateFlow(read())
    val installed: StateFlow<List<ModelRecord>> = _installed.asStateFlow()

    private val client = OkHttpClient.Builder().connectTimeout(20, TimeUnit.SECONDS).readTimeout(60, TimeUnit.SECONDS).build()
    /** Hugging Face names the file's size and checksum on its redirect, so that answer has to be read before following it. */
    private val unfollowed = client.newBuilder().followRedirects(false).build()

    fun file(model: ModelRecord) = File(directory, "${model.id}${HubSearch.SUFFIX}")
    private fun partial(model: ModelRecord) = File(directory, "${model.id}.part")
    private fun source(model: ModelRecord) = File(directory, "${model.id}.source")

    fun isInstalled(id: String) = _installed.value.any { it.id == id }
    fun find(id: String) = _installed.value.firstOrNull { it.id == id }
    /** Bytes a stopped download left behind, which the next attempt carries on from. */
    fun keptBytes(model: ModelRecord) = partial(model).length()
    fun bytesUsed(): Long = directory.listFiles().orEmpty().sumOf { it.length() }

    /** Only what is really on disk. A listed file that has gone is not a brain, and loading it would be an error nobody can act on. */
    private fun read(): List<ModelRecord> {
        val listed = runCatching { WireJson.decodeFromString<List<ModelRecord>>(manifest.readText()) }.getOrDefault(emptyList())
        // The catalogue's word outranks what an older build wrote down, except about this file's own bytes.
        return listed.map { old -> ModelCatalog.find(old.id)?.copy(sizeBytes = old.sizeBytes, revision = old.revision, filename = old.filename) ?: old }
            .filter { File(directory, "${it.id}${HubSearch.SUFFIX}").length() == it.sizeBytes }
    }

    @Synchronized
    private fun write(records: List<ModelRecord>) {
        val next = File(directory, "manifest.json.new")
        next.writeText(WireJson.encodeToString(records))
        if (!next.renameTo(manifest)) throw DownloadException(DownloadError.SERVER, "Could not save model list")
        _installed.value = records
    }

    @Synchronized fun delete(model: ModelRecord) {
        write(_installed.value.filter { it.id != model.id })
        listOf(file(model), partial(model), source(model)).forEach { it.delete() }
    }

    fun discardPartial(model: ModelRecord) { partial(model).delete(); source(model).delete() }

    /** Takes in a file already on the phone, which is how a test puts a brain here with no internet. */
    @Synchronized fun adopt(model: ModelRecord, from: File): Boolean {
        if (from.length() <= 0) return false
        val target = file(model)
        if (from != target && !from.renameTo(target)) { from.copyTo(target, overwrite = true); from.delete() }
        write(_installed.value.filter { it.id != model.id } + model.copy(sizeBytes = target.length()))
        return true
    }

    /** Fetches a brain, carrying on from whatever an earlier attempt kept, and lists it only once every byte is accounted for. */
    suspend fun download(model: ModelRecord, onChecking: () -> Unit = {}, onProgress: (DownloadProgress) -> Unit) = withContext(Dispatchers.IO) {
        if (isInstalled(model.id)) return@withContext
        val part = partial(model)
        val origin = try { locate(model) } catch (e: IOException) { throw interruption(e) }
        val total = origin.size ?: model.sizeBytes
        if (total <= 0 || origin.size != null && model.sizeBytes > 0 && total != model.sizeBytes) throw DownloadException(DownloadError.INCOMPLETE)
        if (part.exists() && (source(model).takeIf { it.exists() }?.readText() != origin.version || part.length() > total)) part.delete()
        source(model).writeText(origin.version)
        val free = StatFs(directory.path).availableBytes
        if (free < total - part.length() + RESERVE_BYTES) throw DownloadException(DownloadError.NO_SPACE)

        try { fetch(origin, part, total, onProgress) } catch (e: IOException) { throw interruption(e) }

        if (part.length() != total) { discardPartial(model); throw DownloadException(DownloadError.INCOMPLETE) }
        origin.sha256?.let { expected ->
            onChecking()
            if (sha256(part) != expected) { discardPartial(model); throw DownloadException(DownloadError.DAMAGED) }
        }
        currentCoroutineContext().ensureActive()
        synchronized(this@ModelStore) {
            if (!part.renameTo(file(model))) throw DownloadException(DownloadError.SERVER, "rename failed")
            source(model).delete()
            write(_installed.value.filter { it.id != model.id } + model.copy(sizeBytes = total))
        }
        onProgress(DownloadProgress(total, total))
    }

    private class Origin(val url: String, val size: Long?, val sha256: String?, val version: String)

    private suspend fun locate(model: ModelRecord): Origin = runInterruptible {
        val url = model.downloadUrl(hub())
        unfollowed.newCall(Request.Builder().url(url).head().build()).execute().use { reply ->
            if (reply.code !in 200..399) throw refusal(reply)
            val etag = (reply.header("X-Linked-ETag") ?: reply.header("ETag")).orEmpty().removePrefix("W/").trim('"')
            Origin(
                url = reply.header("Location")?.let { url.toHttpUrl().resolve(it).toString() } ?: url,
                size = (reply.header("X-Linked-Size") ?: reply.header("Content-Length").takeIf { reply.code == 200 })?.toLongOrNull()?.takeIf { it > 0 },
                sha256 = etag.takeIf { SHA256.matches(it) },
                version = etag.ifEmpty { model.revision },
            )
        }
    }

    private suspend fun fetch(origin: Origin, part: File, total: Long, onProgress: (DownloadProgress) -> Unit) {
        val kept = part.length()
        if (kept == total) return
        val call = client.newCall(Request.Builder().url(origin.url).apply { if (kept > 0) header("Range", "bytes=$kept-") }.build())
        val context = currentCoroutineContext()
        // A read that is waiting on the network can't see a cancelled coroutine, so something else has to end the call.
        val watcher = CoroutineScope(context + Dispatchers.Default).launch { try { awaitCancellation() } finally { call.cancel() } }
        try {
            call.execute().use { reply ->
                if (!reply.isSuccessful) throw refusal(reply)
                // A server that ignored the range is sending the whole file, and it must not land on top of what is here.
                val from = if (reply.code == 206) kept else 0L
                RandomAccessFile(part, "rw").use { out ->
                    out.setLength(from)
                    out.seek(from)
                    val pace = TransferPace()
                    val throttle = ProgressThrottle()
                    var received = from
                    val buffer = ByteArray(256 * 1024)
                    val input = reply.body.byteStream()
                    fun report() {
                        val now = System.nanoTime()
                        pace.observe(received, now / 1e9)
                        if (throttle.admits(received, total, now / 1_000_000)) onProgress(DownloadProgress(received, total, pace.secondsLeft(received, total)))
                    }
                    report()
                    while (true) {
                        context.ensureActive()
                        val n = input.read(buffer)
                        if (n < 0) break
                        if (received + n > total) throw DownloadException(DownloadError.INCOMPLETE)
                        out.write(buffer, 0, n)
                        received += n
                        report()
                    }
                }
            }
        } catch (e: IOException) {
            context.ensureActive()
            throw e
        } finally {
            watcher.cancel()
        }
    }

    private fun refusal(reply: Response) = DownloadException(
        when (reply.code) { 401, 403 -> DownloadError.NEEDS_ACCOUNT; 404, 410 -> DownloadError.NOT_FOUND; else -> DownloadError.SERVER }, "HTTP ${reply.code}",
    )

    private fun interruption(e: IOException) = DownloadException(if (e is UnknownHostException) DownloadError.OFFLINE else DownloadError.INTERRUPTED, e.javaClass.simpleName)

    private suspend fun sha256(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        val context = currentCoroutineContext()
        file.inputStream().use { input ->
            val buffer = ByteArray(1 shl 20)
            while (true) { context.ensureActive(); val n = input.read(buffer); if (n < 0) break; digest.update(buffer, 0, n) }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    // Searching

    suspend fun repositories(query: String): List<HubSearch.Repository> = hubResponse { HubSearch.repositories(
        get("/api/models") { addQueryParameter("search", query).addQueryParameter("filter", "litert-lm").addQueryParameter("sort", "downloads").addQueryParameter("direction", "-1").addQueryParameter("limit", "50").addQueryParameter("full", "true") },
    ) }

    suspend fun files(repository: String): List<HubSearch.File> = hubResponse { HubSearch.files(get("/api/models/$repository/tree/main")) }

    private inline fun <T> hubResponse(block: () -> T): T = try { block() } catch (_: kotlinx.serialization.SerializationException) {
        throw DownloadException(DownloadError.SERVER)
    }

    private suspend fun get(path: String, query: okhttp3.HttpUrl.Builder.() -> Unit = {}): String = withContext(Dispatchers.IO) {
        try {
            runInterruptible {
                val url = (hub() + path).toHttpUrl().newBuilder().apply(query).build()
                client.newBuilder().callTimeout(15, TimeUnit.SECONDS).build().newCall(Request.Builder().url(url).build()).execute().use { if (it.isSuccessful) it.body.string() else throw refusal(it) }
            }
        } catch (e: IOException) { throw interruption(e) }
    }

    private companion object {
        val SHA256 = Regex("[0-9a-f]{64}")
        /** A phone driven to its last byte stops working, so a download that would only just fit doesn't. */
        const val RESERVE_BYTES = 512L * 1024 * 1024
    }
}
