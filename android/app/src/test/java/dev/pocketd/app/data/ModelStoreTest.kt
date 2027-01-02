package dev.pocketd.app.data

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import com.sun.net.httpserver.HttpExchange
import com.sun.net.httpserver.HttpServer
import dev.pocketd.app.domain.brain.DownloadError
import dev.pocketd.app.domain.brain.DownloadException
import dev.pocketd.app.domain.brain.DownloadProgress
import dev.pocketd.app.domain.brain.ModelRecord
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import java.io.File
import java.net.InetSocketAddress
import java.security.MessageDigest

/** Downloads against a small Hugging Face on this machine: a redirect that names the size and checksum, and a file behind it that can be asked for in parts. */
@RunWith(RobolectricTestRunner::class)
class ModelStoreTest {
    private val context: Context = ApplicationProvider.getApplicationContext()
    private val bytes = ByteArray(900_000) { (it * 31 % 251).toByte() }
    private val model = ModelRecord("tiny", "Tiny", "someone/tiny", "tiny.litertlm", parameters = "1M", quantization = "8-bit", sizeBytes = bytes.size.toLong(), contextLength = 512, license = "MIT")
    private val ranges = mutableListOf<String?>()
    private var answer: (HttpExchange) -> Boolean = { false }
    private var claimed = sha(bytes)
    /** How many bytes to send before hanging up, or all of them. */
    private var cutAfter = Int.MAX_VALUE

    private val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0).apply {
        createContext("/someone/tiny/resolve/main/tiny.litertlm") { x ->
            if (answer(x)) return@createContext
            x.responseHeaders.add("Location", "/cdn/tiny"); x.responseHeaders.add("X-Linked-Size", bytes.size.toString()); x.responseHeaders.add("X-Linked-ETag", "\"$claimed\"")
            x.sendResponseHeaders(302, -1); x.close()
        }
        createContext("/cdn/tiny") { x ->
            val range = x.requestHeaders.getFirst("Range"); ranges += range
            val from = range?.removePrefix("bytes=")?.removeSuffix("-")?.toInt() ?: 0
            x.sendResponseHeaders(if (range == null) 200 else 206, (bytes.size - from).toLong())
            runCatching { x.responseBody.write(bytes, from, minOf(cutAfter, bytes.size - from)); x.responseBody.flush() }
            x.close()
        }
        createContext("/api/models") { x -> val body = """[{"id":"a/Qwen3-0.6B","downloads":3,"siblings":[{"rfilename":"q.litertlm"}]}]""".toByteArray(); ranges += x.requestURI.query; x.sendResponseHeaders(200, body.size.toLong()); x.responseBody.write(body); x.close() }
        start()
    }
    init { org.robolectric.shadows.ShadowStatFs.registerStats(File(context.noBackupFilesDir, "models"), 1_000_000, 900_000, 900_000) }
    private val store = ModelStore(context) { "http://127.0.0.1:${server.address.port}" }

    @After fun close() { server.stop(0) }

    private fun sha(data: ByteArray) = MessageDigest.getInstance("SHA-256").digest(data).joinToString("") { "%02x".format(it) }
    private fun download(progress: MutableList<DownloadProgress> = mutableListOf()) = runBlocking { store.download(model) { progress += it } }
    private fun error(): DownloadError = try { download(); fail("it should not have finished"); DownloadError.SERVER } catch (e: DownloadException) { e.error }

    @Test fun aFinishedDownloadIsEveryByteAndIsListedAfterARestart() {
        val progress = mutableListOf<DownloadProgress>()
        download(progress)
        assertArrayEquals(bytes, store.file(model).readBytes()); assertTrue(store.isInstalled("tiny")); assertEquals(1.0, progress.last().fraction, 0.0)
        assertTrue("a new launch reads it back from the list on disk", ModelStore(context).isInstalled("tiny"))
        store.delete(model); assertFalse(store.isInstalled("tiny")); assertFalse(store.file(model).exists()); assertFalse(ModelStore(context).isInstalled("tiny"))
    }

    @Test fun aDroppedConnectionCarriesOnFromWhatItKept() {
        cutAfter = 300_000
        assertEquals(DownloadError.INTERRUPTED, error())
        val kept = store.keptBytes(model); assertTrue("$kept", kept in 1..300_000); assertFalse("half a file is not a brain", store.isInstalled("tiny"))
        cutAfter = Int.MAX_VALUE; download()
        assertEquals(listOf(null, "bytes=$kept-"), ranges); assertArrayEquals(bytes, store.file(model).readBytes())
    }

    @Test fun aFileThatChangedOnTheServerIsStartedAgain() {
        cutAfter = 300_000; error()
        // The same name with different contents: what was kept is half of something else.
        claimed = "a".repeat(64); cutAfter = Int.MAX_VALUE
        assertEquals("and a checksum that doesn't match is thrown away", DownloadError.DAMAGED, error())
        assertEquals(listOf<String?>(null, null), ranges); assertEquals(0L, store.keptBytes(model)); assertFalse(store.isInstalled("tiny"))
    }

    @Test fun aFullPhoneIsToldBeforeAnythingIsFetched() {
        org.robolectric.shadows.ShadowStatFs.registerStats(File(context.noBackupFilesDir, "models"), 1_000_000, 1_000, 1_000)
        assertEquals(DownloadError.NO_SPACE, error()); assertTrue(ranges.isEmpty())
    }

    @Test fun eachRefusalIsTheOneSomebodyCanActOn() {
        for ((status, expected) in listOf(401 to DownloadError.NEEDS_ACCOUNT, 403 to DownloadError.NEEDS_ACCOUNT, 404 to DownloadError.NOT_FOUND, 500 to DownloadError.SERVER)) {
            answer = { x -> x.sendResponseHeaders(status, -1); x.close(); true }
            assertEquals("$status", expected, error())
        }
        server.stop(0); assertEquals(DownloadError.INTERRUPTED, error())
    }

    @Test fun aListedFileThatHasGoneIsNotABrain() { download(); store.file(model).delete(); assertFalse(ModelStore(context).isInstalled("tiny")) }

    @Test fun aFileAlreadyHereCanBeTakenIn() {
        val pushed = File(context.cacheDir, "pushed").apply { writeBytes(bytes) }
        assertTrue(store.adopt(model, pushed)); assertFalse(pushed.exists()); assertTrue(store.isInstalled("tiny")); assertFalse(store.adopt(model.copy(id = "none"), File(context.cacheDir, "missing")))
    }

    @Test fun searchingAsksOnlyForWhatThisEngineRuns() { assertEquals(listOf("a/Qwen3-0.6B"), runBlocking { store.repositories("qwen & co") }.map { it.id }); assertTrue(ranges.last()!!, "search=qwen & co" in ranges.last()!! && "filter=litert-lm" in ranges.last()!!) }
}
