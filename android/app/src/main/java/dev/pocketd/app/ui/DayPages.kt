package dev.pocketd.app.ui

import android.content.ContentUris
import android.content.Intent
import android.net.Uri
import android.provider.CalendarContract
import androidx.compose.foundation.clickable
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.Spacer
import androidx.compose.ui.draw.clip
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Circle
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Directions
import androidx.compose.material.icons.rounded.MoreTime
import androidx.compose.material.icons.rounded.NotificationsOff
import androidx.compose.material.icons.rounded.WbTwilight
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import dev.pocketd.app.R
import dev.pocketd.app.data.HealthSource
import dev.pocketd.app.domain.chat.Entry
import dev.pocketd.app.domain.chat.Source
import dev.pocketd.app.domain.chat.Suggestion
import dev.pocketd.app.domain.chat.Topic
import dev.pocketd.app.domain.day.Access
import dev.pocketd.app.domain.day.AnswerCard
import dev.pocketd.app.domain.day.Clock
import dev.pocketd.app.domain.day.DayAgenda
import dev.pocketd.app.domain.day.DayEvent
import dev.pocketd.app.domain.day.DayReminder
import dev.pocketd.app.domain.day.HealthFocus
import dev.pocketd.app.domain.day.Read
import dev.pocketd.app.domain.day.ReminderAgenda
import dev.pocketd.app.domain.day.Repeat
import dev.pocketd.app.domain.day.Tile
import dev.pocketd.app.domain.day.Verdict
import dev.pocketd.app.notify.Notifications
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneOffset

/** Why a page is empty and the one way to fill it. The words come before the system's question, which can be answered either way. */
@Composable
fun ConnectCard(source: Source, access: Access, from: String) {
    val connect = LocalConnect.current
    val context = LocalContext.current
    val graph = LocalGraph.current
    val health = source == Source.HEALTH
    val needsUpdate = health && graph.health.availability == HealthSource.Availability.NEEDS_UPDATE
    Card {
        Column(verticalArrangement = Arrangement.spacedBy(Space.s)) {
            Emblem(source.icon())
            Text(graph.words.source(source), color = Pd.colors.ink, style = Type.headline)
            Text(stringResource(when { access == Access.UNAVAILABLE -> R.string.no_health_here; needsUpdate -> R.string.health_needs_update; access == Access.REFUSED -> if (health) R.string.health_refused else R.string.calendar_refused; health -> R.string.health_primer; else -> R.string.calendar_primer }), color = Pd.colors.inkSecondary, style = Type.body)
            if (access != Access.UNAVAILABLE) PrimaryButton(stringResource(if (access == Access.REFUSED) R.string.open_settings else R.string.action_continue), { if (access != Access.REFUSED) connect.source(source, from) else if (health) context.openHealthSettings() else context.openAppSettings() })
        }
    }
}

@Composable
private fun Loaded(content: @Composable (Clock) -> Unit) = content(rememberClock())

// Your day

@Composable
fun DayPage() = Loaded { clock ->
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val context = LocalContext.current
    val snapshot by graph.today.snapshot.collectAsStateWithLifecycle()
    val agenda = remember(snapshot, clock.now) { DayAgenda.of(snapshot.events, clock) }
    val on = snapshot.calendar.isReadable
    val toast = LocalToast.current
    val missing = stringResource(R.string.no_calendar_here)
    Page(stringResource(R.string.your_day), nav::back, if (on && !agenda.isEmpty) graph.words.agendaSummary(agenda, clock) else null, bottom = { AskDock(if (on && agenda.isEmpty) Suggestion.THIS_WEEK else Suggestion.TOMORROW, stringResource(R.string.ask_anything_else), Entry.Page(Topic.DAY)) }) {
        if (!on) return@Page ConnectCard(Source.CALENDAR, snapshot.calendar, "today")
        if (agenda.isEmpty) {
            PocketdTheme(dark = true) {
                Card(color = Night) {
                    Column(Modifier.fillMaxWidth().padding(vertical = Space.s), Arrangement.spacedBy(Space.s), Alignment.CenterHorizontally) {
                        Emblem(Icons.Rounded.WbTwilight)
                        Text(graph.words.agendaSummary(agenda, clock), color = Pd.colors.ink, style = Type.title, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
                        Text(stringResource(R.string.no_events_tomorrow), color = Cyan, style = Type.body, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
                    }
                }
            }
            if (snapshot.reminders.isReadable) Card(padding = Space.xs) {
                val due = graph.words.tile(Tile.DUE, Verdict.of(Tile.DUE, snapshot, clock), clock)
                ListRow(stringResource(R.string.reminders), due.sentence, Tile.DUE.icon(), onClick = { nav.go(Route.REMINDERS) })
            }
        }
        for ((title, events) in listOf(R.string.now to agenda.now, R.string.later_today to agenda.later, R.string.tomorrow to agenda.tomorrow)) {
            if (events.isEmpty()) continue
            Section(stringResource(title)) {
                events.forEachIndexed { i, event ->
                    if (i > 0) RowDivider()
                    EventRow(event, clock) { runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, ContentUris.withAppendedId(CalendarContract.Events.CONTENT_URI, event.id)).putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, event.start).putExtra(CalendarContract.EXTRA_EVENT_END_TIME, event.end)) }.onFailure { toast.show(missing) } }
                }
            }
        }
    }
}

@Composable
private fun EventRow(event: DayEvent, clock: Clock, onOpen: () -> Unit) {
    val graph = LocalGraph.current
    val context = LocalContext.current
    val time = if (event.allDay) stringResource(R.string.all_day) else stringResource(R.string.day_range, graph.words.time(event.start, clock), graph.words.eventEnd(event, clock))
    Row(Modifier.fillMaxWidth().clip(Corner.icon).clickable(role = Role.Button, onClick = onOpen).heightIn(min = 68.dp).padding(start = Space.xs, top = Space.s, bottom = Space.s), Arrangement.spacedBy(Space.s), Alignment.CenterVertically) {
        Box(Modifier.size(9.dp).background(if (event.isOn(clock.now)) Pd.colors.accent else Pd.colors.progress.last(), Corner.pill))
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            Text(time, color = Pd.colors.accent, style = Type.secondary.copy(fontWeight = androidx.compose.ui.text.font.FontWeight.SemiBold, fontFeatureSettings = "tnum"))
            Text(event.title, color = Pd.colors.ink, style = Type.rowTitle)
            event.location?.let { Text(it, color = Pd.colors.inkSecondary, style = Type.secondary) }
        }
        event.location?.let { place -> IconButton({ context.openLink("geo:0,0?q=" + Uri.encode(place)) }) { Icon(Icons.Rounded.Directions, stringResource(R.string.directions_to, place), tint = Pd.colors.accent) } }
    }
}

// Reminders

@Composable
fun RemindersPage() = Loaded { clock ->
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val context = LocalContext.current
    val connect = LocalConnect.current
    val open by graph.reminders.open.collectAsStateWithLifecycle()
    val agenda = remember(open, clock.now) { ReminderAgenda.of(open.orEmpty(), clock) }
    var editing by rememberSaveable { mutableStateOf<String?>(null) }
    var canRing by remember { mutableStateOf(true) }
    var onTime by remember { mutableStateOf(true) }
    LifecycleResumeEffect(Unit) { canRing = Notifications.areAllowed(context); onTime = graph.reminders.ringsOnTime; onPauseOrDispose { } }
    Page(
        stringResource(R.string.reminders), nav::back, if (open == null) null else if (agenda.isEmpty) stringResource(R.string.list_is_clear) else graph.words.reminderSummary(agenda, clock),
        actions = { IconButton({ editing = NEW_REMINDER }) { Icon(Icons.Rounded.Add, stringResource(R.string.add_reminder), tint = Pd.colors.ink) } },
        bottom = { AskDock(Suggestion.REMIND_ME, stringResource(R.string.ask_anything_else), Entry.Page(Topic.REMINDERS)) },
    ) {
        if (open == null) return@Page
        val dated = open.orEmpty().any { it.due != null }
        if (dated && !canRing) NoticeCard(Icons.Rounded.NotificationsOff, stringResource(R.string.reminders_cannot_ring), tint = Pd.colors.caution, link = stringResource(R.string.action_continue), onLink = { connect.notifications() })
        else if (open.orEmpty().any { it.dueHasTime } && !onTime) NoticeCard(Icons.Rounded.MoreTime, stringResource(R.string.reminders_may_be_late), link = stringResource(R.string.open_settings), onLink = { context.openExactAlarmSettings() })
        if (agenda.isEmpty) Empty(Icons.Rounded.CheckCircle, stringResource(R.string.no_reminders_title), stringResource(R.string.no_reminders_text)) { PillButton(stringResource(R.string.add_reminder), { editing = NEW_REMINDER }, icon = Icons.Rounded.Add) }
        for ((title, rows) in listOf(R.string.overdue to agenda.overdue, R.string.today to agenda.today, R.string.later to agenda.later)) {
            if (rows.isEmpty()) continue
            Section(stringResource(title)) {
                rows.forEachIndexed { i, reminder ->
                    if (i > 0) RowDivider()
                    ReminderRow(reminder, clock, late = title == R.string.overdue, underToday = title == R.string.today, onOpen = { editing = reminder.id })
                }
            }
        }
    }
    editing?.let { id -> ReminderSheet(open.orEmpty().firstOrNull { it.id == id }, clock) { editing = null } }
}

private const val NEW_REMINDER = "new"

/** Ticks one off here or in an answer, and offers it back for a moment. */
@Composable
fun rememberTicker(): (DayReminder) -> Unit {
    val graph = LocalGraph.current
    val toast = LocalToast.current
    val resources = androidx.compose.ui.platform.LocalResources.current
    val haptics = androidx.compose.ui.platform.LocalHapticFeedback.current
    return remember(resources, toast) {
        { reminder ->
            haptics.performHapticFeedback(androidx.compose.ui.hapticfeedback.HapticFeedbackType.Confirm)
            graph.scope.launch {
                val ticked = graph.reminders.tick(reminder.id) ?: return@launch
                toast.show(resources.getString(R.string.ticked_off, ticked.title), resources.getString(R.string.undo)) { graph.scope.launch { if (graph.reminders.untick(ticked.id)) toast.show(resources.getString(R.string.undone_tick, ticked.title)) } }
            }
        }
    }
}

@Composable
fun ReminderRow(reminder: DayReminder, clock: Clock, late: Boolean, done: Boolean = false, underToday: Boolean = false, onOpen: (() -> Unit)? = null) {
    val graph = LocalGraph.current
    val tick = rememberTicker()
    var ticked by remember(reminder.id, reminder.due, done) { mutableStateOf(false) }
    // The write is owned by the app. Navigating away during the checkmark must never cancel it.
    val isDone = done || ticked
    // Under a heading that says Today, a second "Today" says nothing.
    val due = if (underToday && !reminder.dueHasTime) reminder.repeat?.let(graph.words::repeat) else graph.words.dueText(reminder, clock)
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        val label = stringResource(if (isDone) R.string.done_named else R.string.tick_off_named, reminder.title)
        IconButton({ if (!isDone) { ticked = true; tick(reminder) } }, Modifier.semantics { contentDescription = label }, enabled = !isDone) { Icon(if (isDone) Icons.Rounded.CheckCircle else Icons.Outlined.Circle, null, Modifier.size(24.dp), if (isDone) Pd.colors.positive else Pd.colors.inkTertiary) }
        Column(Modifier.weight(1f).then(if (onOpen == null) Modifier else Modifier.clickable(role = Role.Button, onClickLabel = stringResource(R.string.edit), onClick = onOpen)).heightIn(min = 52.dp).padding(vertical = Space.xs).padding(end = Space.xs), Arrangement.Center) {
            Text(reminder.title, color = if (isDone) Pd.colors.inkSecondary else Pd.colors.ink, style = Type.rowTitle, textDecoration = if (isDone) TextDecoration.LineThrough else null)
            if (due != null) Text(due, color = if (late && !isDone) Pd.colors.caution else Pd.colors.inkSecondary, style = Type.secondary)
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ReminderSheet(existing: DayReminder?, clock: Clock, onClose: () -> Unit) {
    val graph = LocalGraph.current
    val resources = androidx.compose.ui.platform.LocalResources.current
    val toast = LocalToast.current
    val context = LocalContext.current
    val connect = LocalConnect.current
    var title by rememberSaveable { mutableStateOf(existing?.title.orEmpty()) }
    var day by rememberSaveable { mutableStateOf(existing?.due?.let { clock.date(it).toEpochDay() }) }
    var minute by rememberSaveable { mutableStateOf(existing?.takeIf { it.dueHasTime }?.due?.let { at -> java.time.Instant.ofEpochMilli(at).atZone(clock.zone).toLocalTime().let { it.hour * 60 + it.minute } }) }
    var repeat by rememberSaveable { mutableStateOf(existing?.repeat) }
    var saving by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { if (existing == null) { delay(250); runCatching { focus.requestFocus() } } }

    fun save() {
        val due = day?.let { d -> clock.millis(LocalDate.ofEpochDay(d).atTime(minute?.let { LocalTime.of(it / 60, it % 60) } ?: LocalTime.MIDNIGHT)) }
        if (saving) return
        saving = true
        graph.scope.launch {
            val saved = runCatching {
                if (existing == null) graph.reminders.add(title, due, minute != null, repeat.takeIf { due != null }) != null
                else graph.reminders.change(existing.id, title, due, minute != null, repeat.takeIf { due != null })
            }.getOrDefault(false)
            saving = false
            if (!saved) { failed = true; return@launch }
            onClose()
            if (due != null && !Notifications.areAllowed(context) && "notifications" !in graph.device.asked.value) connect.notifications()
        }
    }

    Sheet(onClose, Space.l) {
        Text(stringResource(if (existing == null) R.string.new_reminder else R.string.edit_reminder), color = Pd.colors.ink, style = Type.headline)
        Field(title, { title = it.take(1000) }, stringResource(R.string.reminder_hint), Modifier.focusRequester(focus))
        Card(padding = Space.xs) {
            DateRow(stringResource(R.string.date), day, stringResource(R.string.no_date), clock) { day = it; if (it == null) { minute = null; repeat = null } }
            if (day != null) {
                RowDivider()
                TimeRow(stringResource(R.string.time), minute, stringResource(R.string.no_time)) { minute = it }
                RowDivider()
                MenuRow(stringResource(R.string.repeat), repeat, listOf(null) + Repeat.entries, { r -> r?.let { graph.words.repeat(it).replaceFirstChar(Char::uppercase) } ?: stringResource(R.string.doesnt_repeat) }) { repeat = it }
            }
        }
        if (failed) Text(stringResource(R.string.reminder_not_saved), color = Pd.colors.danger, style = Type.secondary)
        if (day != null && !Notifications.areAllowed(context)) Text(stringResource(R.string.notifications_primer), color = Pd.colors.inkSecondary, style = Type.footnote)
        PrimaryButton(stringResource(R.string.save), ::save, enabled = title.isNotBlank(), busy = saving)
        if (existing != null) TextLink(stringResource(R.string.delete_reminder), {
            graph.scope.launch { graph.reminders.delete(existing.id)?.let { gone -> toast.show(resources.getString(R.string.deleted_named, gone.title), resources.getString(R.string.undo)) { graph.scope.launch { graph.reminders.restore(gone) } } } }
            onClose()
        }, Modifier.align(Alignment.CenterHorizontally), color = Pd.colors.danger)
    }
}

@Composable
fun Field(value: String, onChange: (String) -> Unit, hint: String, modifier: Modifier = Modifier, lines: Int = 1, keyboard: KeyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences), error: String? = null) = OutlinedTextField(
    value, onChange, modifier.fillMaxWidth(), textStyle = Type.body, label = { Text(hint) }, singleLine = lines == 1, minLines = lines, shape = Corner.icon, keyboardOptions = keyboard, isError = error != null, supportingText = error?.let { { Text(it) } },
    colors = OutlinedTextFieldDefaults.colors(focusedContainerColor = Pd.colors.card, unfocusedContainerColor = Pd.colors.card, errorContainerColor = Pd.colors.card, unfocusedBorderColor = Pd.colors.stroke, focusedBorderColor = Pd.colors.accent),
)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DateRow(title: String, epochDay: Long?, none: String, clock: Clock, clearable: Boolean = true, onPick: (Long?) -> Unit) {
    val graph = LocalGraph.current
    var picking by rememberSaveable { mutableStateOf(false) }
    PickRow(title, epochDay?.let { graph.words.day(LocalDate.ofEpochDay(it), clock.today) } ?: none, epochDay != null && clearable, { picking = true }) { onPick(null) }
    if (!picking) return
    // The picker counts in UTC days, whatever time zone the phone is in.
    val state = rememberDatePickerState(initialSelectedDateMillis = (epochDay ?: clock.today.toEpochDay()) * 86_400_000L)
    DatePickerDialog({ picking = false }, { TextButton({ picking = false; state.selectedDateMillis?.let { onPick(java.time.Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate().toEpochDay()) } }) { Text(stringResource(R.string.ok)) } }, dismissButton = { TextButton({ picking = false }) { Text(stringResource(R.string.cancel)) } }) { DatePicker(state) }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TimeRow(title: String, minuteOfDay: Int?, none: String, clearable: Boolean = true, onPick: (Int?) -> Unit) {
    val graph = LocalGraph.current
    var picking by rememberSaveable { mutableStateOf(false) }
    PickRow(title, minuteOfDay?.let { graph.words.time(LocalTime.of(it / 60, it % 60)) } ?: none, minuteOfDay != null && clearable, { picking = true }) { onPick(null) }
    if (!picking) return
    val state = rememberTimePickerState((minuteOfDay ?: 540) / 60, (minuteOfDay ?: 540) % 60, android.text.format.DateFormat.is24HourFormat(LocalContext.current))
    AlertDialog({ picking = false }, { TextButton({ picking = false; onPick(state.hour * 60 + state.minute) }) { Text(stringResource(R.string.ok)) } }, dismissButton = { TextButton({ picking = false }) { Text(stringResource(R.string.cancel)) } }, text = { Box(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()), Alignment.Center) { TimePicker(state) } })
}

@Composable
private fun PickRow(title: String, value: String, clearable: Boolean, onOpen: () -> Unit, onClear: () -> Unit) = ListRow(title, onClick = onOpen, trailing = {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(value, color = Pd.colors.accent, style = Type.rowTitle)
        if (clearable) IconButton(onClear) { Icon(Icons.Rounded.Close, stringResource(R.string.clear_named, title), Modifier.size(18.dp), Pd.colors.inkSecondary) }
    }
})

@Composable
fun <T> MenuRow(title: String, value: T, options: List<T>, name: @Composable (T) -> String, onPick: (T) -> Unit) {
    var open by remember { mutableStateOf(false) }
    ListRow(title, onClick = { open = true }, trailing = {
        Box {
            Text(name(value), Modifier.padding(end = Space.xs), Pd.colors.accent, style = Type.rowTitle)
            DropdownMenu(open, { open = false }) { options.forEach { option -> DropdownMenuItem({ Text(name(option), style = Type.body) }, { open = false; onPick(option) }, trailingIcon = if (option == value) ({ Icon(androidx.compose.material.icons.Icons.Rounded.CheckCircle, null, Modifier.size(18.dp), Pd.colors.accent) }) else null) } }
        }
    })
}

// Sleep and steps

private data class HealthRead(val isDone: Boolean = false, val card: AnswerCard? = null)

@Composable
private fun health(focus: HealthFocus): HealthRead {
    val graph = LocalGraph.current
    val snapshot by graph.today.snapshot.collectAsStateWithLifecycle()
    return produceState(HealthRead(), snapshot.at) { value = HealthRead(true, if (graph.today.access(Read.Health(focus)).isReadable) graph.today.card(Read.Health(focus)) else null) }.value
}

@Composable
fun SleepPage() = Loaded { clock ->
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val snapshot by graph.today.snapshot.collectAsStateWithLifecycle()
    val read = health(HealthFocus.SLEEP)
    val card = read.card as? AnswerCard.Sleep
    val nights = card?.nights.orEmpty()
    val recorded = nights.mapNotNull { it.value }
    val summary = when { card == null -> null; recorded.isEmpty() -> stringResource(R.string.no_sleep_this_week); recorded.size == nights.size -> stringResource(R.string.sleep_average, graph.words.duration(recorded.average().toInt())); else -> stringResource(R.string.sleep_average_some, graph.words.duration(recorded.average().toInt()), androidx.compose.ui.res.pluralStringResource(R.plurals.nights, recorded.size, graph.words.number(recorded.size))) }
    Page(stringResource(R.string.tile_sleep), nav::back, summary, bottom = { AskDock(Suggestion.SLEPT, stringResource(R.string.ask_anything_else), Entry.Page(Topic.SLEEP)) }) {
        if (!snapshot.health.isReadable) return@Page ConnectCard(Source.HEALTH, snapshot.health, "today")
        if (card == null) { if (read.isDone) PartlyRefused(R.string.sleep_not_allowed); return@Page }
        Card {
            TileGrid(listOf(R.string.usual to card.usual, R.string.last_night to card.lastNight)) { (title, value), modifier -> StatTile(stringResource(title), value?.let(graph.words::duration) ?: "—", modifier, quiet = title == R.string.usual) }
            card.lastNight?.let { Text(graph.words.sleepSentence(it, card.usual), Modifier.padding(top = Space.s), Pd.colors.inkSecondary, style = Type.secondary) }
            WeekBars(nights, nightsEndingOnDay = true)
        }
        if (nights.isNotEmpty()) Section(stringResource(R.string.last_seven_nights)) {
            nights.forEachIndexed { i, night -> if (i > 0) RowDivider(); ValueRow(if (night.day == clock.today.toEpochDay()) stringResource(R.string.last_night) else graph.words.day(LocalDate.ofEpochDay(night.day).minusDays(1), clock.today), night.value?.let(graph.words::duration) ?: "—") }
        }
    }
}

@Composable
fun ActivityPage() = Loaded { clock ->
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val snapshot by graph.today.snapshot.collectAsStateWithLifecycle()
    val read = health(HealthFocus.STEPS)
    val card = read.card as? AnswerCard.Steps
    val verdict = Verdict.of(Tile.ACTIVITY, snapshot, clock)
    val words = graph.words.tile(Tile.ACTIVITY, verdict, clock)
    val byNow = snapshot.usualStepsByNow
    val against = (verdict as? Verdict.Steps)?.against
    val summary = when {
        card == null -> null
        card.today == null -> stringResource(R.string.no_steps_recorded)
        byNow != null && against != null -> stringResource(when (against) { dev.pocketd.app.domain.day.Comparison.ABOVE -> R.string.pace_ahead; dev.pocketd.app.domain.day.Comparison.BELOW -> R.string.pace_behind; else -> R.string.pace_usual })
        card.usual != null -> stringResource(R.string.usual_walk, androidx.compose.ui.res.pluralStringResource(R.plurals.steps, card.usual, graph.words.number(card.usual)))
        else -> stringResource(R.string.usual_later)
    }
    Page(stringResource(R.string.tile_activity), nav::back, summary, bottom = { AskDock(Suggestion.STEPS, stringResource(R.string.ask_anything_else), Entry.Page(Topic.ACTIVITY)) }) {
        if (!snapshot.health.isReadable) return@Page ConnectCard(Source.HEALTH, snapshot.health, "today")
        if (card == null) { if (read.isDone) PartlyRefused(R.string.steps_not_allowed); return@Page }
        Card {
            TileGrid(listOf((if (byNow != null) R.string.usual_by_now else R.string.usual_a_day) to (byNow ?: card.usual), R.string.today to card.today)) { (title, value), modifier -> StatTile(stringResource(title), value?.let(graph.words::number) ?: "—", modifier, stringResource(R.string.steps_unit), quiet = title != R.string.today) }
            if (card.today != null) Text(words.sentence, Modifier.padding(top = Space.s), Pd.colors.inkSecondary, style = Type.secondary)
            WeekBars(card.days)
        }
        if (card.days.isNotEmpty()) Section(stringResource(R.string.last_seven_days)) {
            card.days.forEachIndexed { i, day -> if (i > 0) RowDivider(); ValueRow(graph.words.day(LocalDate.ofEpochDay(day.day), clock.today), day.value?.let(graph.words::number) ?: "—") }
        }
    }
}

/** The exact numbers are in the rows below, including entries where the watch recorded nothing. */
@Composable
private fun WeekBars(days: List<AnswerCard.Day>, nightsEndingOnDay: Boolean = false) {
    val high = days.maxOfOrNull { it.value ?: 0 }?.takeIf { it > 0 } ?: return
    val words = LocalGraph.current.words
    var entered by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { entered = true }
    Row(Modifier.fillMaxWidth().padding(top = Space.l), Arrangement.spacedBy(Space.xs), Alignment.Bottom) {
        for (day in days.asReversed()) {
            val portion by animateFloatAsState(if (entered) (day.value ?: 0) / high.toFloat() else 0f, spring(.78f, 110f), label = "week")
            Column(Modifier.weight(1f), Arrangement.spacedBy(Space.xs), Alignment.CenterHorizontally) {
                Box(Modifier.fillMaxWidth().height(80.dp).clip(Corner.iconSmall).background(Pd.colors.chip), Alignment.BottomCenter) {
                    Box(Modifier.fillMaxWidth().height(80.dp * portion.coerceIn(0f, 1f)).background(if (day === days.first()) Pd.colors.accent else Pd.colors.progress.last().copy(.55f), Corner.iconSmall))
                }
                val date = LocalDate.ofEpochDay(day.day).minusDays(if (nightsEndingOnDay) 1 else 0)
                if (!isLargeText) Text(words.weekday(date.dayOfWeek, java.time.format.TextStyle.NARROW_STANDALONE), color = Pd.colors.inkSecondary, style = Type.label)
            }
        }
    }
}

/** Health is on, and this half of it isn't. */
@Composable
private fun PartlyRefused(text: Int) {
    val context = LocalContext.current
    NoticeCard(Source.HEALTH.icon(), stringResource(text), tint = Pd.colors.caution, link = stringResource(R.string.open_settings), onLink = { context.openHealthSettings() })
}
