package dev.pocketd.app.data

import android.content.Context
import android.content.SharedPreferences
import androidx.core.content.edit
import dev.pocketd.app.domain.server.PairedAtStore
import dev.pocketd.app.domain.server.ServerConfiguration
import dev.pocketd.app.domain.server.WireJson
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.encodeToString
import java.time.LocalDateTime

/** One stored value a screen can watch. */
class Setting<T>(initial: T, private val write: (T) -> Unit) {
    private val state = MutableStateFlow(initial)
    val flow: StateFlow<T> = state.asStateFlow()
    var value: T
        get() = state.value
        set(new) { state.value = new; write(new) }
}

private fun SharedPreferences.flag(key: String, default: Boolean) = Setting(getBoolean(key, default)) { edit { putBoolean(key, it) } }
private fun SharedPreferences.text(key: String, default: String) = Setting(getString(key, default) ?: default) { edit { putString(key, it) } }
private fun SharedPreferences.optionalText(key: String) = Setting(getString(key, null)) { edit { if (it == null) remove(key) else putString(key, it) } }

/** What the person chose. This file is backed up, so nothing private to this phone belongs in it. */
class Prefs(context: Context) {
    private val prefs = context.getSharedPreferences("settings", Context.MODE_PRIVATE)

    val introDone = prefs.flag("intro_done", false)
    val introOfferSeen = prefs.flag("intro_offer_seen", false)
    val name = prefs.text("name", "")
    val instructions = prefs.text("instructions", STANDARD_INSTRUCTIONS)
    val calendarOn = prefs.flag("calendar_on", false)
    /** Pocketd keeps its own reminders, so there is nothing to connect. Until the first one, the day has no such part. */
    val remindersUsed = prefs.flag("reminders_used", false)
    val healthOn = prefs.flag("health_on", false)
    val morningOfferDismissed = prefs.flag("morning_offer_dismissed", false)
    val routinesPromoSeen = prefs.flag("routines_promo_seen", false)
    val dismissedNotices = Setting(prefs.getStringSet("dismissed_notices", emptySet()).orEmpty().toSet()) { prefs.edit { putStringSet("dismissed_notices", it) } }

    companion object { const val STANDARD_INSTRUCTIONS = "You are a helpful assistant." }
}

/** What belongs to this phone alone: the server's key, the brain that is loaded, what this hardware has shown it can do. Never backed up. */
class DevicePrefs(context: Context) : PairedAtStore {
    private val prefs = context.getSharedPreferences(FILE, Context.MODE_PRIVATE)

    /** The generated key is written the moment it exists. One held only in memory is worse than none: it has been handed to a laptop by the time it is gone. */
    val server = Setting(
        prefs.getString("server", null)?.let { runCatching { WireJson.decodeFromString<ServerConfiguration>(it) }.getOrNull() }
            ?: ServerConfiguration().also { fresh -> prefs.edit { putString("server", WireJson.encodeToString(fresh)) } },
    ) { prefs.edit { putString("server", WireJson.encodeToString(it)) } }

    val serverShouldRun = prefs.flag("server_should_run", false)
    val laptopPromoSeen = prefs.flag("laptop_promo_seen", false)
    /** The brain that answers, by id. Null until one is chosen, which downloading the first one does. */
    val brain = prefs.optionalText("brain")
    val conversation = prefs.optionalText("conversation")
    /** Permissions that have been asked for at least once, by name. Android then stops saying whether it would ask again. */
    val asked = Setting(prefs.getStringSet("asked", emptySet()).orEmpty().toSet()) { prefs.edit { putStringSet("asked", it) } }

    /** When reminders were last looked through, as an instant and as the wall clock then had it. Everything due before that has spoken. */
    var lastRing: Pair<Long, LocalDateTime>?
        get() = prefs.getString("last_ring_wall", null)?.let { prefs.getLong("last_ring", 0) to LocalDateTime.parse(it) }
        set(new) = prefs.edit { putLong("last_ring", new!!.first); putString("last_ring_wall", new.second.toString()) }
    /** The newest routine result somebody has seen, so an older one stops being news. */
    val seenRuns = Setting(prefs.getLong("seen_runs", 0)) { prefs.edit { putLong("seen_runs", it) } }

    var provenBytes: Long
        get() = prefs.getLong("proven_bytes", 0)
        set(new) = prefs.edit { putLong("proven_bytes", new) }

    /** Written before the graphics chip is tried and cleared after, with commit: a crash is exactly when it is needed. */
    var gpuInDoubt: Boolean
        get() = prefs.getBoolean("gpu_in_doubt", false)
        set(new) { prefs.edit(commit = true) { putBoolean("gpu_in_doubt", new) } }

    override fun read(): Long? = prefs.getLong("paired_at", 0).takeIf { it > 0 }
    override fun write(at: Long) = prefs.edit { putLong("paired_at", at) }

    companion object { const val FILE = "device" }
}
