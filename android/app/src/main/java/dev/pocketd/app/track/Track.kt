package dev.pocketd.app.track

import android.content.Context
import android.util.Log
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.edit
import com.mixpanel.android.mpmetrics.MixpanelAPI
import dev.pocketd.app.BuildConfig
import dev.pocketd.app.data.Setting
import dev.pocketd.app.domain.chat.AnswerReport
import dev.pocketd.app.domain.server.RequestLogEntry
import dev.pocketd.app.domain.track.Event
import dev.pocketd.app.domain.track.RequestObserver
import dev.pocketd.app.domain.track.Schema
import org.json.JSONObject
import java.util.concurrent.TimeUnit

/**
 * Usage data, on until somebody turns it off in You › Privacy. Debug builds only write events to the log and never
 * create the Mixpanel client, so nothing a developer or a test does is counted as a person.
 */
class Track(private val context: Context) {
    private val prefs = context.getSharedPreferences("track", Context.MODE_PRIVATE)
    private val sendsFor = BuildConfig.MIXPANEL_TOKEN.takeIf { !BuildConfig.DEBUG && it.isNotEmpty() }
    private var sink: MixpanelAPI? = null
    private val requests = RequestObserver()
    private val installedAt = prefs.getLong("installed_at", 0).takeIf { it > 0 } ?: System.currentTimeMillis().also { prefs.edit { putLong("installed_at", it) } }
    /** An event about something that began before the switch last moved is dropped, so turning it on never sends the past. */
    private var sendsFrom = 0L

    var plan: String = "unknown"
    var isDark: Boolean? = null
    var fontScale: Float? = null

    val sharing = Setting(prefs.getBoolean("share_usage_data", true)) { on ->
        prefs.edit { putBoolean("share_usage_data", on) }
        sendsFrom = System.currentTimeMillis()
        // Opting out also throws away what is still waiting on disk, and the identifier with it.
        if (on) connect() else { sink?.optOutTracking(); sink = null }
    }

    init {
        if (sharing.value) connect()
        record(Event.appOpened(prefs.getBoolean("first_launch", true)))
        prefs.edit { putBoolean("first_launch", false) }
    }

    private fun connect() {
        val token = sendsFor ?: return
        sink = MixpanelAPI.getInstance(context, token, false).also { if (it.hasOptedOutTracking()) it.optInTracking() }
    }

    fun record(event: Event) {
        if (!sharing.value) return
        val safe = Schema.safeProperties(event)
        val properties = safe + surroundings()
        if (BuildConfig.DEBUG) Log.d("Track", "${event.name} $safe")
        sink?.track(event.name, JSONObject(properties))
    }

    fun answered(report: AnswerReport, startedAt: Long) { if (startedAt >= sendsFrom) record(Event.answerFinished(report)) }

    /** The first answer to another device is what this app is for, and it is counted once ever. */
    fun observe(entries: List<RequestLogEntry>) {
        for ((external, dialect) in requests.finished(entries.filter { it.at >= sendsFrom })) {
            record(Event.clientConnected(external, dialect))
            if (external && sharing.value && !prefs.getBoolean("first_value", false)) {
                prefs.edit { putBoolean("first_value", true) }
                record(Event.firstValueReached((System.currentTimeMillis() - installedAt) / 1000.0))
            }
        }
    }

    private fun surroundings(): Map<String, Any> = buildMap {
        put("platform", "android")
        put("install_env", if (BuildConfig.DEBUG) "debug" else "play_store")
        put("plan", plan)
        if (plan != "unknown") put("is_pro", plan == "lifetime")
        put("appearance", when (isDark) { null -> "unknown"; true -> "dark"; false -> "light" })
        put("dynamic_type", fontScale.let { when { it == null -> "unknown"; it < 1.3f -> "standard"; it < 1.6f -> "large"; else -> "accessibility" } })
        val allowed = NotificationManagerCompat.from(context).areNotificationsEnabled()
        put("notification_status", if (allowed) "authorized" else "denied")
        put("notifications_authorised", allowed)
        put("install_age_days", Schema.installAge(TimeUnit.MILLISECONDS.toDays(maxOf(0, System.currentTimeMillis() - installedAt))))
    }
}
