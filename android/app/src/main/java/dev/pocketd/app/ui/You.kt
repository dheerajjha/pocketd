package dev.pocketd.app.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.OpenInNew
import androidx.compose.material.icons.rounded.BarChart
import androidx.compose.material.icons.rounded.Code
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.Description
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.Inventory2
import androidx.compose.material.icons.rounded.LaptopMac
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.MonitorHeart
import androidx.compose.material.icons.automirrored.rounded.Notes
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material.icons.rounded.Policy
import androidx.compose.material.icons.rounded.Psychology
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Replay
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material.icons.rounded.Widgets
import androidx.compose.material.icons.rounded.CalendarToday
import androidx.compose.material.icons.rounded.Alarm
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import dev.pocketd.app.BuildConfig
import dev.pocketd.app.R
import dev.pocketd.app.data.Prefs
import dev.pocketd.app.domain.brain.BrainStatus
import dev.pocketd.app.domain.chat.Source
import dev.pocketd.app.domain.day.Access
import dev.pocketd.app.domain.track.Event
import dev.pocketd.app.server.ServerState
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

const val PRIVACY_URL = "https://dheerajjha.github.io/pocketd/"
const val SOURCE_URL = "https://github.com/dheerajjha/pocketd"

@Composable
fun YouPage() {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val context = LocalContext.current
    val name by graph.prefs.name.flow.collectAsStateWithLifecycle()
    val instructions by graph.prefs.instructions.flow.collectAsStateWithLifecycle()
    val brain by graph.brains.status.collectAsStateWithLifecycle()
    val loaded by graph.brains.loaded.collectAsStateWithLifecycle()
    val isPro by graph.pro.isPro.collectAsStateWithLifecycle()
    val server by graph.serving.state.collectAsStateWithLifecycle()
    val networkAllowed by graph.serving.networkAllowed.collectAsStateWithLifecycle()
    var naming by rememberSaveable { mutableStateOf(false) }
    var addingWidget by rememberSaveable { mutableStateOf(false) }
    val widgets = remember(context) { android.appwidget.AppWidgetManager.getInstance(context) }

    Page(stringResource(R.string.you), nav::back) {
        Row(Modifier.fillMaxWidth().clip(Corner.icon).clickable(role = Role.Button, onClickLabel = stringResource(R.string.change_name)) { naming = true }.padding(Space.xs), Arrangement.spacedBy(Space.m), Alignment.CenterVertically) {
            Avatar(name, 56.dp)
            Text(name.ifBlank { stringResource(R.string.add_your_name) }, Modifier.weight(1f, fill = false), Pd.colors.ink, style = Type.headline)
            Icon(Icons.Rounded.Edit, null, Modifier.size(18.dp), Pd.colors.inkSecondary)
        }
        Sources("settings")
        Section(stringResource(R.string.brain)) {
            ListRow(loaded?.displayName ?: graph.brains.chosen()?.displayName ?: stringResource(R.string.no_brain_yet), brainLine(brain), Icons.Rounded.Psychology, onClick = { nav.go(Route.BRAIN) })
        }
        Section(stringResource(R.string.use_from_laptop)) {
            val line = when (val state = server) { is ServerState.Running -> if (!networkAllowed || state.host == "127.0.0.1") stringResource(R.string.on_this_phone_only) else stringResource(R.string.on_at, "${state.host}:${state.port}"); ServerState.Starting -> stringResource(R.string.server_starting); is ServerState.Failed -> stringResource(R.string.server_failed); ServerState.Stopped -> stringResource(R.string.laptop_line) }
            ListRow(stringResource(R.string.other_devices), line, Icons.Rounded.LaptopMac, badge = if (!isPro) ({ ProBadge() }) else null, onClick = { nav.go(Route.DEVICES) })
        }
        Card(padding = Space.xs) {
            ListRow(stringResource(R.string.privacy), stringResource(R.string.privacy_line), Icons.Rounded.Lock, onClick = { nav.go(Route.PRIVACY) })
            if (widgets?.isRequestPinAppWidgetSupported == true) {
                RowDivider()
                ListRow(stringResource(R.string.add_widget), icon = Icons.Rounded.Widgets, onClick = { addingWidget = true })
            }
        }
        Section(stringResource(R.string.about)) {
            ProRows()
            RowDivider()
            ListRow(stringResource(R.string.rate), icon = Icons.Rounded.Star, onClick = { context.openListing() })
            RowDivider()
            ListRow(stringResource(R.string.privacy_policy), icon = Icons.Rounded.Policy, onClick = { context.openLink(PRIVACY_URL) })
            RowDivider()
            ListRow(stringResource(R.string.replay_intro), icon = Icons.Rounded.Replay, onClick = { nav.go(Route.INTRO) })
            RowDivider()
            ListRow(stringResource(R.string.about_pocketd), stringResource(R.string.version_named, BuildConfig.VERSION_NAME), Icons.Rounded.Info, onClick = { nav.go(Route.ABOUT) })
        }
        Section(stringResource(R.string.advanced)) {
            ListRow(stringResource(R.string.instructions), if (instructions.isBlank() || instructions == Prefs.STANDARD_INSTRUCTIONS) stringResource(R.string.standard) else dev.pocketd.app.domain.day.clipped(instructions), Icons.AutoMirrored.Rounded.Notes, onClick = { nav.go(Route.INSTRUCTIONS) })
            RowDivider()
            ListRow(stringResource(R.string.server_settings), stringResource(R.string.server_settings_line), Icons.Rounded.Tune, onClick = { nav.go(Route.SERVER) })
            RowDivider()
            ListRow(stringResource(R.string.diagnostics), stringResource(R.string.diagnostics_line), Icons.Rounded.MonitorHeart, onClick = { nav.go(Route.DIAGNOSTICS) })
        }
    }
    if (addingWidget) Sheet({ addingWidget = false }) {
        Text(stringResource(R.string.widget_picker), color = Pd.colors.ink, style = Type.title)
        fun pin(provider: Class<*>) {
            val component = android.content.ComponentName(context, provider)
            if (widgets.requestPinAppWidget(component, null, null)) addingWidget = false
            else android.widget.Toast.makeText(context, R.string.outcome_failed, android.widget.Toast.LENGTH_SHORT).show()
        }
        Card(padding = Space.s) {
            ListRow(stringResource(R.string.today), stringResource(R.string.widget_today_about), Icons.Rounded.CalendarToday, onClick = { pin(dev.pocketd.app.widget.TodayWidgetReceiver::class.java) })
            RowDivider()
            ListRow(stringResource(R.string.routines), stringResource(R.string.widget_routines_about), Icons.Rounded.Alarm, onClick = { pin(dev.pocketd.app.widget.RoutinesWidgetReceiver::class.java) })
        }
    }
    if (naming) {
        var draft by rememberSaveable { mutableStateOf(name) }
        AlertDialog({ naming = false }, { TextButton({ graph.prefs.name.value = draft.trim(); naming = false }) { Text(stringResource(R.string.save)) } }, dismissButton = { TextButton({ naming = false }) { Text(stringResource(R.string.cancel)) } }, title = { Text(stringResource(R.string.name_question)) },
            text = { Column(verticalArrangement = Arrangement.spacedBy(Space.s)) { Text(stringResource(R.string.name_use)); Field(draft, { draft = it.take(40) }, stringResource(R.string.your_name), keyboard = KeyboardOptions(KeyboardCapitalization.Words)) } })
    }
}

/** What the brain can do right now, without its name. */
@Composable
fun brainLine(status: BrainStatus): String = when (status) {
    BrainStatus.Ready -> stringResource(R.string.brain_ready)
    BrainStatus.CannotReadYourDay -> stringResource(R.string.chat_only)
    BrainStatus.Loading -> stringResource(R.string.getting_ready)
    is BrainStatus.Arriving -> status.minutesLeft?.let { stringResource(R.string.getting_ready_about, it) } ?: stringResource(R.string.getting_ready)
    is BrainStatus.Failed -> stringResource(R.string.wouldnt_start)
    is BrainStatus.None -> stringResource(if (status.hasDownloaded) R.string.starts_when_needed else R.string.choose_how)
}

/** The two things on the phone Pocketd can be let into, each with its own switch. */
@Composable
fun Sources(from: String, note: String = stringResource(R.string.what_pocketd_sees_note)) {
    val graph = LocalGraph.current
    val connect = LocalConnect.current
    val context = LocalContext.current
    val snapshot by graph.today.snapshot.collectAsStateWithLifecycle()
    Section(stringResource(R.string.what_pocketd_sees), note) {
        for ((i, pair) in listOf(Source.CALENDAR to snapshot.calendar, Source.HEALTH to snapshot.health).withIndex()) {
            val (source, access) = pair
            if (i > 0) RowDivider()
            val does = stringResource(if (source == Source.CALENDAR) R.string.calendar_does else R.string.health_does)
            when (access) {
                Access.UNAVAILABLE -> ListRow(graph.words.source(source), stringResource(R.string.no_health_here), source.icon())
                Access.REFUSED -> ListRow(graph.words.source(source), stringResource(R.string.off_in_settings), source.icon(), trailing = { TextLink(stringResource(R.string.open_settings), { if (source == Source.HEALTH) context.openHealthSettings() else context.openAppSettings() }) })
                // Turning one on goes through the system's own question, so it reads Continue and not a switch that might spring back.
                Access.OFF -> ListRow(graph.words.source(source), does, source.icon(), trailing = { PillButton(stringResource(R.string.action_continue), { connect.source(source, from) }, description = stringResource(R.string.continue_with, graph.words.source(source))) })
                Access.CONNECTED -> SwitchRow(graph.words.source(source), true, { graph.today.disconnect(source) }, does, source.icon())
            }
        }
    }
}

@Composable
fun InstructionsPage() {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val toast = LocalToast.current
    val saved = stringResource(R.string.saved)
    val current by graph.prefs.instructions.flow.collectAsStateWithLifecycle()
    var draft by rememberSaveable { mutableStateOf(current) }
    Page(stringResource(R.string.instructions), nav::back, stringResource(R.string.instructions_about), bottom = {
        BottomBar {
            PrimaryButton(stringResource(R.string.save), { graph.prefs.instructions.value = draft.trim(); draft = draft.trim(); toast.show(saved) }, enabled = draft.trim() != current)
            if (draft != Prefs.STANDARD_INSTRUCTIONS) TextLink(stringResource(R.string.use_standard), { draft = Prefs.STANDARD_INSTRUCTIONS }, Modifier.align(Alignment.CenterHorizontally), color = Pd.colors.inkSecondary)
        }
    }) {
        Field(draft, { draft = it.take(2000) }, stringResource(R.string.instructions), lines = 6)
        Text(stringResource(R.string.instructions_example), Modifier.padding(horizontal = Space.xs), Pd.colors.inkSecondary, style = Type.footnote)
    }
}

@Composable
fun DiagnosticsPage() {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val toast = LocalToast.current
    val copy = rememberCopy()
    val cleared = stringResource(R.string.log_cleared)
    var version by remember { mutableIntStateOf(0) }
    val text = remember(version) { graph.diagnostics.export(graph.brains.loaded.value?.id, graph.brains.engine.contextWindow ?: graph.device.server.value.maxContextTokens) }
    Page(stringResource(R.string.diagnostics), nav::back, stringResource(R.string.diagnostics_about)) {
        Section(stringResource(R.string.whats_in_it), stringResource(R.string.diagnostics_note)) {
            ListRow(stringResource(R.string.copy_log), icon = Icons.Rounded.ContentCopy, onClick = { graph.track.record(Event.shareUsed("diagnostics")); copy(text) })
            RowDivider()
            ListRow(stringResource(R.string.refresh_log), icon = Icons.Rounded.Refresh, onClick = { version++ })
            RowDivider()
            ListRow(stringResource(R.string.clear_log), icon = Icons.Rounded.DeleteOutline, onClick = { graph.diagnostics.clear(); version++; toast.show(cleared) })
        }
        Section(stringResource(R.string.log), stringResource(R.string.log_keeps, graph.words.number(dev.pocketd.app.data.Diagnostics.CAPACITY)), Space.m) {
            if (text.isEmpty()) Text(stringResource(R.string.log_empty), color = Pd.colors.inkSecondary, style = Type.secondary) else SelectionContainer { Text(text, color = Pd.colors.ink, style = Type.mono.copy(fontSize = Type.label.fontSize, lineHeight = Type.footnote.lineHeight)) }
        }
    }
}

@Composable
fun AboutPage() {
    val nav = LocalNav.current
    val context = LocalContext.current
    Page(stringResource(R.string.app_name), nav::back, stringResource(R.string.tagline)) {
        AppMark(72.dp)
        Section(stringResource(R.string.this_build)) { ValueRow(stringResource(R.string.version), BuildConfig.VERSION_NAME); RowDivider(); ValueRow(stringResource(R.string.build), BuildConfig.VERSION_CODE.toString()) }
        Section(stringResource(R.string.open_source), stringResource(R.string.open_source_note)) {
            ListRow(stringResource(R.string.source), "github.com/dheerajjha/pocketd", Icons.Rounded.Code, onClick = { context.openLink(SOURCE_URL) })
            for ((name, about, link) in listOf(
                Triple(R.string.lib_litert, R.string.lib_litert_about, "https://github.com/google-ai-edge/LiteRT-LM"), Triple(R.string.lib_okhttp, R.string.lib_okhttp_about, "https://github.com/square/okhttp"),
                Triple(R.string.lib_zxing, R.string.lib_zxing_about, "https://github.com/zxing/zxing"),
                Triple(R.string.lib_kotlin, R.string.lib_kotlin_about, "https://github.com/Kotlin"), Triple(R.string.lib_androidx, R.string.lib_androidx_about, "https://developer.android.com/jetpack/androidx"), Triple(R.string.lib_mixpanel, R.string.lib_mixpanel_about, "https://github.com/mixpanel/mixpanel-android"),
            )) { RowDivider(); ListRow(stringResource(name), stringResource(about), Icons.Rounded.Inventory2, onClick = { context.openLink(link) }) }
        }
    }
}

// Privacy

@Composable
fun PrivacyPage() {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val toast = LocalToast.current
    val context = LocalContext.current
    val sharing by graph.track.sharing.flow.collectAsStateWithLifecycle()
    val chats by graph.chats.history.collectAsStateWithLifecycle()
    var asking by rememberSaveable { mutableStateOf<String?>(null) }
    val deleted = stringResource(R.string.deleted)
    Page(stringResource(R.string.privacy), nav::back) {
        Card(color = Night) {
            Column(verticalArrangement = Arrangement.spacedBy(Space.s)) {
                Icon(Icons.Rounded.Lock, null, Modifier.size(32.dp), Cyan)
                Text(stringResource(R.string.on_device), Modifier.semantics { heading() }, androidx.compose.ui.graphics.Color.White, style = Type.headline)
                Text(stringResource(R.string.on_device_about), color = androidx.compose.ui.graphics.Color(0xFFC2D6DF), style = Type.body)
            }
        }
        Section(stringResource(R.string.who_can_see)) {
            ListRow(stringResource(R.string.no_account), icon = Icons.Rounded.Person)
            RowDivider()
            ListRow(stringResource(R.string.paired_see), stringResource(R.string.paired_see_about), Icons.Rounded.LaptopMac)
        }
        Section(stringResource(R.string.what_leaves), stringResource(R.string.what_leaves_note)) {
            ListRow(stringResource(R.string.brain_downloads), stringResource(R.string.brain_downloads_about), Icons.Rounded.Download)
            RowDivider()
            SwitchRow(stringResource(R.string.share_usage), sharing, { graph.track.sharing.value = it }, stringResource(R.string.share_usage_about), Icons.Rounded.BarChart)
        }
        Section(stringResource(R.string.what_you_can_delete)) {
            val kept = chats?.count { !it.isEmpty }
            if (kept == null) androidx.compose.material3.LinearProgressIndicator(Modifier.fillMaxWidth())
            else if (kept == 0) ListRow(stringResource(R.string.conversations), stringResource(R.string.none_here), Icons.Rounded.DeleteOutline)
            else ListRow(stringResource(R.string.delete_conversations), pluralStringResource(R.plurals.conversations, kept, graph.words.number(kept)), Icons.Rounded.DeleteOutline, danger = true, onClick = { asking = "chats" })
            RowDivider()
            ListRow(stringResource(R.string.delete_everything), stringResource(R.string.delete_everything_about), Icons.Rounded.DeleteOutline, danger = true, onClick = { asking = "everything" })
        }
        Card(padding = Space.xs) { ListRow(stringResource(R.string.privacy_details), stringResource(R.string.privacy_details_line), Icons.Rounded.Description, onClick = { nav.go(Route.PRIVACY_DETAILS) }) }
    }
    if (asking == "chats") Confirm(stringResource(R.string.delete_conversations_title), stringResource(R.string.delete_conversations_text), stringResource(R.string.delete), { asking = null }) { graph.scope.launch { if (graph.chats.deleteAll()) toast.show(deleted) } }
    if (asking == "everything") Confirm(stringResource(R.string.delete_everything_title), stringResource(R.string.delete_everything_text), stringResource(R.string.delete), { asking = null }) {
        graph.serving.turnOff()
        // The system's own way of forgetting an app: files, settings, alarms and permissions, in one step it can't do half of.
        context.getSystemService(android.app.ActivityManager::class.java).clearApplicationUserData()
    }
}

@Composable
fun PrivacyDetailsPage() {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val context = LocalContext.current
    val snapshot by graph.today.snapshot.collectAsStateWithLifecycle()
    data class Sizes(val brains: Long = 0, val chats: Long = 0, val day: Long = 0, val cache: Long = 0)
    val sizes by produceState(Sizes()) {
        value = withContext(Dispatchers.IO) {
            fun size(file: java.io.File): Long = file.walkTopDown().filter { it.isFile }.sumOf { it.length() }
            fun db(name: String) = listOf(name, "$name-wal", "$name-shm").sumOf { context.getDatabasePath(it).length() }
            Sizes(graph.store.bytesUsed(), db("chats.db") + size(java.io.File(context.noBackupFilesDir, "photos")), db("day.db") + listOf("today.json", "brief.json").sumOf { java.io.File(context.noBackupFilesDir, it).length() }, size(context.cacheDir))
        }
    }
    fun allowed(access: Access) = when (access) { Access.CONNECTED -> R.string.allowed; Access.UNAVAILABLE -> R.string.not_here; Access.REFUSED -> R.string.not_allowed; Access.OFF -> R.string.not_connected }
    Page(stringResource(R.string.privacy_details), nav::back) {
        Section(stringResource(R.string.on_this_phone), stringResource(R.string.on_this_phone_note)) {
            ValueRow(stringResource(R.string.brains), graph.words.bytes(sizes.brains)); RowDivider()
            ValueRow(stringResource(R.string.conversations), graph.words.bytes(sizes.chats)); RowDivider()
            ValueRow(stringResource(R.string.reminders_and_routines), graph.words.bytes(sizes.day)); RowDivider()
            ValueRow(stringResource(R.string.temporary_files), graph.words.bytes(sizes.cache))
        }
        Section(stringResource(R.string.leaves_the_phone)) {
            Fact(R.string.leaves_search, R.string.leaves_search_about); RowDivider()
            Fact(R.string.leaves_download, R.string.leaves_download_about); RowDivider()
            Fact(R.string.leaves_usage, R.string.leaves_usage_about); RowDivider()
            Fact(R.string.leaves_play, R.string.leaves_play_about)
        }
        Section(stringResource(R.string.permissions)) {
            ValueRow(stringResource(R.string.calendar), stringResource(allowed(snapshot.calendar))); Text(stringResource(R.string.calendar_permission_note), Modifier.padding(horizontal = Space.xs).padding(bottom = Space.xs), Pd.colors.inkSecondary, style = Type.footnote); RowDivider()
            ValueRow(stringResource(R.string.health), stringResource(allowed(snapshot.health))); Text(stringResource(R.string.health_permission_note), Modifier.padding(horizontal = Space.xs).padding(bottom = Space.xs), Pd.colors.inkSecondary, style = Type.footnote); RowDivider()
            Text(android.icu.text.ListFormatter.getInstance(graph.words.locale).format(dev.pocketd.app.domain.day.HealthFocus.entries.map(graph.words::metric)), Modifier.padding(Space.xs), Pd.colors.inkSecondary, style = Type.footnote)
            if (snapshot.health != Access.UNAVAILABLE) ListRow("Health Connect", stringResource(R.string.open_settings), Icons.Rounded.MonitorHeart, onClick = { context.openHealthSettings() })
            ListRow(stringResource(R.string.open_settings), icon = Icons.AutoMirrored.Rounded.OpenInNew, onClick = { context.openAppSettings() })
        }
        Section(stringResource(R.string.fine_print), padding = Space.m) {
            Column(verticalArrangement = Arrangement.spacedBy(Space.s)) { for (line in listOf(R.string.fine_print_backup, R.string.fine_print_serving, R.string.fine_print_health, R.string.fine_print_clipboard)) Text(stringResource(line), color = Pd.colors.inkSecondary, style = Type.secondary) }
        }
    }
}

@Composable
private fun Fact(title: Int, about: Int) = Column(Modifier.fillMaxWidth().padding(Space.xs)) { Text(stringResource(title), color = Pd.colors.ink, style = Type.rowTitle); Text(stringResource(about), color = Pd.colors.inkSecondary, style = Type.secondary) }
