package dev.pocketd.app.ui

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.LocalActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.core.app.ActivityCompat
import androidx.health.connect.client.PermissionController
import dev.pocketd.app.R
import dev.pocketd.app.data.HealthSource
import dev.pocketd.app.domain.chat.AskNotice
import dev.pocketd.app.domain.chat.Source
import dev.pocketd.app.domain.track.Event
import dev.pocketd.app.notify.Notifications

/** The system questions Pocketd ever asks, each at the moment somebody reaches for what it opens. */
interface Connect {
    fun source(source: Source, from: String)
    fun localNetwork()
    fun notifications()
    fun microphone(onAnswer: (Boolean) -> Unit)
}

val LocalConnect = staticCompositionLocalOf<Connect> { error("no permissions host") }

@Composable
fun ConnectHost(content: @Composable () -> Unit) {
    val graph = LocalGraph.current
    val toast = LocalToast.current
    val context = LocalContext.current
    val activity = LocalActivity.current
    /** What the answer is about: "calendar|today". Saved, because the screen can turn while Android is asking. */
    var asking by rememberSaveable { mutableStateOf<String?>(null) }
    var microphone by androidx.compose.runtime.remember { mutableStateOf<((Boolean) -> Unit)?>(null) }
    val calendarOn = stringResource(R.string.connected_named, stringResource(R.string.calendar))
    val healthOn = stringResource(R.string.connected_named, stringResource(R.string.health))
    val healthUnavailable = stringResource(R.string.no_health_here)
    val stillOff = stringResource(R.string.still_off)

    /** Android stops asking after a second no and says nothing about it. Settings is then the only door left. */
    fun blocked(permission: String, wasAsked: Boolean) = wasAsked && activity != null && !ActivityCompat.shouldShowRequestPermissionRationale(activity, permission)

    fun settled(source: Source, granted: Boolean, from: String) {
        graph.today.answered(source, granted, from)
        toast.show(if (!granted) stillOff else if (source == Source.CALENDAR) calendarOn else healthOn)
        // A question was waiting on exactly this.
        if (granted && graph.chats.notice.value == AskNotice.Offer(source)) { graph.track.record(Event.offerAccepted(source.wire)); graph.chats.retry() }
    }

    val runtime = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { answers ->
        val (what, from, before) = (asking ?: return@rememberLauncherForActivityResult).split('|')
        asking = null
        val granted = answers.values.isNotEmpty() && answers.values.any { it }
        val permission = answers.keys.firstOrNull()
        val stuck = !granted && permission != null && blocked(permission, before == "asked")
        when (what) {
            "calendar" -> if (stuck) context.openAppSettings() else settled(Source.CALENDAR, answers[Manifest.permission.READ_CALENDAR] == true, from)
            "network" -> { graph.track.record(Event.permissionResult("local_network", if (granted) "granted" else "denied")); graph.serving.refreshPermission(); if (stuck) context.openAppSettings() }
            "notifications" -> {
                graph.track.record(Event.permissionResult("notifications", if (granted) "granted" else "denied"))
                if (stuck) context.openNotificationSettings() else graph.chats.dismiss(AskNotice.Notifications)
            }
            "microphone" -> { val then = microphone; microphone = null; if (stuck) context.openAppSettings() else then?.invoke(granted) }
        }
    }
    val health = rememberLauncherForActivityResult(PermissionController.createRequestPermissionResultContract()) { granted ->
        val (_, from, before) = (asking ?: return@rememberLauncherForActivityResult).split('|')
        asking = null
        if (granted.isEmpty() && before == "asked") context.openHealthSettings() else settled(Source.HEALTH, granted.isNotEmpty(), from)
    }

    fun ask(what: String, from: String, vararg permissions: String) {
        val before = if (what in graph.device.asked.value) "asked" else "new"
        graph.device.asked.value += what
        graph.track.record(Event.permissionPrompted(if (what == "network") "local_network" else what))
        asking = "$what|$from|$before"
        runtime.launch(arrayOf(*permissions))
    }

    val connect = object : Connect {
        override fun source(source: Source, from: String) {
            when (source) {
                Source.REMINDERS -> Unit
                Source.CALENDAR -> if (graph.calendar.isGranted) settled(Source.CALENDAR, true, from) else ask("calendar", from, *graph.calendar.permissions)
                Source.HEALTH -> when (graph.health.availability) {
                    HealthSource.Availability.NONE -> toast.show(healthUnavailable)
                    HealthSource.Availability.NEEDS_UPDATE -> context.openHealthListing()
                    HealthSource.Availability.READY -> {
                        val focus = graph.chats.requestedHealth?.takeIf { from == "chat_offer" && graph.chats.notice.value == AskNotice.Offer(Source.HEALTH) }
                        val label = focus?.let { "health_${it.name}" } ?: "health"
                        val before = if (label in graph.device.asked.value) "asked" else "new"
                        graph.device.asked.value += label
                        graph.track.record(Event.permissionPrompted("health"))
                        asking = "health|$from|$before"
                        health.launch(focus?.let { setOf(graph.health.permission(it)) } ?: graph.health.permissions)
                    }
                }
            }
        }

        override fun localNetwork() { if (Build.VERSION.SDK_INT >= 37 && !graph.serving.isNetworkAllowed()) ask("network", "", Manifest.permission.ACCESS_LOCAL_NETWORK) }

        override fun notifications() {
            when {
                Notifications.areAllowed(context) -> graph.chats.dismiss(AskNotice.Notifications)
                // Before Android 13 there is no question to ask, only a switch in Settings.
                Build.VERSION.SDK_INT < 33 -> context.openNotificationSettings()
                else -> ask("notifications", "", Manifest.permission.POST_NOTIFICATIONS)
            }
        }

        override fun microphone(onAnswer: (Boolean) -> Unit) { microphone = onAnswer; ask("microphone", "", Manifest.permission.RECORD_AUDIO) }
    }
    CompositionLocalProvider(LocalConnect provides connect, content = content)
}

private fun Context.tryOpen(vararg intents: Intent) {
    for (intent in intents) try { startActivity(if (this is Activity) intent else intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); return } catch (_: ActivityNotFoundException) { }
    android.widget.Toast.makeText(this, R.string.outcome_failed, android.widget.Toast.LENGTH_SHORT).show()
}

fun Context.openAppSettings() = tryOpen(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null)))
fun Context.openNotificationSettings() = tryOpen(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName))
fun Context.openHealthSettings() = tryOpen(Intent("android.health.connect.action.MANAGE_HEALTH_PERMISSIONS").putExtra(Intent.EXTRA_PACKAGE_NAME, packageName), Intent("androidx.health.ACTION_HEALTH_CONNECT_SETTINGS"))
fun Context.openExactAlarmSettings() { if (Build.VERSION.SDK_INT >= 31) tryOpen(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.fromParts("package", packageName, null)), Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM)) }
private fun Context.openHealthListing() = tryOpen(Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=com.google.android.apps.healthdata&url=healthconnect%3A%2F%2Fonboarding")).setPackage("com.android.vending"), Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=com.google.android.apps.healthdata")))
fun Context.openLink(url: String) = tryOpen(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
fun Context.openListing() = tryOpen(Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=dev.pocketd.app")), Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=dev.pocketd.app")))
