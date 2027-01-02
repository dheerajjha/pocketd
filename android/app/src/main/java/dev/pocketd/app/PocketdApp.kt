package dev.pocketd.app

import android.app.Activity
import android.app.Application
import android.content.Context
import android.os.Bundle
import dev.pocketd.app.data.CalendarSource
import dev.pocketd.app.data.ChatDb
import dev.pocketd.app.data.DayDb
import dev.pocketd.app.data.DevicePrefs
import dev.pocketd.app.data.Diagnostics
import dev.pocketd.app.data.Downloads
import dev.pocketd.app.data.HealthSource
import dev.pocketd.app.data.ModelStore
import dev.pocketd.app.data.Prefs
import dev.pocketd.app.domain.brain.ModelRecord
import dev.pocketd.app.domain.day.Clock
import dev.pocketd.app.domain.pro.ProAccess
import dev.pocketd.app.domain.track.Event
import dev.pocketd.app.notify.Notifications
import dev.pocketd.app.pro.ProStore
import dev.pocketd.app.state.Brains
import dev.pocketd.app.state.Chats
import dev.pocketd.app.state.Reminders
import dev.pocketd.app.state.Routines
import dev.pocketd.app.state.Serving
import dev.pocketd.app.state.Today
import dev.pocketd.app.state.Words
import dev.pocketd.app.track.Track
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import java.time.ZoneId

/** Everything the app is made of, built once per process. Screens, the server's service, workers and widgets all share it. */
class AppGraph(val app: Context) {
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    val prefs = Prefs(app)
    val device = DevicePrefs(app)
    val track = Track(app)
    val words = Words(app)
    val diagnostics = Diagnostics()
    /** Debug builds can fetch brains from a server on the developer's own machine. */
    @Volatile var hub = ModelRecord.HUB
    val store = ModelStore(app) { hub }
    val downloads = Downloads(app, store)
    val dayDb by lazy { DayDb.open(app) }
    val chatDb by lazy { ChatDb.open(app) }
    /** Replaced only by a debug build's invented day. */
    var calendar = CalendarSource(app)
    var health = HealthSource(app)
    val pro = ProStore(app, subscriptionIds = emptyList(), lifetimeIds = listOf(ProAccess.PRODUCT_ID))
    val isInForeground = MutableStateFlow(false)
    val brains = Brains(this)
    val serving = Serving(this)
    val reminders = Reminders(this)
    val today = Today(this)
    val routines = Routines(this)
    val chats = Chats(this)

    fun clock() = Clock(System.currentTimeMillis(), ZoneId.systemDefault())
}

class PocketdApp : Application() {
    lateinit var graph: AppGraph
        private set

    override fun onCreate() {
        super.onCreate()
        Notifications.createChannels(this)
        graph = AppGraph(this)
        graph.scope.launch { graph.pro.verified.collect {
            graph.track.plan = when (it) { true -> "lifetime"; false -> "free"; null -> "unknown" }
            if (it == false && graph.device.serverShouldRun.value) graph.serving.turnOff()
        } }
        graph.scope.launch { graph.pro.outcome.collect { outcome ->
            if (outcome != null) graph.track.record(Event.purchase(when (outcome) {
                dev.pocketd.app.pro.PurchaseOutcome.Bought -> "completed"
                dev.pocketd.app.pro.PurchaseOutcome.Cancelled -> "cancelled"
                dev.pocketd.app.pro.PurchaseOutcome.Pending -> "pending"
                dev.pocketd.app.pro.PurchaseOutcome.Failed -> "failed"
            }))
        } }
        registerActivityLifecycleCallbacks(object : ActivityLifecycleCallbacks {
            private var started = 0
            override fun onActivityStarted(activity: Activity) {
                if (started++ > 0) return
                graph.isInForeground.value = true
                graph.track.record(Event.appForegrounded())
                graph.pro.refresh()
                graph.brains.keep()
                graph.scope.launch { graph.reminders.ring(); graph.routines.catchUp() }
            }
            override fun onActivityStopped(activity: Activity) {
                if (--started > 0) return
                graph.isInForeground.value = false
                graph.brains.releaseSoon()
            }
            override fun onActivityCreated(activity: Activity, state: Bundle?) = Unit
            override fun onActivityResumed(activity: Activity) = Unit
            override fun onActivityPaused(activity: Activity) = Unit
            override fun onActivitySaveInstanceState(activity: Activity, state: Bundle) = Unit
            override fun onActivityDestroyed(activity: Activity) = Unit
        })
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        if (level >= TRIM_MEMORY_BACKGROUND) graph.brains.releaseIfIdle()
    }
}

val Context.graph: AppGraph get() = (applicationContext as PocketdApp).graph
