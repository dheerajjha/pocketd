package dev.pocketd.app.domain

import dev.pocketd.app.domain.chat.AnswerReport
import dev.pocketd.app.domain.track.Event
import dev.pocketd.app.domain.track.Schema
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File

class TrackTest {
    private val all = listOf(
        Event.appForegrounded(), Event.appOpened(true), Event.screenViewed(Event.Screen.TODAY), Event.firstValueReached(1.0), Event.featureUsed("deep_link", "link"), Event.paywallViewed("laptop"), Event.planSelected(), Event.restoreStarted(), Event.restoreCompleted("restored"),
        Event.permissionPrompted("calendar"), Event.permissionResult("calendar", "granted"), Event.settingChanged("keep_awake", true), Event.shareUsed("address"), Event.errorShown("server", -1), Event.onboardingStep("meet"), Event.onboardingCompleted("finished"), Event.downloadStarted("m", 1), Event.downloadCompleted("m", 1.0),
        Event.downloadCancelled("m", 5), Event.downloadFailed("m", "offline"), Event.loadSucceeded("m", "8gb", 1), Event.loadFailed("m", "8gb", "other"), Event.chatMessageSent("m"), Event.answerFinished(AnswerReport("m", "succeeded", "none", "none", 1, 2, "none")), Event.serverStarted(), Event.serverStopped(1.0), Event.clientConnected(true, "ollama"),
        Event.clientConnected(false, "openai"), Event.abilityEnabled("calendar", "today"), Event.abilityDisabled("calendar"), Event.offerShown("calendar"), Event.offerAccepted("calendar"), Event.taskRan("brief", "foreground"), Event.taskLapsed("brief"), Event.briefGenerated(true, 1), Event.briefReadAloud(), Event.voiceAskUsed(), Event.answerFeedback(true),
        Event.routineCreated("custom"), Event.tileTapped("due"),
    ) + listOf("started", "completed", "cancelled", "pending", "failed").map(Event::purchase) + Event.Offer.entries.map { Event.offer(it, "onboarding") }

    @Test fun noEventHasSomewhereToPutAQuestionAnAnswerOrAnAddress() {
        assertEquals("custom", Schema.safeProperties(Event.downloadStarted("publisher-custom-model-filename", 1))["model_id"])
        assertEquals("smollm2-360m", Schema.safeProperties(Event.chatMessageSent("smollm2-360m"))["model_id"])
        for (event in all) assertTrue("${event.name}: ${event.properties.keys}", (event.properties.keys intersect Schema.forbidden).isEmpty())
        assertTrue((Schema.context intersect Schema.forbidden).isEmpty())
    }

    /** One chart covers both apps only while the names are the same, so the iPhone app's own source is the reference. */
    @Test fun everyNameIsOneTheIPhoneAppUses() {
        val source = File("../../Sources/PocketdKit/Analytics/AnalyticsEvent.swift")
        assumeTrue("not in the monorepo", source.exists())
        val known = Regex("case \\.\\w+(?:, \\.\\w+)*: \"([a-z_]+)\"").findAll(source.readText() + File(source.parentFile, "ProductAnalytics.swift").readText()).map { it.groupValues[1] }.toSet()
        assertEquals(emptySet<String>(), all.map { it.name }.toSet() - known)
    }

    @Test fun ramAndAgeAreBucketsAndNeverNumbers() {
        val gb = 1_073_741_824L
        assertEquals(listOf("3gb", "4gb", "6gb", "8gb", "12gb", "16gb_plus"), listOf(3, 4, 6, 8, 12, 16).map { Schema.ramClass(it * gb) })
        assertEquals(listOf("day_0", "days_1_6", "days_7_29", "days_30_89", "days_90_plus"), listOf(0L, 6L, 29L, 89L, 400L).map(Schema::installAge))
    }

    @Test fun evenCrashLocationsAreNoLongerCollected() {
        val sources = File("src/main/java").walkTopDown().filter { it.extension == "kt" }.joinToString("\n") { it.readText() }
        assertFalse(Regex("setDefaultUncaughtExceptionHandler|getHistoricalProcessExitReasons|crash_frames|app_crashed|app_hang|app_exits").containsMatchIn(sources))
    }

    @Test fun noProcessExitIsReported() {
        assertFalse(all.any { it.name.contains("exit") || it.properties.keys.any { key -> key.startsWith("fg_") || key.startsWith("bg_") } })
        assertEquals("onboarding", Event.paywallViewed("onboarding").properties["placement"])
        assertEquals(true, Event.offer(Event.Offer.RECOVERED, "laptop").properties["retry"])
    }
}
