package dev.pocketd.app.ui

import android.animation.ValueAnimator
import android.view.WindowManager
import androidx.activity.compose.LocalActivity
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.BatteryChargingFull
import androidx.compose.material.icons.rounded.BatteryFull
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.DeviceThermostat
import androidx.compose.material.icons.rounded.Fullscreen
import androidx.compose.material.icons.rounded.LaptopMac
import androidx.compose.material.icons.rounded.Psychology
import androidx.compose.material.icons.rounded.QrCode2
import androidx.compose.material.icons.rounded.Wifi
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.view.WindowCompat
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import dev.pocketd.app.R
import dev.pocketd.app.domain.brain.ModelTransfer
import dev.pocketd.app.domain.pro.ProFeature
import dev.pocketd.app.domain.server.Binding
import dev.pocketd.app.domain.server.RequestLogEntry
import dev.pocketd.app.domain.server.ServeCondition
import dev.pocketd.app.domain.server.ThermalLevel
import dev.pocketd.app.server.ServerState
import kotlinx.coroutines.delay
import kotlin.math.roundToInt

private val QuietLight = Color(0xFFADC5CE)
private val Waterline = Color(0xFF213841)

/** The power control and the server status live together. A listening socket is not necessarily reachable on Wi-Fi. */
@Composable
fun ServerLamp(modifier: Modifier = Modifier, desk: Boolean = false) {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val pro = LocalPro.current
    val connect = LocalConnect.current
    val server = graph.serving
    val state by server.state.collectAsStateWithLifecycle()
    val allowed by server.networkAllowed.collectAsStateWithLifecycle()
    val condition by server.condition.collectAsStateWithLifecycle()
    val config by graph.device.server.flow.collectAsStateWithLifecycle()
    val wanted by graph.device.serverShouldRun.flow.collectAsStateWithLifecycle()
    val entitled by graph.pro.isPro.collectAsStateWithLifecycle()
    val loaded by graph.brains.loaded.collectAsStateWithLifecycle()
    val installed by graph.store.installed.collectAsStateWithLifecycle()
    val transfers by graph.downloads.transfers.collectAsStateWithLifecycle()
    val pick = loaded ?: graph.brains.chosen()?.takeIf { it in installed }
    val arriving = transfers.values.firstOrNull { it.isActive }
    val running = state as? ServerState.Running
    val lan = config.binding == Binding.LOCAL_NETWORK
    val blocked = running != null && lan && !allowed
    val noWifi = running != null && lan && running.host == "127.0.0.1"
    val live = running != null && !blocked && !noWifi && condition.isServing
    val compact = !desk && !isLargeText && androidx.compose.ui.platform.LocalWindowInfo.current.containerDpSize.width >= 390.dp
    val address = running?.let { "${if (blocked) "127.0.0.1" else it.host}:${it.port}" }
    val detail = when {
        state is ServerState.Failed -> R.string.could_not_start
        condition == ServeCondition.BATTERY -> R.string.paused_battery
        condition == ServeCondition.THERMAL -> R.string.cooling
        blocked -> R.string.network_refused_title
        noWifi -> R.string.no_wifi_title
        running != null -> if (lan) R.string.server_on else R.string.this_phone_only
        wanted -> R.string.server_starting
        else -> R.string.server_off
    }
    var primer by rememberSaveable { mutableStateOf(false) }
    fun start() {
        server.turnOn()
        if (lan) connect.localNetwork()
    }
    fun power() {
        if (wanted) server.turnOff()
        else pro.gate(ProFeature.LAPTOP) {
            if (lan && !allowed) primer = true else start()
        }
    }
    val background = if (live) Color(0xFF09232D) else Color(0xFF101F28)
    val shape = Corner.card
    Column(
        modifier.fillMaxWidth().clip(shape).background(Brush.verticalGradient(listOf(Night, background, Night)))
            .border(1.dp, if (live) Color(0xFF1D5968) else Waterline, shape)
            .animateContentSize(spring(.9f, 320f)),
    ) {
        Row(Modifier.fillMaxWidth().padding(start = Space.l, end = Space.xs, top = Space.xxs), verticalAlignment = Alignment.CenterVertically) {
            Row(Modifier.weight(1f).clickable(role = Role.Button) { nav.go(Route.DEVICES) }.heightIn(min = 48.dp), Arrangement.spacedBy(Space.xs), Alignment.CenterVertically) {
                Box(Modifier.size(8.dp).background(if (live) Cyan else QuietLight.copy(.6f), Corner.pill))
                Text(stringResource(detail), Modifier.weight(1f, fill = false).semantics { liveRegion = LiveRegionMode.Polite }, if (live) Cyan else Color.White, style = Type.rowTitle)
                if (!entitled && !wanted) Badge(stringResource(R.string.pro_badge), Waterline, Cyan)
            }
            if (running != null && compact && live) Comfort(false, compact = true)
            if (running != null && !desk) IconButton({ nav.go(Route.DESK) }) { Icon(Icons.Rounded.Fullscreen, stringResource(R.string.desk_mode), tint = QuietLight) }
            if (!desk) IconButton({ nav.go(Route.DEVICES) }) {
                Icon(if (live && lan) Icons.Rounded.QrCode2 else Icons.AutoMirrored.Rounded.KeyboardArrowRight, stringResource(if (live && lan) R.string.pair_device else R.string.other_devices), tint = Color.White)
            }
        }
        Box(Modifier.fillMaxWidth(), Alignment.Center) {
            PocketArc(Modifier.fillMaxWidth().height(if (desk) 228.dp else 132.dp), live, server.log, if (desk) null else ::power, wanted)
            if (desk) DeskCounter()
        }
        if (address != null) {
            Column(Modifier.fillMaxWidth().clickable(role = Role.Button) { nav.go(Route.DEVICES) }.padding(horizontal = Space.m, vertical = Space.xxs), horizontalAlignment = Alignment.CenterHorizontally) {
                if (!blocked && !noWifi) Text(address, color = Color.White, style = Type.figure.copy(textDirection = TextDirection.Ltr, letterSpacing = .2.sp, fontSize = if (desk) 34.sp else 24.sp, lineHeight = if (desk) 42.sp else 30.sp))
                if (live) LastQuestion(desk) else Text(stringResource(when { blocked -> R.string.network_refused; noWifi -> R.string.no_wifi; condition == ServeCondition.THERMAL -> R.string.paused_hot_about; else -> R.string.paused_battery_about }), color = QuietLight, style = Type.secondary, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
            }
        } else if (!wanted) {
            Box(Modifier.fillMaxWidth().clickable(role = Role.Button) { nav.go(Route.DEVICES) }.heightIn(min = 48.dp).padding(horizontal = Space.m, vertical = Space.xxs), Alignment.Center) {
                Text(stringResource(R.string.use_from_laptop), color = QuietLight, style = Type.secondary)
            }
        }
        if (running != null && !(compact && live)) Comfort(desk)
        if (running != null || wanted) Spacer(Modifier.height(Space.xs))
        Box(Modifier.fillMaxWidth().height(1.dp).background(Waterline))
        Row(Modifier.fillMaxWidth().clickable(role = Role.Button, onClickLabel = stringResource(R.string.brain)) { nav.go(Route.BRAIN) }.heightIn(min = 58.dp).padding(horizontal = Space.m, vertical = Space.xs), Arrangement.spacedBy(Space.s), Alignment.CenterVertically) {
            val model = arriving?.record ?: pick
            if (model == null) Icon(Icons.Rounded.Psychology, null, Modifier.size(26.dp), Cyan)
            else BrainPortrait(model.id, 36.dp, arriving?.progress?.fraction?.toFloat())
            Text(model?.displayName ?: stringResource(R.string.choose_how), Modifier.weight(1f), Color.White, style = Type.rowTitle, maxLines = 3, overflow = TextOverflow.Ellipsis)
            if (arriving != null) {
                val label = when (arriving.state) {
                    ModelTransfer.State.Waiting -> stringResource(R.string.server_starting)
                    ModelTransfer.State.Checking -> stringResource(R.string.checking_file)
                    else -> stringResource(R.string.percent, (arriving.fraction * 100).toInt())
                }
                Text(label, Modifier.weight(.7f, fill = false), color = Cyan, style = Type.secondary.copy(fontFeatureSettings = "tnum"))
            }
            Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, stringResource(R.string.brain), Modifier.size(20.dp), QuietLight)
        }
    }
    if (primer) PromoSheet(Icons.Rounded.Wifi, stringResource(R.string.laptop_promo_title), listOf(Icons.Rounded.LaptopMac to stringResource(R.string.laptop_about)), stringResource(R.string.network_primer), { primer = false }, ::start)
}

@Composable
private fun DeskCounter() {
    val log = LocalGraph.current.serving.log
    val requests by log.entries.collectAsStateWithLifecycle()
    val pulse by log.pulses.collectAsStateWithLifecycle(null)
    val active = requests.firstOrNull { it.kind == RequestLogEntry.Kind.QUESTION && it.status == 0 }
    val count = if (active == null) requests.firstOrNull { it.generationCompleted }?.completionTokens else pulse?.takeIf { it.request == active.id }?.pieces
    Column(Modifier.padding(top = Space.xxl), horizontalAlignment = Alignment.CenterHorizontally) {
        if (count != null && count > 0) {
            Text(LocalGraph.current.words.number(count), color = Color.White, style = Type.clock.copy(fontSize = 46.sp, lineHeight = 50.sp, fontWeight = FontWeight.Bold))
            Text(stringResource(if (active == null) R.string.last_reply else R.string.outcome_answering), color = Cyan, style = Type.secondary)
        } else AppMark(64.dp)
    }
}

@Composable
private fun LastQuestion(desk: Boolean) {
    val graph = LocalGraph.current
    val requests by graph.serving.log.entries.collectAsStateWithLifecycle()
    val question = requests.firstOrNull { it.kind == RequestLogEntry.Kind.QUESTION && it.status == 0 }
        ?: requests.firstOrNull { it.generationCompleted }
    if (question == null) {
        val installed by graph.store.installed.collectAsStateWithLifecycle()
        Text(stringResource(if (installed.isEmpty()) R.string.devices_need_brain else R.string.server_idle), color = QuietLight, style = Type.secondary)
        return
    }
    val pulse by graph.serving.log.pulses.collectAsStateWithLifecycle(null)
    val speed = question.tokensPerSecond ?: pulse?.takeIf { it.request == question.id && it.pieces > 1 && it.elapsedNanos > 0 }?.let { it.pieces * 1e9 / it.elapsedNanos }
    val answering = question.status == 0
    val words = listOfNotNull(stringResource(if (answering) R.string.outcome_answering else R.string.last_reply), question.clientAddress, speed?.let { stringResource(R.string.tokens_a_second, "%.1f".format(it)) })
    Text(words.joinToString("  ·  "), color = if (answering) Cyan else QuietLight, style = (if (desk) Type.headline else Type.footnote).copy(fontFeatureSettings = "tnum"))
}

@Composable
private fun Comfort(desk: Boolean, compact: Boolean = false) {
    val status by LocalGraph.current.serving.comfort.collectAsStateWithLifecycle()
    val reading = status ?: return
    val style = if (desk) Type.body else Type.footnote
    val width = if (compact) Modifier.widthIn(max = 132.dp) else Modifier.fillMaxWidth().padding(horizontal = Space.s)
    FlowRow(width.padding(vertical = Space.xxs), Arrangement.spacedBy(if (compact) Space.xs else Space.m, Alignment.CenterHorizontally), itemVerticalAlignment = Alignment.CenterVertically) {
        if (reading.level >= 0.0) Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(if (reading.charging) Icons.Rounded.BatteryChargingFull else Icons.Rounded.BatteryFull, if (reading.charging) stringResource(R.string.charging) else null, Modifier.size(16.dp), Cyan)
            Text(stringResource(R.string.percent, (reading.level * 100).roundToInt()), color = QuietLight, style = style)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Rounded.DeviceThermostat, null, Modifier.size(16.dp), Cyan)
            Text(stringResource(if (reading.heat == ThermalLevel.NOMINAL) R.string.cool else R.string.warm), color = QuietLight, style = style)
        }
    }
}

/** A deliberately dim, slowly shifting display. The foreground service also works with the display off. */
@Composable
fun DeskPage() {
    val nav = LocalNav.current
    val state by LocalGraph.current.serving.state.collectAsStateWithLifecycle()
    val window = LocalActivity.current?.window
    var shift by remember { mutableIntStateOf(0) }
    LaunchedEffect(state) {
        if (state !is ServerState.Running) { nav.back(); return@LaunchedEffect }
        while (ValueAnimator.areAnimatorsEnabled()) { delay(30_000); shift = (shift + 1) % 4 }
    }
    LifecycleResumeEffect(window) {
        val brightness = window?.attributes?.screenBrightness
        val bars = window?.let { WindowCompat.getInsetsController(it, it.decorView) }
        val lightStatus = bars?.isAppearanceLightStatusBars
        val lightNavigation = bars?.isAppearanceLightNavigationBars
        bars?.isAppearanceLightStatusBars = false
        bars?.isAppearanceLightNavigationBars = false
        val awake = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
        val wasAwake = window?.attributes?.flags?.and(awake) == awake
        window?.addFlags(awake)
        window?.attributes = window?.attributes?.apply { screenBrightness = .13f }
        onPauseOrDispose {
            if (bars != null) {
                bars.isAppearanceLightStatusBars = lightStatus == true
                bars.isAppearanceLightNavigationBars = lightNavigation == true
            }
            if (!wasAwake) window?.clearFlags(awake)
            window?.attributes = window?.attributes?.apply { screenBrightness = brightness ?: -1f }
        }
    }
    Box(Modifier.fillMaxSize().background(Color.Black).windowInsetsPadding(WindowInsets.safeDrawing)) {
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = Space.m, vertical = 52.dp), Arrangement.Center, Alignment.CenterHorizontally) {
            ServerLamp(Modifier.widthIn(max = PAGE_WIDTH).offset {
                val px = 6.dp.roundToPx()
                androidx.compose.ui.unit.IntOffset(if (shift >= 2) px else -px, if (shift in 1..2) px else -px)
            }, desk = true)
        }
        IconButton(nav::back, Modifier.align(Alignment.TopEnd)) { Icon(Icons.Rounded.Close, stringResource(R.string.exit_desk), tint = Color.White) }
    }
}
