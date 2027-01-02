package dev.pocketd.app.ui

import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Chat
import androidx.compose.material.icons.automirrored.rounded.ListAlt
import androidx.compose.material.icons.rounded.Apps
import androidx.compose.material.icons.rounded.BatteryAlert
import androidx.compose.material.icons.rounded.BatteryChargingFull
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.DeviceThermostat
import androidx.compose.material.icons.rounded.ErrorOutline
import androidx.compose.material.icons.rounded.Fullscreen
import androidx.compose.material.icons.rounded.Key
import androidx.compose.material.icons.rounded.LaptopMac
import androidx.compose.material.icons.rounded.NotificationsOff
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Remove
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Share
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material.icons.rounded.Wifi
import androidx.compose.material.icons.rounded.WifiOff
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.SliderState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import dev.pocketd.app.R
import dev.pocketd.app.domain.pro.ProFeature
import dev.pocketd.app.domain.inference.SamplingParameters
import dev.pocketd.app.domain.server.Binding
import dev.pocketd.app.domain.server.PairingSession
import dev.pocketd.app.domain.server.RequestLogEntry
import dev.pocketd.app.domain.server.ServeCondition
import dev.pocketd.app.domain.server.ServerConfiguration
import dev.pocketd.app.domain.server.ThermalTolerance
import dev.pocketd.app.domain.server.WireJson
import dev.pocketd.app.domain.track.Event
import dev.pocketd.app.notify.Notifications
import dev.pocketd.app.server.ServerState
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.encodeToString
import kotlin.math.roundToInt

@Composable
fun DevicesPage() {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val pro = LocalPro.current
    val connect = LocalConnect.current
    val context = LocalContext.current
    val state by graph.serving.state.collectAsStateWithLifecycle()
    val condition by graph.serving.condition.collectAsStateWithLifecycle()
    val wanted by graph.device.serverShouldRun.flow.collectAsStateWithLifecycle()
    val allowed by graph.serving.networkAllowed.collectAsStateWithLifecycle()
    val settings by graph.device.server.flow.collectAsStateWithLifecycle()
    val installed by graph.store.installed.collectAsStateWithLifecycle()
    val requests by graph.serving.log.entries.collectAsStateWithLifecycle()
    val isPro by graph.pro.isPro.collectAsStateWithLifecycle()
    val promoSeen by graph.device.laptopPromoSeen.flow.collectAsStateWithLifecycle()
    var canTell by remember { mutableStateOf(true) }
    LifecycleResumeEffect(Unit) { canTell = Notifications.areAllowed(context); graph.serving.refreshPermission(); onPauseOrDispose { } }

    fun turnOn() {
        graph.serving.turnOn()
        if (settings.binding == Binding.LOCAL_NETWORK) connect.localNetwork()
    }

    Page(stringResource(R.string.use_from_laptop), nav::back, if (wanted) null else stringResource(R.string.laptop_about)) {
        Card(padding = Space.xs) {
            val line = when (val now = state) {
                is ServerState.Running -> if (settings.binding == Binding.LOOPBACK || !allowed || now.host == "127.0.0.1") stringResource(R.string.on_this_phone_only) else stringResource(if (settings.requiresAuth) R.string.on_needs_code else R.string.on_no_code)
                is ServerState.Failed -> stringResource(R.string.could_not_start)
                else -> if (wanted) stringResource(R.string.server_starting) else stringResource(R.string.off_nothing_reaches)
            }
            SwitchRow(stringResource(R.string.allow_other_devices), wanted, { on -> if (!on) graph.serving.turnOff() else pro.gate(ProFeature.LAPTOP) { turnOn() } }, line, Icons.Rounded.LaptopMac, badge = if (!isPro) ({ ProBadge() }) else null)
            if (!wanted && !allowed) Text(stringResource(R.string.network_primer), Modifier.padding(horizontal = Space.xs).padding(bottom = Space.xs), Pd.colors.inkSecondary, style = Type.footnote)
        }
        val running = state as? ServerState.Running
        (state as? ServerState.Failed)?.let { failed -> NoticeCard(Icons.Rounded.ErrorOutline, stringResource(if (failed.reason == ServerState.Reason.PORT_TAKEN) R.string.port_taken else R.string.server_failed_other), tint = Pd.colors.caution, link = stringResource(if (failed.reason == ServerState.Reason.PORT_TAKEN) R.string.server_settings else R.string.try_again), onLink = { if (failed.reason == ServerState.Reason.PORT_TAKEN) nav.go(Route.SERVER) else graph.serving.turnOn() }) }
        if (running != null) {
            if (condition != ServeCondition.OK) NoticeCard(if (condition == ServeCondition.THERMAL) Icons.Rounded.DeviceThermostat else Icons.Rounded.BatteryAlert, stringResource(if (condition == ServeCondition.THERMAL) R.string.paused_hot_about else R.string.paused_battery_about), title = stringResource(if (condition == ServeCondition.THERMAL) R.string.paused_hot else R.string.paused_battery), tint = Pd.colors.caution)
            val reachable = settings.binding == Binding.LOCAL_NETWORK && allowed && running.host != "127.0.0.1"
            when {
                settings.binding == Binding.LOOPBACK -> Unit
                !allowed -> NoticeCard(Icons.Rounded.WifiOff, stringResource(R.string.network_refused), title = stringResource(R.string.network_refused_title), tint = Pd.colors.caution, link = stringResource(R.string.action_continue), onLink = { connect.localNetwork() })
                running.host == "127.0.0.1" -> NoticeCard(Icons.Rounded.WifiOff, stringResource(R.string.no_wifi), title = stringResource(R.string.no_wifi_title), tint = Pd.colors.caution)
            }
            val address = "http://${if (reachable) running.host else "127.0.0.1"}:${running.port}"
            AddressCard(address, reachable)
            if (settings.requiresAuth && (reachable || settings.binding == Binding.LOOPBACK)) PairingCard(address.takeIf { reachable })
            if (!canTell) NoticeCard(Icons.Rounded.NotificationsOff, stringResource(R.string.server_notifications_off), link = stringResource(R.string.action_continue), onLink = { connect.notifications() })
        }
        if (installed.isEmpty()) {
            Text(stringResource(R.string.devices_need_brain), Modifier.padding(horizontal = Space.xs), Pd.colors.ink, style = Type.body)
            val pick = graph.brains.recommended()
            if (pick != null) BrainCard(pick)
            else PillButton(stringResource(R.string.change_brain), { nav.go(Route.BRAIN) })
        }
        Card(padding = Space.xs) {
            if (running != null) {
                ListRow(stringResource(R.string.desk_mode), stringResource(R.string.desk_intro), Icons.Rounded.Fullscreen, onClick = { nav.go(Route.DESK) })
                RowDivider()
            }
            ListRow(stringResource(R.string.recent_requests), if (requests.isEmpty()) stringResource(R.string.none_yet) else pluralStringResource(R.plurals.requests, requests.size, graph.words.number(requests.size)), Icons.AutoMirrored.Rounded.ListAlt, onClick = { nav.go(Route.REQUESTS) })
            RowDivider()
            ListRow(stringResource(R.string.server_settings), stringResource(R.string.port_key_limits), Icons.Rounded.Tune, onClick = { nav.go(Route.SERVER) })
        }
        if (running != null) Text(stringResource(if (settings.keepAwakeWhileServing) R.string.battery_awake else R.string.battery_asleep), Modifier.padding(horizontal = Space.xs), color = Pd.colors.inkSecondary, style = Type.footnote)
    }
    if (isPro && !promoSeen && !wanted) PromoSheet(
        Icons.Rounded.LaptopMac, stringResource(R.string.laptop_promo_title),
        listOf(Icons.AutoMirrored.Rounded.Chat to stringResource(R.string.laptop_promo_1), Icons.Rounded.Apps to stringResource(R.string.laptop_promo_2), Icons.Rounded.Wifi to stringResource(R.string.laptop_promo_3)),
        if (allowed) null else stringResource(R.string.network_primer), { graph.device.laptopPromoSeen.value = true }, ::turnOn,
    )
}

@Composable
private fun AddressCard(address: String, reachable: Boolean) {
    val graph = LocalGraph.current
    val context = LocalContext.current
    val copy = rememberCopy()
    val label = stringResource(if (reachable) R.string.open_this_address else R.string.address_on_this_phone)
    Card {
        SectionLabel(label)
        Row(verticalAlignment = Alignment.CenterVertically) {
            // An address read off a phone and typed into a laptop has to be large, and every character has to be told apart.
            Text(address, Modifier.weight(1f).clip(Corner.icon).clickable(role = Role.Button, onClickLabel = stringResource(R.string.copy)) { graph.track.record(Event.shareUsed("address")); copy(address) }.padding(vertical = Space.s, horizontal = Space.xxs), Pd.colors.ink, style = Type.lead.copy(textDirection = androidx.compose.ui.text.style.TextDirection.Ltr, fontFeatureSettings = "tnum", fontWeight = FontWeight.Medium))
            IconButton({ graph.track.record(Event.shareUsed("address")); context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, address), null)) }) { Icon(Icons.Rounded.Share, stringResource(R.string.share_address), tint = Pd.colors.ink) }
        }
        Text(stringResource(R.string.address_note), color = Pd.colors.inkSecondary, style = Type.secondary)
    }
}

@Composable
private fun PairingCard(address: String?) {
    val graph = LocalGraph.current
    val pairing by graph.serving.pairing.state.collectAsStateWithLifecycle()
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(pairing.code) { now = System.currentTimeMillis(); while (pairing.isLive(now)) { delay(1000); now = System.currentTimeMillis() } }
    Card(padding = Space.m) {
        val code = pairing.code?.takeIf { pairing.isLive(now) }
        if (code != null) {
            FlowRow(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceAround, itemVerticalAlignment = Alignment.CenterVertically) {
                if (address != null) PairingQr("$address/chat#pair=$code")
                Column {
                    SectionLabel(stringResource(R.string.pairing_code))
                    val spoken = stringResource(R.string.pairing_code_spoken, code.toList().joinToString(" "))
                    Text("${code.take(3)} ${code.drop(3)}", Modifier.padding(vertical = Space.xs, horizontal = Space.xxs).semantics { contentDescription = spoken }, Pd.colors.accent, style = Type.clock.copy(fontWeight = FontWeight.Bold, letterSpacing = 1.sp, textDirection = androidx.compose.ui.text.style.TextDirection.Ltr))
                }
            }
            Stripe(((pairing.expiresAt ?: now) - now).toFloat() / PairingSession.LIFETIME_MILLIS, Modifier.padding(vertical = Space.s))
            val minutes = (((pairing.expiresAt ?: now) - now + 59_999) / 60_000).toInt()
            Text(pluralStringResource(R.plurals.type_code, minutes, graph.words.number(minutes)), color = Pd.colors.inkSecondary, style = Type.secondary)
        } else Text(
            when { pairing.code != null || pairing.ending == PairingSession.Ending.EXPIRED -> stringResource(R.string.code_expired); pairing.ending == PairingSession.Ending.PAIRED -> stringResource(R.string.code_paired); pairing.ending == PairingSession.Ending.TOO_MANY_TRIES -> stringResource(R.string.code_too_many); pairing.hasPaired -> stringResource(R.string.paired_reconnect); else -> stringResource(R.string.get_a_code) },
            Modifier.padding(top = Space.xs).semantics { liveRegion = LiveRegionMode.Polite }, Pd.colors.ink, style = Type.body,
        )
        if (pairing.failureCount > 0 && code != null) Text(stringResource(R.string.wrong_try, pairing.lastFailureAddress ?: "?"), Modifier.padding(top = Space.xxs), Pd.colors.caution, style = Type.secondary)
        PillButton(stringResource(R.string.new_code), { graph.serving.pairing.open(); now = System.currentTimeMillis() }, Modifier.padding(top = Space.xxs), Icons.Rounded.Refresh)
    }
}

/** Only the ten-minute code is in the fragment. The chat page removes it from history before pairing. */
@Composable
private fun PairingQr(link: String) {
    val bits = remember(link) {
        com.google.zxing.qrcode.QRCodeWriter().encode(link, com.google.zxing.BarcodeFormat.QR_CODE, 1, 1)
    }
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        androidx.compose.foundation.Canvas(Modifier.size(132.dp).background(androidx.compose.ui.graphics.Color.White, Corner.icon)) {
            val cell = (size.minDimension / bits.width).toInt().coerceAtLeast(1).toFloat()
            val inset = ((size.minDimension - cell * bits.width) / 2).toInt()
            for (y in 0 until bits.height) for (x in 0 until bits.width) if (bits[x, y]) {
                drawRect(Night, androidx.compose.ui.geometry.Offset(inset + x * cell, inset + y * cell), androidx.compose.ui.geometry.Size(cell, cell))
            }
        }
        Text(stringResource(R.string.scan_to_pair), color = Pd.colors.inkSecondary, style = Type.footnote)
    }
}

@Composable
fun RequestsPage() {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val clock = rememberClock()
    val requests by graph.serving.log.entries.collectAsStateWithLifecycle()
    Page(stringResource(R.string.recent_requests), nav::back, stringResource(R.string.requests_about)) {
        if (requests.isEmpty()) return@Page Empty(Icons.AutoMirrored.Rounded.ListAlt, stringResource(R.string.nothing_asked), stringResource(R.string.nothing_asked_text))
        val latest = requests.firstOrNull { it.generationCompleted && it.tokensPerSecond != null }
        if (latest != null) Card(color = Night) {
            PocketArc(Modifier.fillMaxWidth().height(120.dp), log = graph.serving.log)
            Text(stringResource(R.string.last_reply), Modifier.align(Alignment.CenterHorizontally), Cyan, style = Type.secondary)
            Text(stringResource(R.string.tokens_a_second, "%.1f".format(latest.tokensPerSecond)), Modifier.align(Alignment.CenterHorizontally), androidx.compose.ui.graphics.Color.White, style = Type.figure)
        }
        Card(padding = Space.xs) {
            requests.take(SHOWN).forEachIndexed { i, entry ->
                if (i > 0) RowDivider()
                RequestRow(entry, graph.words.time(entry.at, clock))
            }
        }
        if (requests.size > SHOWN) Text(stringResource(R.string.and_more, graph.words.number(requests.size - SHOWN)), Modifier.padding(horizontal = Space.xs), Pd.colors.inkSecondary, style = Type.secondary)
        TextLink(stringResource(R.string.clear_list), { graph.serving.log.clear() }, icon = Icons.Rounded.DeleteOutline, color = Pd.colors.danger)
    }
}

private const val SHOWN = 60

@Composable
private fun RequestRow(entry: RequestLogEntry, time: String) {
    val graph = LocalGraph.current
    val kind = stringResource(when (entry.kind) {
        RequestLogEntry.Kind.QUESTION -> R.string.asked_question; RequestLogEntry.Kind.PAIRING -> R.string.asked_pairing; RequestLogEntry.Kind.CHAT_PAGE -> R.string.asked_page; RequestLogEntry.Kind.STATUS_CHECK -> R.string.asked_status; RequestLogEntry.Kind.BRAIN_DOWNLOAD -> R.string.asked_download
        RequestLogEntry.Kind.BRAIN_SEARCH -> R.string.asked_search; RequestLogEntry.Kind.BRAIN_LIST -> R.string.asked_list; RequestLogEntry.Kind.UNSUPPORTED -> R.string.asked_unsupported; RequestLogEntry.Kind.OTHER -> R.string.asked_other
    })
    val outcome = stringResource(when (entry.outcome) {
        RequestLogEntry.Outcome.ANSWERING -> R.string.outcome_answering; RequestLogEntry.Outcome.ANSWERED -> R.string.outcome_answered; RequestLogEntry.Outcome.PAIRED -> R.string.outcome_paired; RequestLogEntry.Outcome.NOT_UNDERSTOOD -> R.string.outcome_not_understood; RequestLogEntry.Outcome.WRONG_KEY -> R.string.outcome_wrong_key
        RequestLogEntry.Outcome.WRONG_CODE -> R.string.outcome_wrong_code; RequestLogEntry.Outcome.REFUSED -> R.string.outcome_refused; RequestLogEntry.Outcome.NOT_FOUND -> R.string.outcome_not_found; RequestLogEntry.Outcome.TOO_LONG -> R.string.outcome_too_long; RequestLogEntry.Outcome.STOPPED_EARLY -> R.string.outcome_stopped
        RequestLogEntry.Outcome.NOT_SUPPORTED -> R.string.outcome_unsupported; RequestLogEntry.Outcome.BUSY -> R.string.outcome_busy; RequestLogEntry.Outcome.FAILED -> R.string.outcome_failed
    })
    val good = entry.outcome in setOf(RequestLogEntry.Outcome.ANSWERED, RequestLogEntry.Outcome.PAIRED, RequestLogEntry.Outcome.ANSWERING)
    val speed = entry.tokensPerSecond?.let { stringResource(R.string.tokens_a_second, "%.1f".format(it)) }
    Row(Modifier.fillMaxWidth().padding(Space.xs).semantics(mergeDescendants = true) { }, Arrangement.spacedBy(Space.s)) {
        if (!isLargeText) IconTile(when (entry.kind) {
            RequestLogEntry.Kind.QUESTION -> Icons.AutoMirrored.Rounded.Chat
            RequestLogEntry.Kind.PAIRING -> Icons.Rounded.Key
            RequestLogEntry.Kind.BRAIN_DOWNLOAD, RequestLogEntry.Kind.BRAIN_SEARCH, RequestLogEntry.Kind.BRAIN_LIST -> Icons.Rounded.Apps
            else -> Icons.Rounded.Wifi
        }, small = true, fill = if (good) Pd.colors.accentSoft else Pd.colors.cautionSoft, tint = if (good) Pd.colors.accent else Pd.colors.caution)
        Column(Modifier.weight(1f)) {
            Text(if (entry.kind == RequestLogEntry.Kind.QUESTION) "$kind · ${if (entry.path.startsWith("/api")) "Ollama" else "OpenAI"}" else kind, color = Pd.colors.ink, style = Type.rowTitle)
            Text(listOfNotNull(outcome, entry.clientAddress ?: stringResource(R.string.this_phone), entry.model, speed).joinToString(" · "), color = if (good) Pd.colors.inkSecondary else Pd.colors.caution, style = Type.secondary)
        }
        Text(time, color = Pd.colors.inkSecondary, style = Type.secondary.copy(fontFeatureSettings = "tnum"))
    }
}

private val ConfigurationSaver = Saver<ServerConfiguration, String>({ WireJson.encodeToString(it) }, { WireJson.decodeFromString(it) })

@Composable
fun ServerSettingsPage() {
    val graph = LocalGraph.current
    val connect = LocalConnect.current
    val nav = LocalNav.current
    val toast = LocalToast.current
    val scope = rememberCoroutineScope()
    val copy = rememberCopy(sensitive = true)
    val current by graph.device.server.flow.collectAsStateWithLifecycle()
    var draft by rememberSaveable(stateSaver = ConfigurationSaver) { mutableStateOf(current) }
    var port by rememberSaveable { mutableStateOf(current.port.toString()) }
    var showsKey by rememberSaveable { mutableStateOf(false) }
    var newKey by rememberSaveable { mutableStateOf(false) }
    var samplingOpen by rememberSaveable { mutableStateOf(false) }
    val portNumber = port.toIntOrNull()
    // Android keeps the ports under 1024 for the system, so choosing one could only fail later.
    val portError = when { port.isEmpty() -> stringResource(R.string.enter_port); portNumber == null || portNumber !in 1024..65535 -> stringResource(R.string.port_range); else -> null }
    val ready = draft.copy(port = portNumber ?: draft.port)
    val applied = stringResource(R.string.applied); val notApplied = stringResource(R.string.port_taken)

    Page(stringResource(R.string.server_settings), nav::back, stringResource(R.string.server_settings_about), bottom = {
        BottomBar { PrimaryButton(stringResource(R.string.apply), { scope.launch {
            val ask = current.binding != ready.binding && ready.binding == Binding.LOCAL_NETWORK && graph.device.serverShouldRun.value
            val ok = graph.serving.apply(ready)
            draft = ready
            toast.show(if (ok) applied else notApplied)
            if (ok && ask) connect.localNetwork()
        } }, enabled = portError == null && ready != current) }
    }) {
        Section(stringResource(R.string.network), stringResource(if (draft.binding != current.binding && draft.binding == Binding.LOCAL_NETWORK && !graph.serving.isNetworkAllowed()) R.string.network_primer else R.string.network_note)) {
            MenuRow(stringResource(R.string.reachable_from), draft.binding, Binding.entries.reversed(), { stringResource(if (it == Binding.LOCAL_NETWORK) R.string.devices_on_wifi else R.string.this_phone_only) }) { draft = draft.copy(binding = it) }
            RowDivider()
            Box(Modifier.padding(Space.xs)) { Field(port, { port = it.filter(Char::isDigit).take(5) }, stringResource(R.string.port), keyboard = KeyboardOptions(keyboardType = KeyboardType.Number), error = portError) }
        }
        Section(stringResource(R.string.access), stringResource(R.string.access_note)) {
            SwitchRow(stringResource(R.string.require_key), draft.requiresAuth, { draft = draft.copy(requiresAuth = it) })
            if (draft.requiresAuth) {
                RowDivider()
                Row(Modifier.fillMaxWidth().padding(horizontal = Space.xs), Arrangement.spacedBy(Space.s), Alignment.CenterVertically) {
                    val hidden = stringResource(R.string.hidden)
                    Column(Modifier.weight(1f)) {
                        Text(stringResource(if (draft.apiKey == current.apiKey) R.string.key else R.string.new_key_waiting), color = Pd.colors.inkSecondary, style = Type.footnote)
                        if (showsKey) SelectionContainer { Text(draft.apiKey, color = Pd.colors.ink, style = Type.mono) } else Text("••••••••••••", Modifier.semantics { contentDescription = hidden }, Pd.colors.ink, style = Type.mono)
                    }
                    TextLink(stringResource(if (showsKey) R.string.hide else R.string.show), { showsKey = !showsKey })
                }
                RowDivider()
                ListRow(stringResource(R.string.copy_key), icon = Icons.Rounded.ContentCopy, onClick = { copy(draft.apiKey) })
                RowDivider()
                ListRow(stringResource(R.string.make_new_key), stringResource(R.string.make_new_key_about), Icons.Rounded.Key, onClick = { newKey = true })
            }
            RowDivider()
            SwitchRow(stringResource(R.string.allow_cors), draft.allowCors, { draft = draft.copy(allowCors = it) }, stringResource(R.string.allow_cors_about))
        }
        Section(stringResource(R.string.answers), stringResource(R.string.answers_note)) {
            SwitchRow(stringResource(R.string.think_first), draft.thinksForOthers, { draft = draft.copy(thinksForOthers = it) }, stringResource(R.string.think_first_about))
            RowDivider()
            StepRow(stringResource(R.string.context_limit), draft.maxContextTokens, 512..32768, 512, stringResource(R.string.tokens, graph.words.number(draft.maxContextTokens))) { draft = draft.copy(maxContextTokens = it) }
            RowDivider()
            StepRow(stringResource(R.string.requests_at_once), draft.maxConcurrentRequests, 1..4, 1, graph.words.number(draft.maxConcurrentRequests)) { draft = draft.copy(maxConcurrentRequests = it) }
            RowDivider()
            SwitchRow(stringResource(R.string.use_gpu), draft.usesGpu, { draft = draft.copy(usesGpu = it) }, stringResource(R.string.use_gpu_about))
        }
        Section(stringResource(R.string.this_phone_title), stringResource(R.string.this_phone_note)) {
            SwitchRow(stringResource(R.string.keep_awake), draft.keepAwakeWhileServing, { draft = draft.copy(keepAwakeWhileServing = it) }, stringResource(R.string.keep_awake_about))
            RowDivider()
            MenuRow(stringResource(R.string.pause_when_hot), draft.thermalTolerance, ThermalTolerance.entries, { stringResource(when (it) { ThermalTolerance.PAUSES_WHEN_HOT -> R.string.when_hot; ThermalTolerance.PAUSES_ONLY_WHEN_CRITICAL -> R.string.when_very_hot; ThermalTolerance.NEVER -> R.string.never }) }) { draft = draft.copy(thermalTolerance = it) }
            RowDivider()
            val floor = (draft.pauseBelowBattery * 100).roundToInt()
            StepRow(stringResource(R.string.pause_below), floor, 0..50, 5, if (floor == 0) stringResource(R.string.never) else stringResource(R.string.percent, floor)) { draft = draft.copy(pauseBelowBattery = it / 100.0) }
        }
        Card(padding = Space.xs) {
            ListRow(stringResource(R.string.sampling), stringResource(R.string.sampling_note), Icons.Rounded.Tune, onClick = { samplingOpen = !samplingOpen }, trailing = { Icon(if (samplingOpen) Icons.Rounded.Remove else Icons.Rounded.Add, stringResource(if (samplingOpen) R.string.hide else R.string.show), tint = Pd.colors.accent) })
            if (!samplingOpen) return@Card
            RowDivider()
            val s = draft.sampling
            SlideRow(stringResource(R.string.temperature), s.temperature, 0.0..2.0, 0.05) { draft = draft.copy(sampling = s.copy(temperature = it)) }
            SlideRow(stringResource(R.string.top_p), s.topP, 0.0..1.0, 0.01) { draft = draft.copy(sampling = s.copy(topP = it)) }
            StepRow(stringResource(R.string.top_k), s.topK, 0..200, 5, if (s.topK == 0) stringResource(R.string.all) else graph.words.number(s.topK)) { draft = draft.copy(sampling = s.copy(topK = it)) }
            SlideRow(stringResource(R.string.repeat_penalty), s.repeatPenalty, 1.0..2.0, 0.01) { draft = draft.copy(sampling = s.copy(repeatPenalty = it)) }
            RowDivider()
            SwitchRow(stringResource(R.string.fixed_seed), s.seed != null, { draft = draft.copy(sampling = s.copy(seed = if (it) 0 else null)) }, stringResource(R.string.fixed_seed_about))
            s.seed?.let { seed -> Box(Modifier.padding(Space.xs)) { Field(seed.toString(), { text -> draft = draft.copy(sampling = s.copy(seed = text.filter(Char::isDigit).take(9).toLongOrNull() ?: 0)) }, stringResource(R.string.seed), keyboard = KeyboardOptions(keyboardType = KeyboardType.Number)) } }
            RowDivider()
            ListRow(stringResource(R.string.put_defaults_back), icon = Icons.Rounded.Refresh, onClick = { draft = draft.copy(sampling = SamplingParameters()) })
        }
    }
    if (newKey) Confirm(stringResource(R.string.new_key_title), stringResource(R.string.new_key_text), stringResource(R.string.make_new_key), { newKey = false }) { draft = draft.copy(apiKey = ServerConfiguration.generateApiKey()) }
}

@Composable
private fun StepRow(title: String, value: Int, range: IntRange, step: Int, shown: String, onChange: (Int) -> Unit) = FlowRow(
    Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = Space.xs).semantics { stateDescription = shown }, Arrangement.SpaceBetween, itemVerticalAlignment = Alignment.CenterVertically,
) {
    Column(Modifier.padding(vertical = Space.xs)) { Text(title, color = Pd.colors.ink, style = Type.rowTitle); Text(shown, color = Pd.colors.accent, style = Type.secondary.copy(fontWeight = FontWeight.Medium)) }
    Row {
        for ((icon, label, next) in listOf(Triple(Icons.Rounded.Remove, R.string.less_named, value - step), Triple(Icons.Rounded.Add, R.string.more_named, value + step))) {
            val can = next in range || value != range.first && next < range.first || value != range.last && next > range.last
            IconButton({ onChange(next.coerceIn(range)) }, enabled = can) { Box(Modifier.size(36.dp).background(Pd.colors.fill, Corner.pill), Alignment.Center) { Icon(icon, stringResource(label, title), Modifier.size(20.dp), if (can) Pd.colors.ink else Pd.colors.inkTertiary) } }
        }
    }
}

@Composable
private fun SlideRow(title: String, value: Double, range: ClosedFloatingPointRange<Double>, step: Double, onChange: (Double) -> Unit) = Column(Modifier.fillMaxWidth().padding(horizontal = Space.xs, vertical = Space.xxs)) {
    val shown = "%.2f".format(value)
    Row { Text(title, Modifier.weight(1f), Pd.colors.ink, style = Type.rowTitle); Text(shown, color = Pd.colors.accent, style = Type.secondary.copy(fontWeight = FontWeight.Medium, fontFeatureSettings = "tnum")) }
    val slider = remember(range) { SliderState(value.toFloat(), trackRange = range.start.toFloat()..range.endInclusive.toFloat()) }
    slider.value = value.toFloat()
    Slider(slider, { onChange((it / step).roundToInt() * step) }, Modifier.semantics { contentDescription = title; stateDescription = shown }, colors = SliderDefaults.colors(inactiveTrackColor = Pd.colors.track))
}
