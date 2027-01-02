package dev.pocketd.app.server

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.SocketTimeoutException
import java.net.URLDecoder
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread

class HttpRequest(
    val method: String,
    val path: String,
    val query: Map<String, String>,
    private val headers: Map<String, String>,
    val body: ByteArray,
    /** Whoever opened the socket. Never `X-Forwarded-For`: nothing stands in front of a phone, so that header is only text the caller chose. */
    val peerAddress: String?,
) {
    fun header(name: String): String? = headers[name.lowercase()]
    fun copy(body: ByteArray) = HttpRequest(method, path, query, headers, body, peerAddress)
}

fun interface ResponseSink { suspend fun write(bytes: ByteArray) }

class HttpResponse(
    val status: Int,
    val headers: Map<String, String> = emptyMap(),
    val body: ByteArray = ByteArray(0),
    /** Set for a body written as it is made. It is cancelled the moment the client has gone. */
    val stream: (suspend (ResponseSink) -> Unit)? = null,
    /** A disconnect can also win the race before the body and its finally block are entered. */
    val abandoned: (() -> Unit)? = null,
) {
    companion object {
        private val reasons = mapOf(
            200 to "OK", 204 to "No Content", 400 to "Bad Request", 401 to "Unauthorized", 403 to "Forbidden", 404 to "Not Found",
            405 to "Method Not Allowed", 408 to "Request Timeout", 413 to "Content Too Large", 431 to "Request Header Fields Too Large",
            500 to "Internal Server Error", 501 to "Not Implemented", 503 to "Service Unavailable",
        )
        fun reason(status: Int) = reasons[status] ?: "Status"
    }
}

/**
 * A small HTTP/1.1 server on plain sockets: keep-alive, chunked bodies both ways, and knowing at once when a client has
 * hung up. One thread waits on each connection, which is nothing for the handful of devices a phone serves.
 *
 * A reply may take minutes to start, so nothing here times out a connection for being quiet while it is being answered.
 * [stallMillis] is only for a client that has stopped reading what it asked for.
 */
class HttpServer(
    private val address: InetAddress?,
    private val port: Int,
    private val stallMillis: Long,
    private val onClosed: () -> Unit = {},
    private val handler: suspend (HttpRequest) -> HttpResponse,
) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val open = ConcurrentHashMap.newKeySet<Socket>()
    private val connections = AtomicInteger()
    private var listener: ServerSocket? = null
    @Volatile private var stopping = false

    val isListening get() = listener?.let { it.isBound && !it.isClosed } == true

    /** Binds and starts answering. Returns the port in use, which the system picks when asked for port 0. */
    fun start(): Int {
        val socket = ServerSocket()
        socket.reuseAddress = true
        try {
            socket.bind(InetSocketAddress(address, port), 50)
        } catch (e: IOException) {
            socket.close()
            throw e
        }
        listener = socket
        thread(name = "pocketd-accept", isDaemon = true) {
            while (true) {
                val client = try { socket.accept() } catch (_: IOException) { break }
                if (connections.get() >= MAX_CONNECTIONS) { runCatching { client.close() }; continue }
                connections.incrementAndGet()
                open += client
                thread(name = "pocketd-client", isDaemon = true) {
                    try { serve(client) } catch (_: IOException) { } finally {
                        open -= client
                        connections.decrementAndGet()
                        runCatching { client.close() }
                    }
                }
            }
            if (!stopping) onClosed()
        }
        return socket.localPort
    }

    fun stop() {
        stopping = true
        runCatching { listener?.close() }
        scope.cancel()
        open.forEach { runCatching { it.close() } }
    }

    private fun serve(socket: Socket) {
        socket.tcpNoDelay = true
        socket.keepAlive = true
        val input = BufferedInputStream(socket.getInputStream(), 16 * 1024)
        val output = socket.getOutputStream()
        val peer = socket.inetAddress?.hostAddress?.substringBefore('%')?.removePrefix("::ffff:")
        while (!stopping) {
            socket.soTimeout = IDLE_MILLIS
            val read = try { readRequest(socket, input, output, peer) } catch (_: SocketTimeoutException) { return } ?: return
            val request = when (read) {
                is Parsed.Bad -> { writeHead(output, read.status, mapOf("Content-Length" to "0", "Connection" to "close")); output.flush(); return }
                is Parsed.Good -> read.request
            }
            if (!respond(socket, input, output, request, read.keepAlive)) return
        }
    }

    /** Answers while watching for the client to leave. Returns whether the connection can carry another request. */
    private fun respond(socket: Socket, input: BufferedInputStream, output: OutputStream, request: HttpRequest, keepAlive: Boolean): Boolean {
        val writer = Writer(output)
        var completed = false
        val job: Job = scope.launch {
            val response = try { handler(request) } catch (e: CancellationException) { throw e } catch (_: Exception) { HttpResponse(500) }
            val headOnly = request.method == "HEAD"
            val headers = LinkedHashMap(response.headers)
            if (!keepAlive) headers["Connection"] = "close" else headers.putIfAbsent("Connection", "keep-alive")
            if (response.stream != null && !headOnly) {
                headers["Transfer-Encoding"] = "chunked"
                try { writer.write { writeHead(it, response.status, headers) } }
                catch (e: CancellationException) { response.abandoned?.invoke(); throw e }
                response.stream.invoke { bytes ->
                    if (bytes.isNotEmpty()) writer.write {
                        it.write(Integer.toHexString(bytes.size).toByteArray()); it.write(CRLF); it.write(bytes); it.write(CRLF)
                    }
                }
                writer.write { it.write("0\r\n\r\n".toByteArray()) }
            } else {
                if (response.status != 204) headers["Content-Length"] = response.body.size.toString()
                writer.write { writeHead(it, response.status, headers); if (!headOnly) it.write(response.body) }
            }
            completed = true
        }
        // The next thing to arrive is either another request or the end of the connection. End of input while an answer
        // is being made means nobody is waiting for it, and a phone shouldn't generate for a closed tab.
        socket.soTimeout = WATCH_MILLIS
        while (job.isActive) {
            input.mark(1)
            try {
                if (input.read() < 0) { job.cancel(CancellationException("client left")); break }
                input.reset()
                joinBlocking(job)
            } catch (_: SocketTimeoutException) {
                if (writer.stalledFor() > stallMillis) { runCatching { socket.close() }; job.cancel() }
            } catch (_: IOException) {
                job.cancel(CancellationException("client left"))
                break
            }
        }
        joinBlocking(job)
        return completed && keepAlive && !socket.isClosed
    }

    private fun joinBlocking(job: Job) {
        val done = java.util.concurrent.CountDownLatch(1)
        job.invokeOnCompletion { done.countDown() }
        done.await()
    }

    /** Remembers when a write began, because one blocked on a client that stopped reading can't be interrupted any other way. */
    private class Writer(private val output: OutputStream) {
        @Volatile private var since = 0L
        fun stalledFor() = since.let { if (it == 0L) 0L else (System.nanoTime() - it) / 1_000_000 }
        fun write(block: (OutputStream) -> Unit) {
            since = System.nanoTime()
            try {
                block(output)
                output.flush()
            } catch (e: IOException) {
                throw CancellationException("client left", e)
            } finally {
                since = 0L
            }
        }
    }

    private sealed interface Parsed {
        val keepAlive: Boolean
        class Good(val request: HttpRequest, override val keepAlive: Boolean) : Parsed
        class Bad(val status: Int) : Parsed { override val keepAlive get() = false }
    }

    private fun readRequest(socket: Socket, input: InputStream, output: OutputStream, peer: String?): Parsed? {
        val first = readLine(input, IDLE_MILLIS.toLong()) ?: return null
        val parts = first.split(' ')
        if (parts.size != 3 || !parts[2].startsWith("HTTP/1.")) return Parsed.Bad(400)
        socket.soTimeout = REQUEST_MILLIS
        val headers = HashMap<String, String>()
        var budget = MAX_HEAD
        while (true) {
            val line = readLine(input, REQUEST_MILLIS.toLong()) ?: return null
            if (line.isEmpty()) break
            budget -= line.length
            if (budget < 0 || headers.size > 100) return Parsed.Bad(431)
            val colon = line.indexOf(':')
            if (colon <= 0) return Parsed.Bad(400)
            headers[line.substring(0, colon).trim().lowercase()] = line.substring(colon + 1).trim()
        }
        if (headers["expect"].equals("100-continue", ignoreCase = true)) { output.write("HTTP/1.1 100 Continue\r\n\r\n".toByteArray()); output.flush() }
        val body = if (headers["transfer-encoding"]?.contains("chunked", ignoreCase = true) == true) {
            readChunked(input) ?: return Parsed.Bad(413)
        } else {
            val length = headers["content-length"]?.let { it.toLongOrNull() ?: return Parsed.Bad(400) } ?: 0
            if (length < 0) return Parsed.Bad(400)
            if (length > MAX_BODY) return Parsed.Bad(413)
            readFully(input, length.toInt()) ?: return null
        }
        val target = parts[1].substringBefore('#')
        val query = target.substringAfter('?', "").split('&').filter { it.isNotEmpty() }.associate { decode(it.substringBefore('=')) to decode(it.substringAfter('=', "")) }
        val path = decode(target.substringBefore('?').replace("+", "%2B")).ifEmpty { "/" }
        val wantsClose = headers["connection"]?.contains("close", ignoreCase = true) == true
        return Parsed.Good(HttpRequest(parts[0].uppercase(), path, query, headers, body, peer), parts[2] == "HTTP/1.1" && !wantsClose)
    }

    private fun decode(text: String) = try { URLDecoder.decode(text, "UTF-8") } catch (_: IllegalArgumentException) { text }

    private fun readLine(input: InputStream, withinMillis: Long): String? {
        val line = ByteArrayOutputStream(128)
        val deadline = System.nanoTime() + withinMillis * 1_000_000
        while (true) {
            val b = input.read()
            if (b < 0) return null
            if (b == '\n'.code) break
            if (b != '\r'.code) line.write(b)
            if (line.size() > MAX_HEAD || System.nanoTime() > deadline) return null
        }
        return line.toString("ISO-8859-1")
    }

    private fun readFully(input: InputStream, length: Int): ByteArray? {
        val out = ByteArray(length)
        var at = 0
        while (at < length) {
            val n = input.read(out, at, length - at)
            if (n < 0) return null
            at += n
        }
        return out
    }

    private fun readChunked(input: InputStream): ByteArray? {
        val out = ByteArrayOutputStream()
        while (true) {
            val size = readLine(input, REQUEST_MILLIS.toLong())?.substringBefore(';')?.trim()?.toIntOrNull(16) ?: return null
            if (size == 0) { while (!readLine(input, REQUEST_MILLIS.toLong()).isNullOrEmpty()) { /* trailers */ }; return out.toByteArray() }
            if (size < 0 || out.size().toLong() + size > MAX_BODY) return null
            out.write(readFully(input, size) ?: return null)
            readLine(input, REQUEST_MILLIS.toLong())
        }
    }

    private fun writeHead(output: OutputStream, status: Int, headers: Map<String, String>) {
        val head = StringBuilder("HTTP/1.1 $status ${HttpResponse.reason(status)}\r\n")
        headers.forEach { (name, value) -> head.append(name).append(": ").append(value.replace("\r", "").replace("\n", "")).append("\r\n") }
        output.write(head.append("\r\n").toString().toByteArray(Charsets.ISO_8859_1))
    }

    private companion object {
        val CRLF = "\r\n".toByteArray()
        const val MAX_CONNECTIONS = 48
        const val MAX_HEAD = 32 * 1024
        /** Several photos as base64, and no more: the body is held in memory beside the brain. */
        const val MAX_BODY = 40L * 1024 * 1024
        const val IDLE_MILLIS = 75_000
        const val REQUEST_MILLIS = 20_000
        const val WATCH_MILLIS = 250
    }
}
