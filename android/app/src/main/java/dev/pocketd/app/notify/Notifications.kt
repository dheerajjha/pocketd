package dev.pocketd.app.notify

import android.Manifest
import android.app.Notification
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationChannelCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import dev.pocketd.app.MainActivity
import dev.pocketd.app.R
import dev.pocketd.app.domain.brain.DownloadProgress
import dev.pocketd.app.domain.brain.ModelRecord
import dev.pocketd.app.domain.day.DayReminder
import dev.pocketd.app.domain.routine.Routine
import dev.pocketd.app.domain.routine.Work
import dev.pocketd.app.domain.server.ServeCondition
import dev.pocketd.app.domain.server.Binding
import dev.pocketd.app.domain.server.ServerConfiguration
import dev.pocketd.app.server.ServerState
import dev.pocketd.app.service.ServerService
import java.text.NumberFormat

/** Everything Pocketd says outside itself. A channel for each kind, so somebody can keep the reminders and silence the rest. */
object Notifications {
    const val SERVER_ID = 1
    private const val STOPPED_ID = 2
    const val WRITING_ID = 3
    private const val SERVER = "server"
    private const val DOWNLOADS = "downloads"
    private const val REMINDERS = "reminders"
    private const val ROUTINES = "routines"

    fun createChannels(context: Context) {
        fun channel(id: String, importance: Int, name: Int, description: Int) = NotificationChannelCompat.Builder(id, importance).setName(context.getString(name)).setDescription(context.getString(description)).build()
        NotificationManagerCompat.from(context).createNotificationChannelsCompat(
            listOf(
                channel(REMINDERS, NotificationManagerCompat.IMPORTANCE_HIGH, R.string.channel_reminders, R.string.channel_reminders_about),
                channel(ROUTINES, NotificationManagerCompat.IMPORTANCE_DEFAULT, R.string.channel_routines, R.string.channel_routines_about),
                channel(SERVER, NotificationManagerCompat.IMPORTANCE_LOW, R.string.channel_server, R.string.channel_server_about),
                channel(DOWNLOADS, NotificationManagerCompat.IMPORTANCE_LOW, R.string.channel_downloads, R.string.channel_downloads_about),
            ),
        )
    }

    fun areAllowed(context: Context) = NotificationManagerCompat.from(context).areNotificationsEnabled()

    fun update(context: Context, id: Int, notification: Notification) {
        if (Build.VERSION.SDK_INT < 33 || context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) NotificationManagerCompat.from(context).notify(id, notification)
    }

    private fun open(context: Context, link: String): PendingIntent =
        PendingIntent.getActivity(context, link.hashCode(), Intent(Intent.ACTION_VIEW, Uri.parse("pocketd://$link"), context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

    private fun builder(context: Context, channel: String, link: String) =
        NotificationCompat.Builder(context, channel).setSmallIcon(R.drawable.ic_mark).setColor(context.getColor(R.color.accent)).setContentIntent(open(context, link))

    /** The one that stays while the server is on. It gives the address and says plainly when the phone has stopped answering. */
    fun server(context: Context, state: ServerState, condition: ServeCondition, brain: String?, networkAllowed: Boolean, settings: ServerConfiguration): Notification {
        val (title, text) = when {
            state is ServerState.Failed -> context.getString(R.string.server_failed) to context.getString(if (state.reason == ServerState.Reason.PORT_TAKEN) R.string.port_taken else R.string.server_failed_other)
            condition == ServeCondition.THERMAL -> context.getString(R.string.paused_hot) to context.getString(R.string.paused_hot_about)
            condition == ServeCondition.BATTERY -> context.getString(R.string.paused_battery) to context.getString(R.string.paused_battery_about)
            state is ServerState.Running && settings.binding == Binding.LOOPBACK -> context.getString(R.string.only_this_phone) to "http://$LOOPBACK:${state.port}"
            state is ServerState.Running && !networkAllowed -> context.getString(R.string.only_this_phone) to context.getString(R.string.network_refused_short)
            state is ServerState.Running && state.host == LOOPBACK -> context.getString(R.string.only_this_phone) to context.getString(R.string.no_wifi)
            state is ServerState.Running -> context.getString(R.string.server_on) to "${state.host}:${state.port} · ${brain ?: context.getString(R.string.no_brain_yet)}"
            else -> context.getString(R.string.server_starting) to ""
        }
        val off = PendingIntent.getService(context, 0, Intent(context, ServerService::class.java).setAction(ServerService.ACTION_OFF), PendingIntent.FLAG_IMMUTABLE)
        val detail = if (state is ServerState.Running && condition.isServing && settings.keepAwakeWhileServing) text + "\n" + context.getString(R.string.keep_awake_about) else text
        return builder(context, SERVER, "you/devices").setContentTitle(title).setContentText(text).setStyle(NotificationCompat.BigTextStyle().bigText(detail)).setOngoing(true).setOnlyAlertOnce(true).setShowWhen(false)
            .setCategory(NotificationCompat.CATEGORY_SERVICE).setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .addAction(0, context.getString(R.string.turn_off), off).build()
    }

    private const val LOOPBACK = "127.0.0.1"

    fun stoppedServing(context: Context) = update(
        context, STOPPED_ID,
        builder(context, SERVER, "you/devices").setContentTitle(context.getString(R.string.stopped_serving)).setContentText(context.getString(R.string.stopped_serving_about)).setStyle(NotificationCompat.BigTextStyle().bigText(context.getString(R.string.stopped_serving_about))).setAutoCancel(true).build(),
    )

    fun download(context: Context, model: ModelRecord, progress: DownloadProgress?): Notification {
        val builder = builder(context, DOWNLOADS, "you/brain").setContentTitle(context.getString(R.string.downloading_named, model.displayName)).setOngoing(true).setOnlyAlertOnce(true).setCategory(NotificationCompat.CATEGORY_PROGRESS)
        return if (progress == null) builder.setProgress(0, 0, true).build()
        else builder.setProgress(100, (progress.fraction * 100).toInt(), false).setContentText(NumberFormat.getPercentInstance().format(progress.fraction)).build()
    }

    fun writing(context: Context): Notification = builder(context, ROUTINES, "routines").setContentTitle(context.getString(R.string.writing)).setProgress(0, 0, true).setSilent(true).build()

    fun reminder(context: Context, reminder: DayReminder, due: String?) {
        fun action(name: String) = PendingIntent.getBroadcast(context, (name + reminder.id).hashCode(), Intent(context, AlarmReceiver::class.java).setAction(name).putExtra(AlarmReceiver.ID, reminder.id), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        update(
            context, idFor(reminder.id),
            builder(context, REMINDERS, "reminders").setContentTitle(reminder.title).setContentText(due).setAutoCancel(true).setCategory(NotificationCompat.CATEGORY_REMINDER).setPriority(NotificationCompat.PRIORITY_HIGH)
                // Anyone can read a lock screen. It says a reminder is due there, and which one only once unlocked.
                .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
                .setPublicVersion(builder(context, REMINDERS, "reminders").setContentTitle(context.getString(R.string.reminder_due_private)).build())
                .addAction(0, context.getString(R.string.done), action(AlarmReceiver.DONE)).addAction(0, context.getString(R.string.in_an_hour), action(AlarmReceiver.SNOOZE)).build(),
        )
    }

    fun cancelReminder(context: Context, id: String) = NotificationManagerCompat.from(context).cancel(idFor(id))

    fun routine(context: Context, routine: Routine, title: String, text: String) = update(
        context, idFor(routine.id),
        builder(context, ROUTINES, if (routine.work == Work.Brief) "today" else "routine/${routine.id}").setContentTitle(title).setContentText(text.lineSequence().first()).setStyle(NotificationCompat.BigTextStyle().bigText(text)).setAutoCancel(true)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE).setPublicVersion(builder(context, ROUTINES, "routines").setContentTitle(context.getString(R.string.routines)).build()).build(),
    )

    fun cancelRoutine(context: Context, id: String) = NotificationManagerCompat.from(context).cancel(idFor(id))

    private fun idFor(id: String) = 100_000 + (id.hashCode() and 0xFFFFFF)
}
