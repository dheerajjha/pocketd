package dev.pocketd.app.ui

import android.app.ActivityManager
import android.content.Intent
import android.net.Uri
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isFocused
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.junit4.v2.createEmptyComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import dev.pocketd.app.MainActivity
import dev.pocketd.app.PocketdApp
import dev.pocketd.app.service.ServerService
import org.junit.Rule
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** The app itself, on an invented day and with no brain on the phone, which is how most people meet it. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-420dpi")
class AppTest {
    @get:Rule val rule = createEmptyComposeRule()
    private val app = ApplicationProvider.getApplicationContext<PocketdApp>()

    // Robolectric reports zero physical RAM by default. Exercise both hardware paths, with the real budget rules.
    private fun memory(gb: Long) {
        shadowOf(app.getSystemService(ActivityManager::class.java)).setMemoryInfo(ActivityManager.MemoryInfo().apply { totalMem = gb * 1_000_000_000L })
        org.junit.Assert.assertEquals(gb * 1_000_000_000L, app.graph.brains.budget.physicalBytes)
    }

    private fun launch(vararg extras: Pair<String, Any>, link: String? = null): ActivityScenario<MainActivity> {
        val intent = Intent(app, MainActivity::class.java).apply {
            if (link != null) { action = Intent.ACTION_VIEW; data = Uri.parse(link) }
            extras.forEach { (name, value) -> if (value is Boolean) putExtra(name, value) else putExtra(name, value.toString()) }
        }
        return ActivityScenario.launch(intent)
    }

    private fun shows(matcher: SemanticsMatcher) = rule.waitUntil("${matcher.description} to appear", 15_000) { rule.onAllNodes(matcher).fetchSemanticsNodes().isNotEmpty() }
    private fun shows(text: String) = shows(hasText(text, substring = true))
    private fun tap(text: String) { shows(text); rule.onAllNodesWithText(text, substring = true).onFirst().let { runCatching { it.performScrollTo() }; it.performClick() } }

    @Test fun theFirstRunEndsOnTodayAndDoesNotComeBack() {
        memory(8)
        launch().use {
            tap("Get started"); shows("Get Pocketd ready."); tap("Not now"); shows("Connect your day."); tap("Next"); shows("Get your day every morning."); tap("Not now")
            shows("You’re all set."); rule.onNode(hasSetTextAction()).performScrollTo().performTextInput("Sam"); tap("Open Pocketd"); shows("Sam. Your day shows here")
        }
        launch().use { shows("Up next".uppercase()) }
    }

    @Test fun aSmallPhoneStillHasADayWithoutDownloadingABrain() {
        memory(2)
        launch().use { tap("Get started"); shows(app.getString(dev.pocketd.app.R.string.nothing_fits_title)); tap("Continue"); shows("Connect your day.") }
    }

    @Test fun aSmallPhoneShowsTheChatOptionsAndTucksAwayTheLargerModels() {
        memory(3)
        launch("intro" to false, "pro" to false, "open" to "you/brain").use {
            shows("SmolVLM2 500M"); tap("More brains"); shows("SmolLM2 360M")
            assertTrue(rule.onAllNodesWithText("Gemma 4 E2B").fetchSemanticsNodes().isEmpty())
            tap("Too big for this phone."); shows("Gemma 4 E2B"); shows("Gemma 4 E4B")
            assertTrue(rule.onAllNodesWithContentDescription("Download Gemma", substring = true).fetchSemanticsNodes().isEmpty())
        }
    }

    @Test fun tappingTheBoxOnTodayFocusesTheComposerAndConsumesTheTap() {
        launch("intro" to false, "demo" to true).use {
            tap("Ask anything")
            shows(hasSetTextAction() and isFocused())
            assertEquals(null, app.graph.chats.arrival.value)
        }
    }

    @Test fun verifiedFreeSetupOffersProOnceAndDismissingItLeavesToday() {
        memory(8)
        launch("pro" to false).use {
            tap("Get started"); tap("Not now"); tap("Next"); tap("Not now"); tap("Open Pocketd")
            shows("Pay once. Yours for good."); tap("Not now"); shows("UP NEXT")
            assertTrue(app.graph.prefs.introOfferSeen.value)
        }
        launch("pro" to false).use { shows("UP NEXT"); assertTrue(rule.onAllNodesWithText("Pay once. Yours for good.").fetchSemanticsNodes().isEmpty()) }
    }

    @Test fun aPendingDeepLinkIsHonouredWithoutTheSetupOffer() {
        memory(8)
        launch("pro" to false, link = "pocketd://ask").use {
            tap("Get started"); tap("Not now"); tap("Next"); tap("Not now"); tap("Open Pocketd")
            shows("Anything overdue?")
            assertTrue(!app.graph.prefs.introOfferSeen.value)
            assertTrue(rule.onAllNodesWithText("Pay once. Yours for good.").fetchSemanticsNodes().isEmpty())
        }
    }

    @Test fun examplesCannotTakeTheCurrentDraft() {
        launch("intro" to false, "demo" to true, "open" to "ask").use {
            shows("Anything overdue?")
            rule.onNode(hasSetTextAction()).performTextInput("Keep my wording")
            rule.waitUntil(5_000) { app.graph.chats.current.value.draft == "Keep my wording" }
            tap("Anything overdue?")
            shows("Send or clear your draft first.")
            val chat = app.graph.chats.current.value
            assertTrue(chat.turns.isEmpty()); assertEquals("Keep my wording", chat.draft)
        }
    }

    @Test fun aQuestionTheThePhoneCanAnswerNeedsNoBrain() {
        launch("intro" to false, "demo" to true, "open" to "ask").use {
            tap("Anything overdue?"); shows("Submit expenses")
            rule.onNode(hasSetTextAction()).performTextInput("Remind me to feed the cat tomorrow at 8 AM"); rule.onNodeWithContentDescription("Send").performClick(); shows("“Feed the cat” is set for tomorrow at 8:00 AM.")
            tap("Undo"); shows("“Feed the cat” is off your list again.")
            rule.onNode(hasSetTextAction()).performTextInput("Tell me a joke"); rule.onNodeWithContentDescription("Send").performClick(); shows("Choose how Pocketd thinks, and your question is answered as soon as it’s ready.")
        }
    }

    @Test fun whatNeedsProOffersItAndCanBeClosed() {
        launch("intro" to false, "pro" to false, "open" to "you/devices").use {
            rule.waitForIdle(); tap("Allow other devices"); shows("Pay once. Yours for good."); shows("Pocketd Pro isn’t available right now."); tap("Not now")
            rule.waitUntil(5_000) { rule.onAllNodesWithText("Pay once. Yours for good.").fetchSemanticsNodes().isEmpty() }
            shows("Off. Nothing else can reach this phone.")
        }
    }

    @Test fun onlyAnExplicitlyEnabledServerRestartsOnReturn() {
        val graph = app.graph
        val android = shadowOf(app)
        fun starts() = generateSequence { android.nextStartedService }.count { it.component?.className == ServerService::class.java.name }
        graph.pro.force(true)
        graph.serving.refreshPermission()
        assertEquals(0, starts())
        graph.device.serverShouldRun.value = true
        graph.serving.refreshPermission()
        assertEquals(1, starts())
        graph.serving.turnOff()
        graph.serving.refreshPermission()
        assertEquals(0, starts())
        graph.device.serverShouldRun.value = true
        graph.pro.force(false)
        graph.serving.refreshPermission()
        assertEquals(0, starts())
        assertTrue(!graph.device.serverShouldRun.value)
    }

    @Test fun everyPageOpensFromALink() {
        memory(8)
        app.graph.prefs.introDone.value = true
        for ((page, title) in listOf("day" to "Your day", "reminders" to "Nothing on your list.", "sleep" to "Sleep", "activity" to "Activity", "history" to "No conversations yet", "you" to "What Pocketd can see", "you/brain" to "Gemma 4 E2B", "you/brains" to "Search Hugging Face",
            "you/technical" to "Nothing is in memory", "you/requests" to "Nothing has asked yet.", "you/server" to "Reachable from", "you/instructions" to "For example", "you/privacy" to "On-device processing", "you/details" to "The fine print", "you/diagnostics" to "Copy the log", "you/about" to "LiteRT-LM"))
            launch(link = "pocketd://$page").use { shows(hasText(title, substring = true, ignoreCase = true)) }
    }

    @Test fun aLinkToNowhereOpensToday() { app.graph.prefs.introDone.value = true; launch(link = "pocketd://settings/delete").use { shows("UP NEXT") } }
}
