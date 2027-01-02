package dev.pocketd.app.ui

import android.app.Notification
import android.content.Context
import androidx.test.core.app.ApplicationProvider
import dev.pocketd.app.R
import dev.pocketd.app.domain.server.Binding
import dev.pocketd.app.domain.server.ServeCondition
import dev.pocketd.app.domain.server.ServerConfiguration
import dev.pocketd.app.notify.Notifications
import dev.pocketd.app.server.ServerState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class NotificationTest {
    private val app = ApplicationProvider.getApplicationContext<Context>()
    private val state = ServerState.Running("192.0.2.37", 11434)
    private fun notification(settings: ServerConfiguration = ServerConfiguration(), allowed: Boolean = true, condition: ServeCondition = ServeCondition.OK) =
        Notifications.server(app, state, condition, "SmolLM2 360M", allowed, settings)

    @Test fun servingShowsTheAddressAndTheBrainThenTheCostOnExpansion() {
        val active = notification()
        val short = "192.0.2.37:11434 · SmolLM2 360M"
        assertEquals(short, active.extras.getCharSequence(Notification.EXTRA_TEXT))
        assertEquals("$short\n${app.getString(R.string.keep_awake_about)}", active.extras.getCharSequence(Notification.EXTRA_BIG_TEXT))
        assertEquals(app.getString(R.string.turn_off), active.actions.single().title)
        val asleep = notification(ServerConfiguration(keepAwakeWhileServing = false))
        assertEquals(short, asleep.extras.getCharSequence(Notification.EXTRA_BIG_TEXT))
    }

    @Test fun aLocalOrPausedServerNeverAdvertisesALanAddressAsReady() {
        for (note in listOf(notification(allowed = false), notification(ServerConfiguration(binding = Binding.LOOPBACK)),
            notification(condition = ServeCondition.BATTERY), notification(condition = ServeCondition.THERMAL))) {
            assertFalse(note.extras.getCharSequence(Notification.EXTRA_BIG_TEXT).toString().contains(state.host))
            assertTrue(note.extras.getCharSequence(Notification.EXTRA_TITLE) != app.getString(R.string.server_on))
        }
    }
}
