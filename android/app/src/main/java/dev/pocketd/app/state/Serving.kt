package dev.pocketd.app.state

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.content.ContextCompat
import dev.pocketd.app.AppGraph
import dev.pocketd.app.BuildConfig
import dev.pocketd.app.data.Diagnostics.What
import dev.pocketd.app.domain.brain.ModelRecord
import dev.pocketd.app.domain.server.PairingSession
import dev.pocketd.app.domain.server.RequestLog
import dev.pocketd.app.domain.server.ServeCondition
import dev.pocketd.app.domain.server.ServerConfiguration
import dev.pocketd.app.domain.server.ThermalLevel
import dev.pocketd.app.domain.track.Event
import dev.pocketd.app.server.BrainSource
import dev.pocketd.app.server.InferenceServer
import dev.pocketd.app.server.ServerState
import dev.pocketd.app.service.ServerService
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import java.net.Inet4Address
import java.net.NetworkInterface

/** The phone answering other devices: the switch, who may reach it, and what it does about heat and battery. */
class Serving(private val graph: AppGraph) {
    val log = RequestLog()
    val pairing = PairingSession(graph.device)

    val server = InferenceServer(
        graph.device.server.value, graph.brains.engine, BuildConfig.VERSION_NAME, pairing, log,
        brains = object : BrainSource {
            override fun pull(record: ModelRecord) = graph.downloads.pull(record)
            override suspend fun repositories(query: String) = graph.store.repositories(query)
            override suspend fun files(repository: String) = graph.store.files(repository)
        },
        budget = { graph.brains.budget }, localAddress = ::lanAddress,
    ) {
        // The phone's own brain first: a request that names none gets the one that is most likely loaded.
        val first = graph.brains.chosen()?.id
        graph.store.installed.value.sortedByDescending { it.id == first }
    }

    val state: StateFlow<ServerState> get() = server.state
    private val _condition = MutableStateFlow(ServeCondition.OK)
    val condition: StateFlow<ServeCondition> = _condition.asStateFlow()
    data class Comfort(val level: Double, val charging: Boolean, val heat: ThermalLevel)
    val comfort = MutableStateFlow<Comfort?>(null)
    /** Whether Android lets other devices reach this phone. Always true before Android 17, which is the first to ask. */
    private val _networkAllowed = MutableStateFlow(isNetworkAllowed())
    val networkAllowed: StateFlow<Boolean> = _networkAllowed.asStateFlow()

    init { graph.scope.launch { log.entries.collect { graph.track.observe(it) } } }

    fun isNetworkAllowed() = Build.VERSION.SDK_INT < 37 || graph.app.checkSelfPermission(Manifest.permission.ACCESS_LOCAL_NETWORK) == PackageManager.PERMISSION_GRANTED

    /** Read again whenever the person could have changed it, which is on every return to the app. */
    fun refreshPermission() {
        val now = isNetworkAllowed()
        val changed = now != _networkAllowed.value
        if (changed) {
            _networkAllowed.value = now
            graph.diagnostics.note(What.PERMISSION, "local network " + if (now) "allowed" else "refused")
        }
        if (!graph.device.serverShouldRun.value) return
        if (!graph.pro.isPro.value) return turnOff()
        // An explicit On survives process death. A foreground launch can restore the listener if Android
        // didn't restart the service, or update its announcement after a change in Settings.
        if (changed || state.value == ServerState.Stopped) startService()
    }

    /** Whether the switch can be turned on from here. Android won't start this service for an app nobody is looking at. */
    fun turnOn() {
        if (!graph.pro.isPro.value) return
        graph.device.serverShouldRun.value = true
        startService()
    }

    private fun startService() {
        runCatching { ContextCompat.startForegroundService(graph.app, Intent(graph.app, ServerService::class.java)) }
            .onFailure { startFailed() }
    }

    fun startFailed() {
        graph.device.serverShouldRun.value = false
        graph.diagnostics.note(What.SERVER_FAILED)
        server.unavailable()
    }

    fun turnOff() {
        graph.device.serverShouldRun.value = false
        graph.app.stopService(Intent(graph.app, ServerService::class.java))
    }

    fun setCondition(new: ServeCondition) {
        if (new == _condition.value) return
        _condition.value = new
        server.condition = new
        graph.diagnostics.note(What.CONDITION, new.wire)
    }

    /** Takes effect together, and restarts the listener only for a new port or reach. */
    suspend fun apply(new: ServerConfiguration): Boolean {
        val old = graph.device.server.value
        graph.device.server.value = new
        if (old.requiresAuth != new.requiresAuth) graph.track.record(Event.settingChanged("authentication", new.requiresAuth))
        if (old.thinksForOthers != new.thinksForOthers) graph.track.record(Event.settingChanged("reasoning", new.thinksForOthers))
        if (old.keepAwakeWhileServing != new.keepAwakeWhileServing) graph.track.record(Event.settingChanged("keep_awake", new.keepAwakeWhileServing))
        val applied = runCatching { server.apply(new) }.isSuccess
        if (old.apiKey != new.apiKey || old.requiresAuth != new.requiresAuth) {
            pairing.close()
            if (new.requiresAuth && graph.device.serverShouldRun.value) pairing.open()
        }
        if (graph.device.serverShouldRun.value) startService()
        return applied
    }

    companion object {
        /**
         * This phone's address on the network it shares with other devices. Mobile data and VPN addresses are left out:
         * a laptop on the same Wi-Fi can't use them.
         */
        fun lanAddress(): String? {
            val interfaces = runCatching { NetworkInterface.getNetworkInterfaces()?.toList() }.getOrNull().orEmpty().filter { runCatching { it.isUp && !it.isLoopback && !it.isPointToPoint }.getOrDefault(false) }
            val rank = { name: String -> when { name.startsWith("wlan") -> 0; name.startsWith("eth") -> 1; name.startsWith("ap") || name.startsWith("swlan") || name.startsWith("softap") -> 2; name.startsWith("rndis") || name.startsWith("usb") || name.startsWith("bt-pan") -> 3; else -> 9 } }
            return interfaces.filter { rank(it.name) < 9 }.sortedBy { rank(it.name) }
                .firstNotNullOfOrNull { face -> face.inetAddresses.toList().firstOrNull { it is Inet4Address && !it.isLoopbackAddress && !it.isLinkLocalAddress }?.hostAddress }
        }

    }
}
