package dev.pocketd.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.AddCircle
import androidx.compose.material.icons.rounded.Alarm
import androidx.compose.material.icons.rounded.CalendarToday
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.ErrorOutline
import androidx.compose.material.icons.rounded.NightsStay
import androidx.compose.material.icons.rounded.NotificationsOff
import androidx.compose.material.icons.rounded.Schedule
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material.icons.rounded.WbTwilight
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import dev.pocketd.app.R
import dev.pocketd.app.data.RoutineRow
import dev.pocketd.app.domain.chat.Source
import dev.pocketd.app.domain.chat.Entry
import dev.pocketd.app.domain.chat.Suggestion
import dev.pocketd.app.domain.chat.Topic
import dev.pocketd.app.domain.day.CalendarRange
import dev.pocketd.app.domain.day.Clock
import dev.pocketd.app.domain.day.ReminderFilter
import dev.pocketd.app.domain.pro.ProAccess
import dev.pocketd.app.domain.pro.ProFeature
import dev.pocketd.app.domain.routine.Recurrence
import dev.pocketd.app.domain.routine.Routine
import dev.pocketd.app.domain.routine.RoutineRun
import dev.pocketd.app.domain.routine.RoutineTemplate
import dev.pocketd.app.domain.routine.WORKDAYS
import dev.pocketd.app.domain.routine.Work
import dev.pocketd.app.domain.server.WireJson
import dev.pocketd.app.notify.Notifications
import kotlinx.coroutines.launch
import kotlinx.serialization.encodeToString
import java.time.LocalTime
import java.time.format.TextStyle

fun RoutineTemplate.icon(): ImageVector = when (this) { RoutineTemplate.MORNING_BRIEF -> Icons.Rounded.WbTwilight; RoutineTemplate.EVENING_WRAP_UP -> Icons.Rounded.NightsStay; RoutineTemplate.OVERDUE_NUDGE -> Icons.Rounded.ErrorOutline; RoutineTemplate.WEEKLY_REVIEW -> Icons.Rounded.CalendarToday }

@Composable
fun RoutinesPage() {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val context = LocalContext.current
    val connect = LocalConnect.current
    val scope = rememberCoroutineScope()
    val clock = rememberClock()
    val all by graph.routines.all.collectAsStateWithLifecycle()
    val runs by graph.routines.runs.collectAsStateWithLifecycle()
    val writing by graph.routines.writing.collectAsStateWithLifecycle()
    val promoSeen by graph.prefs.routinesPromoSeen.flow.collectAsStateWithLifecycle()
    var adding by rememberSaveable { mutableStateOf(false) }
    var canTell by remember { mutableStateOf(true) }
    LifecycleResumeEffect(Unit) { canTell = Notifications.areAllowed(context); onPauseOrDispose { } }
    DisposableEffect(Unit) { onDispose { graph.routines.markSeen() } }

    Page(stringResource(R.string.routines), nav::back, actions = { IconButton({ adding = true }) { Icon(Icons.Rounded.Add, stringResource(R.string.add_routine), tint = Pd.colors.ink) } }) {
        val routines = all ?: return@Page
        if (!canTell && routines.any { it.enabled }) NoticeCard(Icons.Rounded.NotificationsOff, stringResource(R.string.routines_cannot_tell), tint = Pd.colors.caution, link = stringResource(R.string.action_continue), onLink = { connect.notifications() })
        routines.forEach { routine -> RoutineCard(routine, runs.firstOrNull { it.routineId == routine.id }, routine.id in writing, clock, { nav.go(Route.edit(routine.id)) }, { nav.go(Route.routine(routine.id)) }) { on -> scope.launch { graph.routines.setEnabled(routine, on) } } }
        if (routines.isEmpty()) Empty(Icons.Rounded.Alarm, stringResource(R.string.no_routines), stringResource(R.string.no_routines_text)) { PillButton(stringResource(R.string.add_routine), { adding = true }, icon = Icons.Rounded.Add) }
    }
    if (adding) TemplateSheet { adding = false }
    if (all?.isEmpty() == true && !promoSeen) PromoSheet(
        Icons.Rounded.Alarm, stringResource(R.string.routines_promo_title),
        listOf(Icons.Rounded.WbTwilight to stringResource(R.string.routines_promo_1), Icons.Rounded.ErrorOutline to stringResource(R.string.routines_promo_2), Icons.Rounded.Schedule to stringResource(R.string.routines_promo_3)),
        if (canTell) null else stringResource(R.string.notifications_primer), { graph.prefs.routinesPromoSeen.value = true },
    ) {
        scope.launch {
            graph.routines.add(RoutineTemplate.MORNING_BRIEF)
            graph.routines.add(RoutineTemplate.OVERDUE_NUDGE)
            if (!canTell) connect.notifications()
        }
    }
}

@Composable
private fun RoutineCard(routine: Routine, last: RoutineRun?, isWriting: Boolean, clock: Clock, onEdit: () -> Unit, onResult: () -> Unit, onEnable: (Boolean) -> Unit) {
    val graph = LocalGraph.current
    Card(padding = 0.dp) {
        Row(Modifier.clickable(role = Role.Button, onClickLabel = stringResource(R.string.edit), onClick = onEdit).padding(Space.m), Arrangement.spacedBy(Space.s), Alignment.CenterVertically) {
            if (!isLargeText && androidx.compose.ui.platform.LocalWindowInfo.current.containerDpSize.width >= 380.dp) RoutineDial(routine.time, routine.enabled)
            Column(Modifier.weight(1f), Arrangement.spacedBy(Space.xxs)) {
                Text(graph.words.time(routine.time), color = if (routine.enabled) Pd.colors.ink else Pd.colors.inkTertiary, style = if (isLargeText) Type.headline else Type.clock)
                Text(routine.title, color = Pd.colors.ink, style = Type.rowTitle)
                Text(graph.words.recurrence(routine.repeats, clock.today), color = Pd.colors.inkSecondary, style = Type.secondary)
            }
            Switch(routine.enabled, onEnable, Modifier.semantics { contentDescription = routine.title }, colors = SwitchDefaults.colors(uncheckedTrackColor = Pd.colors.fill, uncheckedBorderColor = Pd.colors.inkTertiary, uncheckedThumbColor = Pd.colors.inkSecondary))
        }
        if (last == null && !isWriting) {
            val next = routine.next(clock.now, clock.zone)
            if (routine.enabled && next != null) {
                RowDivider(Space.m)
                Row(Modifier.fillMaxWidth().clickable(role = Role.Button, onClick = onResult).heightIn(min = 48.dp).padding(horizontal = Space.m, vertical = Space.xs), Arrangement.spacedBy(Space.s), Alignment.CenterVertically) {
                    Text(stringResource(R.string.runs_when, graph.words.moment(next, clock)), Modifier.weight(1f), color = Pd.colors.accent, style = Type.secondary)
                    Icon(routine.template?.icon() ?: Icons.Rounded.Schedule, null, Modifier.size(18.dp), tint = Pd.colors.accent)
                }
            }
            return@Card
        }
        val said = if (isWriting) null else graph.words.run(last!!, routine)
        RowDivider(Space.m)
        Row(Modifier.fillMaxWidth().clickable(role = Role.Button, onClickLabel = stringResource(R.string.open), onClick = onResult).heightIn(min = 56.dp).padding(horizontal = Space.m, vertical = Space.s), Arrangement.spacedBy(Space.xs), Alignment.CenterVertically) {
            Text(said?.let { graph.words.preview(it.text) } ?: stringResource(R.string.writing), Modifier.weight(1f), if (said?.isTrouble == true) Pd.colors.caution else Pd.colors.ink, style = Type.secondary, maxLines = if (isLargeText) 4 else 2, overflow = TextOverflow.Ellipsis)
            if (last != null && !isWriting) Text(if (clock.dayGap(last.ranAt) == 0) graph.words.time(last.ranAt, clock) else graph.words.day(last.ranAt, clock), color = Pd.colors.inkSecondary, style = Type.footnote)
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun TemplateSheet(onClose: () -> Unit) {
    val graph = LocalGraph.current
    val resources = androidx.compose.ui.platform.LocalResources.current
    val nav = LocalNav.current
    val pro = LocalPro.current
    val context = LocalContext.current
    val connect = LocalConnect.current
    val toast = LocalToast.current
    val scope = rememberCoroutineScope()
    val clock = rememberClock()
    val all by graph.routines.all.collectAsStateWithLifecycle()
    val isPro by graph.pro.isPro.collectAsStateWithLifecycle()
    Sheet(onClose) {
        Text(stringResource(R.string.add_routine), Modifier.padding(horizontal = Space.xs), Pd.colors.ink, style = Type.headline)
        Card(padding = Space.xs) {
            RoutineTemplate.entries.forEach { template ->
                val existing = all?.firstOrNull { it.template == template }
                val locked = existing == null && template.needsPro && !isPro
                ListRow(
                    graph.words.templateTitle(template), existing?.let { stringResource(R.string.already_set, graph.words.recurrenceAt(it, clock.today)) } ?: graph.words.templateBlurb(template), template.icon(), badge = if (locked) ({ ProBadge() }) else null,
                    trailing = { if (existing != null) Icon(Icons.Rounded.Check, stringResource(R.string.set_up), tint = Pd.colors.positive) else Icon(Icons.Rounded.AddCircle, stringResource(R.string.add), tint = Pd.colors.ink) },
                    onClick = {
                        onClose()
                        if (existing != null) nav.go(Route.edit(existing.id))
                        else pro.gate(ProFeature.ROUTINES, template.needsPro) {
                            graph.scope.launch { val made = graph.routines.add(template); toast.show(resources.getString(R.string.routine_added, made.title, graph.words.recurrenceAt(made, clock.today))) }
                            if (!Notifications.areAllowed(context)) connect.notifications()
                        }
                    },
                )
                RowDivider()
            }
            ListRow(stringResource(R.string.custom), stringResource(R.string.custom_blurb), Icons.Rounded.Tune, badge = if (!isPro) ({ ProBadge() }) else null, onClick = { onClose(); pro.gate(ProFeature.ROUTINES) { nav.go(Route.edit(Route.NEW)) } })
        }
    }
}

/** What a routine is for, the first time its page is opened. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PromoSheet(icon: ImageVector, title: String, benefits: List<Pair<ImageVector, String>>, primer: String?, onClose: () -> Unit, onContinue: () -> Unit) = Sheet(onClose, Space.xl) {
    Emblem(icon)
    Text(title, color = Pd.colors.ink, style = Type.title)
    benefits.forEach { (icon, text) -> Row(horizontalArrangement = Arrangement.spacedBy(Space.m), verticalAlignment = Alignment.CenterVertically) { Icon(icon, null, Modifier.size(22.dp), Pd.colors.accent); Text(text, color = Pd.colors.ink, style = Type.body) } }
    if (primer != null) Text(primer, color = Pd.colors.inkSecondary, style = Type.footnote)
    PrimaryButton(stringResource(R.string.action_continue), { onClose(); onContinue() }, Modifier.padding(top = Space.xs))
    TextLink(stringResource(R.string.not_now), onClose, Modifier.align(Alignment.CenterHorizontally), color = Pd.colors.inkSecondary)
}

@Composable
fun RoutineResultPage(id: String) {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val clock = rememberClock()
    val all by graph.routines.all.collectAsStateWithLifecycle()
    val everything by graph.routines.runs.collectAsStateWithLifecycle()
    val writing by graph.routines.writing.collectAsStateWithLifecycle()
    LaunchedEffect(everything.size) { graph.routines.markSeen() }
    val routines = all ?: return
    val routine = routines.firstOrNull { it.id == id }
    if (routine == null) { Page(stringResource(R.string.routines), nav::back) { Empty(Icons.Rounded.Alarm, stringResource(R.string.routine_deleted_title), stringResource(R.string.routine_deleted_text)) }; return }
    val runs = everything.filter { it.routineId == id }
    val isWriting = id in writing
    val latest = runs.firstOrNull().takeIf { !isWriting }
    val next = routine.next(clock.now, clock.zone)
    val summary = when {
        isWriting -> stringResource(R.string.writing_now)
        latest != null -> stringResource(if (routine.work == Work.Brief) R.string.ready_when else R.string.ran_when, graph.words.moment(latest.ranAt, clock))
        !routine.enabled -> stringResource(R.string.switched_off)
        next != null -> stringResource(R.string.runs_when, graph.words.moment(next, clock))
        else -> stringResource(R.string.wont_run)
    }
    val followUp = when (routine.template) {
        RoutineTemplate.WEEKLY_REVIEW -> Suggestion.NEXT_WEEK
        RoutineTemplate.OVERDUE_NUDGE -> Suggestion.OVERDUE
        RoutineTemplate.EVENING_WRAP_UP -> Suggestion.TOMORROW
        else -> Suggestion.TODAY
    }
    Page(routine.title, nav::back, summary, actions = { IconButton({ nav.go(Route.edit(id)) }) { Icon(Icons.Rounded.Tune, stringResource(R.string.edit_routine), tint = Pd.colors.ink) } }, bottom = {
        AskDock(followUp, stringResource(R.string.ask_anything_else), Entry.Page(Topic.routine(id)))
    }) {
        when {
            isWriting -> Card { Row(horizontalArrangement = Arrangement.spacedBy(Space.s), verticalAlignment = Alignment.CenterVertically) { CircularProgressIndicator(Modifier.size(20.dp), Pd.colors.accent, 2.dp); Text(stringResource(R.string.writing), color = Pd.colors.inkSecondary, style = Type.lead) } }
            latest != null -> Card { val said = graph.words.run(latest, routine); SelectionContainer { if (said.isTrouble) Text(said.text, color = Pd.colors.caution, style = Type.lead) else MarkdownText(said.text, lead = routine.work is Work.Brief || routine.work is Work.Question) } }
            else -> Card(color = Night) {
                Column(Modifier.fillMaxWidth().padding(vertical = Space.s), Arrangement.spacedBy(Space.s), Alignment.CenterHorizontally) {
                    RoutineDial(routine.time, routine.enabled)
                    Text(graph.words.time(routine.time), color = Cyan, style = Type.clock)
                    val hint = when {
                        !routine.enabled || next == null -> graph.words.recurrence(routine.repeats, clock.today)
                        routine.work == Work.Brief -> stringResource(R.string.brief_will_be_here)
                        else -> stringResource(R.string.finds_will_be_here)
                    }
                    Text(hint, color = androidx.compose.ui.graphics.Color.White, style = Type.body, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
                }
            }
        }
        val earlier = if (isWriting) runs else runs.drop(1)
        if (earlier.isNotEmpty()) Section(stringResource(R.string.before_that), padding = Space.m) {
            earlier.forEachIndexed { i, run ->
                if (i > 0) Box(Modifier.padding(vertical = Space.s)) { RowDivider(0.dp) }
                val said = graph.words.run(run, routine)
                Text(graph.words.moment(run.ranAt, clock).replaceFirstChar { it.titlecase(graph.words.locale) }, color = Pd.colors.inkSecondary, style = Type.footnote)
                Text(said.text, color = if (said.isTrouble) Pd.colors.caution else Pd.colors.ink, style = Type.secondary)
            }
        }
    }
}

private val RoutineSaver = Saver<Routine, String>({ WireJson.encodeToString(listOf(it.id, it.title, WireJson.encodeToString(it.work), WireJson.encodeToString(it.repeats), it.time.toString(), it.enabled.toString(), it.template?.name.orEmpty(), it.createdAt.toString(), it.settledThrough.toString())) }) { saved ->
    val (part) = listOf(WireJson.decodeFromString<List<String>>(saved))
    RoutineRow(part[0], part[1], part[2], part[3], LocalTime.parse(part[4]).let { it.hour * 60 + it.minute }, part[5].toBoolean(), part[6].ifEmpty { null }, part[7].toLong(), part[8].toLong()).routine()
}

@Composable
fun RoutineEditor(id: String) {
    val graph = LocalGraph.current
    val all by graph.routines.all.collectAsStateWithLifecycle()
    val routines = all ?: return
    val original = routines.firstOrNull { it.id == id }
    // Deleted from under the editor, by this very page.
    if (original == null && id != Route.NEW) return
    Editor(original)
}

@Composable
private fun Editor(original: Routine?) {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val pro = LocalPro.current
    val context = LocalContext.current
    val connect = LocalConnect.current
    val clock = rememberClock()
    var draft by rememberSaveable(stateSaver = RoutineSaver) { mutableStateOf(original ?: Routine(title = "", work = Work.Question(""), repeats = Recurrence.Weekly(WORKDAYS), time = LocalTime.of(9, 0), createdAt = clock.now)) }
    var deleting by rememberSaveable { mutableStateOf(false) }
    var more by rememberSaveable { mutableStateOf(original == null) }
    val problem = draft.problem(clock.now, clock.zone)

    fun save() = pro.gate(ProFeature.ROUTINES, ProAccess.routineNeedsPro(draft.work, original?.work)) {
        graph.scope.launch { graph.routines.save(draft.copy(title = draft.title.trim(), enabled = true.takeIf { original == null } ?: draft.enabled)) }
        nav.back()
        if (!Notifications.areAllowed(context)) connect.notifications()
    }

    Page(stringResource(if (original == null) R.string.new_routine else R.string.edit_routine), nav::back, bottom = {
        BottomBar {
            if (problem != null) Text(stringResource(when (problem) { Routine.Problem.NO_NAME -> R.string.give_it_a_name; Routine.Problem.NO_QUESTION -> R.string.type_a_question; Routine.Problem.NO_DAYS -> R.string.pick_a_day; Routine.Problem.PAST -> R.string.pick_a_later_time }), Modifier.align(Alignment.CenterHorizontally), Pd.colors.inkSecondary, style = Type.secondary)
            PrimaryButton(stringResource(R.string.save), { save() }, enabled = problem == null)
        }
    }) {
        Card(padding = Space.s) {
            Row(Modifier.fillMaxWidth().padding(bottom = Space.s), Arrangement.spacedBy(Space.s), Alignment.CenterVertically) {
                if (!isLargeText) RoutineDial(draft.time, draft.enabled)
                Box(Modifier.weight(1f)) { Field(draft.title, { draft = draft.copy(title = it.take(180)) }, stringResource(R.string.name)) }
            }
            TimeRow(stringResource(R.string.time), draft.time.hour * 60 + draft.time.minute, "", clearable = false) { it?.let { m -> draft = draft.copy(time = LocalTime.of(m / 60, m % 60)) } }
            when (val repeats = draft.repeats) {
                is Recurrence.Weekly -> { RowDivider(); DayChips(repeats) { draft = draft.copy(repeats = it) } }
                is Recurrence.Once -> { RowDivider(); DateRow(stringResource(R.string.date), repeats.epochDay, "", clock, clearable = false) { it?.let { day -> draft = draft.copy(repeats = Recurrence.Once(day)) } } }
                is Recurrence.Monthly -> { RowDivider(); MenuRow(stringResource(R.string.day_of_month), repeats.day, (1..31).toList(), { graph.words.ordinal(it) }) { draft = draft.copy(repeats = repeats.copy(day = it)) } }
            }
        }
        Text(graph.words.purpose(draft.work), Modifier.padding(horizontal = Space.xs), Pd.colors.inkSecondary, style = Type.secondary)
        val snapshot by graph.today.snapshot.collectAsStateWithLifecycle()
        if (draft.work is Work.Events && !snapshot.calendar.isReadable) NoticeCard(Source.CALENDAR.icon(), stringResource(R.string.cannot_read_calendar_yet), tint = Pd.colors.caution, link = stringResource(R.string.action_continue), onLink = { connect.source(Source.CALENDAR, "settings") })
        if (!more) TextLink(stringResource(R.string.more_options), { more = true }) else Card(padding = Space.s) { MoreOptions(draft, clock) { draft = it } }
        if (original != null) TextLink(stringResource(R.string.delete_routine), { deleting = true }, Modifier.align(Alignment.CenterHorizontally), color = Pd.colors.danger)
    }
    if (deleting && original != null) Confirm(stringResource(R.string.delete_named_title, original.title), stringResource(R.string.delete_routine_text), stringResource(R.string.delete), { deleting = false }) { nav.back(); graph.scope.launch { graph.routines.delete(original.id) } }
}

@Composable
private fun DayChips(repeats: Recurrence.Weekly, onChange: (Recurrence.Weekly) -> Unit) {
    val graph = LocalGraph.current
    Row(Modifier.fillMaxWidth().padding(vertical = Space.xs), Arrangement.SpaceBetween) {
        graph.words.week().forEach { day ->
            val on = day in repeats.days
            val name = graph.words.weekday(day)
            Box(Modifier.weight(1f).heightIn(min = 48.dp).clip(Corner.pill).toggleable(on, role = Role.Checkbox) { onChange(Recurrence.Weekly(if (on) repeats.days - day else repeats.days + day)) }.semantics { contentDescription = name }, Alignment.Center) {
                Box(Modifier.size(38.dp).background(if (on) Pd.colors.primary else Pd.colors.fill, Corner.pill), Alignment.Center) { Text(graph.words.weekday(day, TextStyle.NARROW_STANDALONE), color = if (on) Pd.colors.onPrimary else Pd.colors.ink, style = Type.rowTitle, maxLines = 1) }
            }
        }
    }
}

@Composable
private fun MoreOptions(draft: Routine, clock: Clock, onChange: (Routine) -> Unit) {
    val graph = LocalGraph.current
    val patterns = listOf<Recurrence>(Recurrence.Weekly(WORKDAYS), Recurrence.Monthly(clock.today.dayOfMonth), Recurrence.Once(clock.today.plusDays(1).toEpochDay()))
    MenuRow(stringResource(R.string.repeat), patterns.first { it::class == draft.repeats::class }, patterns, { stringResource(when (it) { is Recurrence.Weekly -> R.string.weekly; is Recurrence.Monthly -> R.string.monthly; is Recurrence.Once -> R.string.once }) }) { if (it::class != draft.repeats::class) onChange(draft.copy(repeats = it)) }
    (draft.repeats as? Recurrence.Monthly)?.takeIf { it.day > 28 }?.let { monthly ->
        RowDivider()
        MenuRow(stringResource(R.string.in_shorter_months), monthly.skipsShortMonths, listOf(false, true), { stringResource(if (it) R.string.skip_that_month else R.string.use_the_last_day) }) { onChange(draft.copy(repeats = monthly.copy(skipsShortMonths = it))) }
    }
    RowDivider()
    val works = listOf(Work.Brief, Work.Reminders(), Work.Events(), Work.Question(""))
    MenuRow(stringResource(R.string.what_it_does), works.first { it::class == draft.work::class }, works, { stringResource(when (it) { Work.Brief -> R.string.work_brief; is Work.Reminders -> R.string.work_reminders; is Work.Events -> R.string.work_calendar; is Work.Question -> R.string.work_question }) }) { if (it::class != draft.work::class) onChange(draft.copy(work = it)) }
    when (val work = draft.work) {
        Work.Brief -> Unit
        is Work.Events -> {
            RowDivider()
            MenuRow(stringResource(R.string.which), work.range, CalendarRange.entries, { graph.words.range(it) }) { onChange(draft.copy(work = work.copy(range = it))) }
            RowDivider()
            SwitchRow(stringResource(R.string.even_when_empty), work.evenWhenEmpty, { onChange(draft.copy(work = work.copy(evenWhenEmpty = it))) })
        }
        is Work.Reminders -> {
            RowDivider()
            MenuRow(stringResource(R.string.which), work.filter, ReminderFilter.entries, { graph.words.filter(it) }) { onChange(draft.copy(work = work.copy(filter = it))) }
            RowDivider()
            SwitchRow(stringResource(R.string.even_when_empty), work.evenWhenEmpty, { onChange(draft.copy(work = work.copy(evenWhenEmpty = it))) })
        }
        is Work.Question -> {
            RowDivider()
            val weekly = stringResource(R.string.weekly_question)
            val standard = RoutineTemplate.WEEKLY_REVIEW.work
            Field(if (work == standard) weekly else work.prompt, { onChange(draft.copy(work = if (it == weekly) standard else Work.Question(it.take(8000)))) }, stringResource(R.string.question_hint), Modifier.padding(top = Space.s), lines = 4)
        }
    }
}
