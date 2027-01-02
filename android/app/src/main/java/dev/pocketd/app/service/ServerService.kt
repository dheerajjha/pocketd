package dev.pocketd.app.service

import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import android.os.BatteryManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import androidx.annotation.RequiresApi
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import dev.pocketd.app.AppGraph
import dev.pocketd.app.data.Diagnostics.What
import dev.pocketd.app.domain.server.ServeCondition
import dev.pocketd.app.domain.server.ServerConfiguration
import dev.pocketd.app.domain.server.ThermalLevel
import dev.pocketd.app.domain.track.Event
import dev.pocketd.app.graph
import dev.pocketd.app.notify.Notifications
import dev.pocketd.app.server.ServerState
import dev.pocketd.app.state.Serving
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.launch

/**
 * Keeps the server answering when nobody is looking at Pocketd. The notification says where to reach it and is honest
 * about what it costs, and turning it off there is the same as turning it off in the app.
 */
class ServerService : Service() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private lateinit var app: AppGraph
    private lateinit var governor: Governor
    private lateinit var beacon: Beacon
    private var starting: Job? = null
    private var servingSince = 0L
    private var wake: PowerManager.WakeLock? = null
    private var renewal: Job? = null
    private var wifi: WifiManager.WifiLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        app = graph
        beacon = Beacon(this)
        governor = Governor(this, { app.device.server.value }, app.serving::setCondition) { app.serving.comfort.value = it }
        getSystemService(ConnectivityManager::class.java).registerDefaultNetworkCallback(network)
        // The address, the brain and the condition are the three things the notification says, so any of them redraws it.
        val model = combine(app.brains.loaded, app.store.installed, app.device.brain.flow) { loaded, _, _ -> loaded ?: app.brains.chosen() }.distinctUntilChanged()
        scope.launch {
            combine(app.serving.state, app.serving.condition, model, app.serving.networkAllowed, app.device.server.flow) { state, condition, brain, allowed, settings -> Notifications.server(this@ServerService, state, condition, brain?.displayName, allowed, settings) }
                .collect { Notifications.update(this@ServerService, Notifications.SERVER_ID, it) }
        }
        scope.launch { app.serving.condition.collect { holdLocks() } }
        scope.launch { model.collect { if (app.serving.state.value is ServerState.Running) announce() } }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_OFF) { app.serving.turnOff(); stopSelf(); return START_NOT_STICKY }
        val notification = Notifications.server(this, app.serving.state.value, app.serving.condition.value, (app.brains.loaded.value ?: app.brains.chosen())?.displayName, app.serving.networkAllowed.value, app.device.server.value)
        try {
            ServiceCompat.startForeground(this, Notifications.SERVER_ID, notification, if (Build.VERSION.SDK_INT >= 29) ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE else 0)
        } catch (e: RuntimeException) {
            // Android restarted this after ending it and won't let it back in. Say so rather than look switched on.
            Log.w("Pocketd", "not allowed to serve from the background", e)
            Notifications.stoppedServing(this)
            app.serving.startFailed()
            stopSelf()
            return START_NOT_STICKY
        }
        if (!app.device.serverShouldRun.value || !app.pro.isPro.value) { app.serving.turnOff(); stopSelf(); return START_NOT_STICKY }
        if (starting?.isActive == true) return START_STICKY
        starting = scope.launch {
            governor.start()
            val wasRunning = app.serving.state.value is ServerState.Running
            try { app.serving.server.start() } catch (e: kotlinx.coroutines.CancellationException) { throw e } catch (_: Exception) {
                beacon.stop()
                releaseLocks()
                app.diagnostics.note(What.SERVER_FAILED, (app.serving.state.value as? ServerState.Failed)?.reason?.name?.lowercase().orEmpty())
                app.track.record(Event.errorShown("server", -1))
                return@launch
            }
            if (!wasRunning) {
                servingSince = System.currentTimeMillis()
                app.diagnostics.note(What.SERVER_ON)
                app.track.record(Event.serverStarted())
                if (!app.serving.pairing.state.value.hasPaired) app.serving.pairing.open()
            }
            holdLocks()
            announce()
        }
        return START_STICKY
    }

    override fun onDestroy() {
        runCatching { getSystemService(ConnectivityManager::class.java).unregisterNetworkCallback(network) }
        governor.stop()
        beacon.stop()
        releaseLocks()
        scope.cancel()
        // A suspended start also returns on Main. Blocking Main here can strand the lifecycle mutex.
        app.scope.launch { app.serving.server.stop() }
        app.serving.comfort.value = null
        app.serving.pairing.close()
        if (servingSince > 0) {
            app.diagnostics.note(What.SERVER_OFF)
            app.track.record(Event.serverStopped((System.currentTimeMillis() - servingSince) / 1000.0))
        }
        app.brains.releaseSoon()
        super.onDestroy()
    }

    private val network = object : ConnectivityManager.NetworkCallback() {
        override fun onLinkPropertiesChanged(network: Network, properties: LinkProperties) = moved()
        override fun onLost(network: Network) = moved()
        private fun moved() { scope.launch { app.serving.server.refreshAddress(); if (app.serving.state.value is ServerState.Running) announce() } }
    }

    private fun announce() {
        val state = app.serving.state.value as? ServerState.Running ?: return
        val settings = app.device.server.value
        if (settings.binding == dev.pocketd.app.domain.server.Binding.LOOPBACK || !app.serving.networkAllowed.value) return beacon.stop()
        beacon.start(state.port, settings, (app.brains.loaded.value ?: app.brains.chosen())?.id)
    }

    /**
     * Awake costs battery, so it is held only while it buys something. Below the battery floor the phone is refusing
     * everybody anyway, and a server that keeps a nearly flat phone awake to say no has failed at being a phone.
     */
    private fun holdLocks() {
        val wanted = app.device.server.value.keepAwakeWhileServing && app.serving.condition.value != ServeCondition.BATTERY && app.serving.state.value is ServerState.Running
        if (!wanted) return releaseLocks()
        if (wake == null) {
            val lock = getSystemService(PowerManager::class.java).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "pocketd:serving")
            lock.setReferenceCounted(false)
            wake = lock
            // Each lease expires even if the service gets stuck. Renew only while the user still wants it.
            renewal = scope.launch {
                while (isActive && app.device.serverShouldRun.value && app.serving.state.value is ServerState.Running) {
                    lock.acquire(30 * 60_000L)
                    delay(25 * 60_000L)
                }
            }
        }
        @Suppress("DEPRECATION")
        if (wifi == null) wifi = applicationContext.getSystemService(WifiManager::class.java)?.createWifiLock(if (Build.VERSION.SDK_INT >= 29) WifiManager.WIFI_MODE_FULL_LOW_LATENCY else WifiManager.WIFI_MODE_FULL_HIGH_PERF, "pocketd:serving")?.apply { setReferenceCounted(false); acquire() }
    }

    private fun releaseLocks() {
        renewal?.cancel(); renewal = null
        wake?.let { if (it.isHeld) it.release() }; wake = null
        wifi?.let { if (it.isHeld) it.release() }; wifi = null
    }

    companion object { const val ACTION_OFF = "dev.pocketd.app.SERVER_OFF" }
}

/** Watches the two limits a phone has and a desktop doesn't. */
private class Governor(private val context: Context, private val settings: () -> ServerConfiguration, private val decide: (ServeCondition) -> Unit, private val read: (Serving.Comfort) -> Unit) {
    private val power = context.getSystemService(PowerManager::class.java)
    private var battery: Intent? = null
    private var current = ServeCondition.OK
    private var watching = false
    private val listener = if (Build.VERSION.SDK_INT >= 29) PowerManager.OnThermalStatusChangedListener { evaluate() } else null

    private val receiver = object : BroadcastReceiver() { override fun onReceive(context: Context, intent: Intent) { battery = intent; evaluate() } }

    fun start() {
        if (!watching) {
            watching = true
            battery = ContextCompat.registerReceiver(context, receiver, IntentFilter(Intent.ACTION_BATTERY_CHANGED), ContextCompat.RECEIVER_NOT_EXPORTED)
            if (Build.VERSION.SDK_INT >= 29) listenForHeat()
        }
        evaluate()
    }

    @RequiresApi(29) private fun listenForHeat() { listener?.let { power.addThermalStatusListener(context.mainExecutor, it) } }

    fun stop() {
        if (!watching) return
        watching = false
        context.unregisterReceiver(receiver)
        if (Build.VERSION.SDK_INT >= 29) listener?.let { power.removeThermalStatusListener(it) }
        current = ServeCondition.OK
        decide(current)
    }

    private fun evaluate() {
        val status = battery
        val level = status?.let { it.getIntExtra(BatteryManager.EXTRA_LEVEL, -1).toDouble() / maxOf(1, it.getIntExtra(BatteryManager.EXTRA_SCALE, 100)) } ?: -1.0
        val plugged = (status?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0) != 0
        val thermal = heat()
        read(Serving.Comfort(level, plugged, thermal))
        current = ServeCondition.evaluate(thermal, settings().thermalTolerance, level, plugged, settings().pauseBelowBattery, current)
        decide(current)
    }

    /** Android's own word for how hot it is. Before Android 10 there wasn't one, so the battery's temperature stands in. */
    private fun heat(): ThermalLevel = if (Build.VERSION.SDK_INT >= 29) when (power.currentThermalStatus) {
        PowerManager.THERMAL_STATUS_NONE -> ThermalLevel.NOMINAL
        PowerManager.THERMAL_STATUS_LIGHT, PowerManager.THERMAL_STATUS_MODERATE -> ThermalLevel.FAIR
        PowerManager.THERMAL_STATUS_SEVERE -> ThermalLevel.SERIOUS
        else -> ThermalLevel.CRITICAL
    } else when ((battery?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, 0) ?: 0) / 10) { in Int.MIN_VALUE..39 -> ThermalLevel.NOMINAL; in 40..44 -> ThermalLevel.FAIR; in 45..49 -> ThermalLevel.SERIOUS; else -> ThermalLevel.CRITICAL }
}

/**
 * Publishes the server on the network, so nobody has to type an address that changes. `_ollama._tcp` is what tools
 * already look for and `_pocketd._tcp` is for anything that wants exactly this.
 */
private class Beacon(private val context: Context) {
    private val manager = context.getSystemService(NsdManager::class.java)
    private val live = mutableListOf<NsdManager.RegistrationListener>()
    private var announced: List<Any?>? = null

    fun start(port: Int, settings: ServerConfiguration, model: String?) {
        val saying = listOf(port, settings.requiresAuth, model)
        if (saying == announced) return
        stop()
        announced = saying
        val name = Settings.Global.getString(context.contentResolver, Settings.Global.DEVICE_NAME) ?: Build.MODEL
        for (type in listOf("_pocketd._tcp", "_ollama._tcp")) {
            val info = NsdServiceInfo().apply {
                serviceName = name; serviceType = type; setPort(port)
                setAttribute("version", context.packageManager.getPackageInfo(context.packageName, 0).versionName.orEmpty())
                setAttribute("auth", if (settings.requiresAuth) "required" else "none")
                setAttribute("api", "openai,ollama")
                model?.let { setAttribute("model", it) }
            }
            val listener = object : NsdManager.RegistrationListener {
                override fun onServiceRegistered(info: NsdServiceInfo) = Unit
                override fun onRegistrationFailed(info: NsdServiceInfo, code: Int) { live -= this; Log.w("Pocketd", "couldn't announce $type: $code") }
                override fun onServiceUnregistered(info: NsdServiceInfo) = Unit
                override fun onUnregistrationFailed(info: NsdServiceInfo, code: Int) = Unit
            }
            // Refused outright without the local network permission. The address still works for whoever has it.
            try { manager.registerService(info, NsdManager.PROTOCOL_DNS_SD, listener); live += listener } catch (e: SecurityException) { Log.w("Pocketd", "not allowed to announce", e) }
        }
    }

    fun stop() {
        live.forEach { runCatching { manager.unregisterService(it) } }
        live.clear()
        announced = null
    }
}
