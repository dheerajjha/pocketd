package dev.pocketd.app.domain

import dev.pocketd.app.domain.server.ClientSnippets
import dev.pocketd.app.domain.server.PairedAtStore
import dev.pocketd.app.domain.server.PairingSession
import dev.pocketd.app.domain.server.PairingSession.Ending
import dev.pocketd.app.domain.server.PairingSession.Outcome
import dev.pocketd.app.domain.server.RequestLog
import dev.pocketd.app.domain.server.RequestLogEntry
import dev.pocketd.app.domain.server.ServeCondition
import dev.pocketd.app.domain.server.ServerConfiguration
import dev.pocketd.app.domain.server.ThermalLevel
import dev.pocketd.app.domain.server.ThermalTolerance
import dev.pocketd.app.domain.server.WireJson
import dev.pocketd.app.domain.track.RequestObserver
import kotlinx.serialization.encodeToString
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PairingTest {
    private var now = 1_000_000L
    private class Memory : PairedAtStore { var at: Long? = null; override fun read() = at; override fun write(at: Long) { this.at = at } }
    private val memory = Memory()
    private val session = PairingSession(memory) { now }

    @Test fun theRightCodeWorksOnce() {
        val code = session.open()
        assertTrue(Regex("\\d{6}").matches(code))
        assertEquals(Outcome.Paired, session.redeem(code, "10.0.0.2"))
        assertEquals(Outcome.Expired, session.redeem(code, "10.0.0.2"))
        assertEquals(Ending.PAIRED, session.state.value.ending)
        assertEquals(now, memory.at)
        assertTrue("a new launch remembers that something paired", PairingSession(memory).state.value.hasPaired)
    }

    @Test fun fiveWrongTriesCloseIt() {
        val code = session.open()
        val wrong = if (code == "000000") "111111" else "000000"
        for (left in 4 downTo 1) assertEquals(Outcome.WrongCode(left), session.redeem(wrong, "10.0.0.9"))
        assertEquals(Outcome.Expired, session.redeem(wrong, "10.0.0.9"))
        assertEquals(Outcome.Expired, session.redeem(code, "10.0.0.9"))
        assertEquals(Ending.TOO_MANY_TRIES, session.state.value.ending)
        assertEquals("10.0.0.9", session.state.value.lastFailureAddress)
    }

    @Test fun aCodeLastsTenMinutes() {
        val code = session.open()
        now += 599_999; assertTrue(session.state.value.isLive(now))
        now += 1; assertFalse(session.state.value.isLive(now))
        assertEquals(Outcome.Expired, session.redeem(code, null))
        assertEquals(Ending.EXPIRED, session.state.value.ending)
        session.open(); assertNull("a new code starts clean", session.state.value.ending)
    }
}

class ServeConditionTest {
    private fun at(heat: ThermalLevel = ThermalLevel.NOMINAL, battery: Double = 0.8, charging: Boolean = false, floor: Double = 0.15, was: ServeCondition = ServeCondition.OK, tolerance: ThermalTolerance = ThermalTolerance.PAUSES_WHEN_HOT) = ServeCondition.evaluate(heat, tolerance, battery, charging, floor, was)

    @Test fun aHotPhoneStopsAndHasToCoolRightDown() {
        assertEquals(ServeCondition.OK, at(ThermalLevel.FAIR))
        assertEquals(ServeCondition.THERMAL, at(ThermalLevel.SERIOUS))
        assertEquals("still warm, still paused", ServeCondition.THERMAL, at(ThermalLevel.FAIR, was = ServeCondition.THERMAL))
        assertEquals(ServeCondition.OK, at(ThermalLevel.NOMINAL, was = ServeCondition.THERMAL))
    }

    @Test fun howHotIsTooHotIsTheOwnersChoice() {
        assertEquals(ServeCondition.OK, at(ThermalLevel.SERIOUS, tolerance = ThermalTolerance.PAUSES_ONLY_WHEN_CRITICAL))
        assertEquals(ServeCondition.THERMAL, at(ThermalLevel.CRITICAL, tolerance = ThermalTolerance.PAUSES_ONLY_WHEN_CRITICAL))
        assertEquals(ServeCondition.OK, at(ThermalLevel.CRITICAL, tolerance = ThermalTolerance.NEVER))
    }

    @Test fun aLowBatteryStopsUntilItIsFivePointsHigherOrCharging() {
        assertEquals(ServeCondition.OK, at(battery = 0.15))
        assertEquals(ServeCondition.BATTERY, at(battery = 0.14))
        assertEquals(ServeCondition.BATTERY, at(battery = 0.19, was = ServeCondition.BATTERY))
        assertEquals(ServeCondition.OK, at(battery = 0.20, was = ServeCondition.BATTERY))
        assertEquals(ServeCondition.OK, at(battery = 0.02, charging = true))
        assertEquals("a floor of nothing never pauses", ServeCondition.OK, at(battery = 0.01, floor = 0.0))
        assertEquals("a level nobody can read pauses nothing", ServeCondition.OK, at(battery = -1.0))
    }

    @Test fun heatIsSaidFirst() { assertEquals(ServeCondition.THERMAL, at(ThermalLevel.CRITICAL, battery = 0.01)) }
}

class ConfigurationTest {
    @Test fun itStartsLockedOnOllamasPortAndAnsweringOneAtATime() {
        val fresh = ServerConfiguration()
        assertEquals(11434, fresh.port); assertTrue(fresh.requiresAuth); assertEquals(1, fresh.maxConcurrentRequests)
        assertTrue(Regex("pk-[a-z0-9]{32}").matches(fresh.apiKey))
        assertNotEquals(fresh.apiKey, ServerConfiguration().apiKey)
    }

    @Test fun itSurvivesBeingWrittenDownAndReadsOneFromAnOlderBuild() {
        val changed = ServerConfiguration(port = 8080, requiresAuth = false, thermalTolerance = ThermalTolerance.NEVER, pauseBelowBattery = 0.3)
        assertEquals(changed, WireJson.decodeFromString<ServerConfiguration>(WireJson.encodeToString(changed)))
        assertEquals(4096, WireJson.decodeFromString<ServerConfiguration>("""{"port":9000,"apiKey":"pk-old","somethingNew":true}""").maxContextTokens)
    }
}

class RequestWordsTest {
    private fun entry(path: String, status: Int = 200, seconds: Double? = null, tokens: Int? = null) = RequestLogEntry(method = "POST", path = path, clientAddress = "10.0.0.2", status = status, seconds = seconds, completionTokens = tokens)

    @Test fun eachRequestIsNamedForWhatItWas() {
        for ((path, kind) in listOf("/v1/chat/completions" to RequestLogEntry.Kind.QUESTION, "/api/generate" to RequestLogEntry.Kind.QUESTION, "/pair" to RequestLogEntry.Kind.PAIRING, "/" to RequestLogEntry.Kind.CHAT_PAGE, "/health" to RequestLogEntry.Kind.STATUS_CHECK,
            "/api/pull" to RequestLogEntry.Kind.BRAIN_DOWNLOAD, "/api/search" to RequestLogEntry.Kind.BRAIN_SEARCH, "/v1/models/x" to RequestLogEntry.Kind.BRAIN_LIST, "/api/tags" to RequestLogEntry.Kind.BRAIN_LIST, "/v1/embeddings" to RequestLogEntry.Kind.UNSUPPORTED, "/favicon.ico" to RequestLogEntry.Kind.OTHER)) assertEquals(path, kind, entry(path).kind)
    }

    @Test fun andForHowItEnded() {
        for ((status, outcome) in listOf(0 to RequestLogEntry.Outcome.ANSWERING, 200 to RequestLogEntry.Outcome.ANSWERED, 400 to RequestLogEntry.Outcome.NOT_UNDERSTOOD, 401 to RequestLogEntry.Outcome.WRONG_KEY, 404 to RequestLogEntry.Outcome.NOT_FOUND, 413 to RequestLogEntry.Outcome.TOO_LONG,
            RequestLogEntry.CLIENT_CLOSED to RequestLogEntry.Outcome.STOPPED_EARLY, 501 to RequestLogEntry.Outcome.NOT_SUPPORTED, 503 to RequestLogEntry.Outcome.BUSY, 500 to RequestLogEntry.Outcome.FAILED)) assertEquals("$status", outcome, entry("/api/chat", status).outcome)
        assertEquals(RequestLogEntry.Outcome.PAIRED, entry("/pair").outcome)
        assertEquals(RequestLogEntry.Outcome.WRONG_CODE, entry("/pair", 403).outcome)
    }

    @Test fun speedNeedsBothWordsAndTime() { assertEquals(10.0, entry("/api/chat", seconds = 2.0, tokens = 20).tokensPerSecond!!, 0.0); assertNull(entry("/api/chat", seconds = 0.0, tokens = 20).tokensPerSecond); assertNull(entry("/api/chat").tokensPerSecond) }

    @Test fun theLogKeepsTheNewestAndForgetsTheRest() {
        val log = RequestLog(3)
        repeat(5) { log.record(entry("/$it")) }
        assertEquals(listOf("/4", "/3", "/2"), log.entries.value.map { it.path })
        log.update(log.entries.value[0].id) { it.copy(status = 500) }
        assertEquals(500, log.entries.value[0].status)
        log.clear(); assertTrue(log.entries.value.isEmpty())
    }
}

class SnippetTest {
    @Test fun openAiAppsGetThePathTheyNeedAndOllamaAppsDont() {
        val snippets = ClientSnippets.all("http://10.0.0.7:11434", "pk-abc", "gemma-4-e2b").associateBy { it.id }
        for (id in listOf("curl", "python", "javascript")) { assertTrue(id, "http://10.0.0.7:11434/v1/chat/completions" in snippets.getValue(id).body); assertTrue(id, "Bearer pk-abc" in snippets.getValue(id).body); assertTrue(id, "gemma-4-e2b" in snippets.getValue(id).body) }
        assertTrue("http://10.0.0.7:11434\n" in snippets.getValue("open-webui").body)
        assertFalse("Bearer" in ClientSnippets.all("http://10.0.0.7:11434", null, "x").joinToString { it.body })
    }
}

class RequestObserverTest {
    private fun entry(path: String, address: String?, status: Int = 200, completed: Boolean = true) = RequestLogEntry(method = "POST", path = path, clientAddress = address, status = status, generationCompleted = completed)

    @Test fun oneEventForEachFinishedAnswerAndWhetherAnotherDeviceAsked() {
        val observer = RequestObserver()
        val laptop = entry("/api/chat", "192.168.1.9"); val here = entry("/v1/chat/completions", "::ffff:127.0.0.1")
        assertEquals(setOf(true to "ollama", false to "openai"), observer.finished(listOf(laptop, here)).toSet())
        assertTrue("the same rows again are not news", observer.finished(listOf(laptop, here)).isEmpty())
    }

    @Test fun aTwoHundredIsNotEnough() {
        val observer = RequestObserver()
        assertTrue(observer.finished(listOf(entry("/api/chat", "192.168.1.9", completed = false), entry("/api/chat", "192.168.1.9", 503), entry("/health", "192.168.1.9"), entry("/api/chat", null))).isEmpty())
        val running = entry("/api/chat", "192.168.1.9", status = 0, completed = false)
        assertTrue(observer.finished(listOf(running)).isEmpty())
        assertEquals("counted once it has ended", 1, observer.finished(listOf(running.copy(status = 200, generationCompleted = true))).size)
    }
}
