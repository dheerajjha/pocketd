package dev.pocketd.app.notify

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import dev.pocketd.app.graph
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

/** The alarms, and the buttons on a reminder. */
class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val graph = context.graph
        val id = intent.getStringExtra(ID)
        finishing {
            when (intent.action) {
                REMINDERS -> graph.reminders.ring()
                ROUTINES -> graph.routines.catchUp()
                DONE -> if (id != null) graph.reminders.tick(id)
                WIDGETS -> graph.today.refresh()
                SNOOZE -> if (id != null) graph.reminders.snooze(id)
            }
        }
    }

    private fun finishing(work: suspend () -> Unit) = run(goAsync(), work)

    companion object {
        const val REMINDERS = "dev.pocketd.app.REMINDERS"
        const val ROUTINES = "dev.pocketd.app.ROUTINES"
        const val WIDGETS = "dev.pocketd.app.WIDGETS"
        const val DONE = "dev.pocketd.app.DONE"
        const val SNOOZE = "dev.pocketd.app.SNOOZE"
        const val ID = "id"

        /** A broadcast has about ten seconds before Android ends it. */
        internal fun run(pending: BroadcastReceiver.PendingResult, work: suspend () -> Unit) { kotlinx.coroutines.CoroutineScope(kotlinx.coroutines.Dispatchers.Default).launch { try { withTimeoutOrNull(9_000) { work() } } finally { pending.finish() } } }
    }
}

/** Alarms don't survive a restart or an update, and a changed clock or time zone moves what they were set for. */
class RestoreReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val graph = context.graph
        AlarmReceiver.run(goAsync()) {
            graph.reminders.ring()
            graph.routines.catchUp()
            graph.today.refresh()
            // Android lets an app that was serving start its service again once the phone is back on.
            if (intent.action != Intent.ACTION_TIMEZONE_CHANGED && intent.action != Intent.ACTION_TIME_CHANGED && graph.device.serverShouldRun.value) graph.serving.turnOn()
        }
    }
}
