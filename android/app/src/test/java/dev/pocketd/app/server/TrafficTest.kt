package dev.pocketd.app.server

import dev.pocketd.app.domain.inference.EchoEngine
import dev.pocketd.app.domain.inference.RequestOrigin
import dev.pocketd.app.domain.server.RequestLog
import dev.pocketd.app.domain.server.ServeCondition
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.flow.take
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.withTimeout
import org.junit.Assert.*
import org.junit.Test

class TrafficTest {
    @Test fun oneInboundPulseAndOnePerPieceInEitherDialect() = runBlocking {
        val brain = EchoEngine(chunkSize = 4)
        TestServer(engine = brain).use { s ->
            for ((path, stream) in listOf("/v1/chat/completions" to true, "/api/chat" to true, "/v1/chat/completions" to false, "/api/chat" to false)) {
                val pulses = mutableListOf<RequestLog.Pulse>()
                val collecting = launch(start = CoroutineStart.UNDISPATCHED) { s.server.log.pulses.take(4).toList(pulses) }
                assertEquals(200, s.send("POST", path, chat("Remind me!", stream)).status)
                withTimeout(3000) { collecting.join() }
                assertEquals(listOf(0, 1, 2, 3), pulses.map { it.pieces })
                assertEquals(listOf(0, 4, 4, 2), pulses.map { it.width })
                assertTrue(pulses.all { it.request == s.server.log.entries.value.first().id })
                assertTrue(pulses.zipWithNext().all { (first, next) -> first.elapsedNanos <= next.elapsedNanos })
                assertTrue(s.server.log.pulses.replayCache.isEmpty())
                assertTrue(brain.lastRequest!!.origin is RequestOrigin.Network)
                assertFalse(brain.lastRequest!!.origin.mayReachPersonalData)
                assertFalse(brain.lastRequest!!.origin.mayWritePersonalData)
            }
        }
    }

    @Test fun aRefusalIsNotTrafficAndBatteryErrorsHaveTheRightShape() = runBlocking {
        TestServer().use { s ->
            val pulses = mutableListOf<RequestLog.Pulse>()
            val job = launch(start = CoroutineStart.UNDISPATCHED) { s.server.log.pulses.toList(pulses) }
            s.server.condition = ServeCondition.BATTERY
            val open = s.send("POST", "/v1/chat/completions", chat("hello", true))
            val ollama = s.send("POST", "/api/chat", chat("hello", true))
            assertEquals("device_battery", open.json.text("error", "type"))
            assertEquals(ServeCondition.BATTERY.message, ollama.json.text("error"))
            for (reply in listOf(open, ollama)) { assertEquals(503, reply.status); assertEquals("300", reply.headers["retry-after"]) }
            assertEquals(401, s.send("POST", "/api/chat", chat("hello", true), key = null).status)
            assertEquals(200, s.send("GET", "/health", key = null).status)
            kotlinx.coroutines.yield()
            job.cancelAndJoin()
            assertTrue(pulses.isEmpty())
        }
    }
}
