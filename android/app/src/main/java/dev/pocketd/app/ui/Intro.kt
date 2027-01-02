package dev.pocketd.app.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CalendarToday
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.PersonOff
import androidx.compose.material.icons.rounded.Psychology
import androidx.compose.material.icons.rounded.Remove
import androidx.compose.material.icons.rounded.SignalCellularAlt
import androidx.compose.material.icons.rounded.WbTwilight
import androidx.compose.material.icons.rounded.WifiOff
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import dev.pocketd.app.R
import dev.pocketd.app.domain.brain.BrainStatus
import dev.pocketd.app.domain.brain.TransferPace
import dev.pocketd.app.domain.pro.ProAccess
import dev.pocketd.app.domain.routine.EVERY_DAY
import dev.pocketd.app.domain.routine.Recurrence
import dev.pocketd.app.domain.routine.RoutineTemplate
import dev.pocketd.app.domain.routine.WORKDAYS
import dev.pocketd.app.domain.track.Event
import dev.pocketd.app.notify.Notifications
import kotlinx.coroutines.launch
import java.time.LocalTime

/** The app's icon, drawn rather than scaled down from a picture. */
@Composable
fun AppMark(size: androidx.compose.ui.unit.Dp) = Box(Modifier.size(size).background(androidx.compose.ui.graphics.Color(0xFF060B14), androidx.compose.foundation.shape.RoundedCornerShape(size * 0.24f)), Alignment.Center) { androidx.compose.foundation.Image(painterResource(R.drawable.ic_mark_colour), null, Modifier.size(size * 0.66f)) }

private enum class Step(val wire: String) { MEET("meet"), BRAIN("brain"), CONNECT("connect"), MORNING("morning_brief"), ALL_SET("all_set") }

/** The first run, and the same five screens again from You. Nothing in it can fail in a way that keeps somebody out. */
@Composable
fun IntroScreen(hasDestination: () -> Boolean) {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val replaying = remember { graph.prefs.introDone.value }
    val pro = LocalPro.current
    val state = rememberSaveableStateHolder()
    val direction = if (LocalLayoutDirection.current == LayoutDirection.Rtl) -1 else 1
    var at by rememberSaveable { mutableIntStateOf(0) }
    val step = Step.entries[at]
    fun next() { at = (at + 1).coerceAtMost(Step.entries.lastIndex) }
    fun finish(via: String) {
        if (!replaying && graph.prefs.introDone.value) return
        if (ProAccess.offerOnOpen(replaying, graph.prefs.introOfferSeen.value, graph.pro.isPro.value, graph.pro.verified.value, graph.pro.busy.value || graph.pro.outcome.value != null, hasDestination())) {
            graph.prefs.introOfferSeen.value = true
            pro.afterSetup()
        }
        if (!replaying) graph.track.record(Event.onboardingCompleted(via))
        graph.prefs.introDone.value = true
        nav.home()
    }
    BackHandler(at > 0) { at-- }
    LaunchedEffect(step) { graph.track.record(Event.onboardingStep(step.wire)) }

    Column(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to Pd.colors.canvasTop, 0.4f to Pd.colors.canvas)).windowInsetsPadding(WindowInsets.safeDrawing), horizontalAlignment = Alignment.CenterHorizontally) {
        Row(Modifier.widthIn(max = PAGE_WIDTH).fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = Space.xs), Arrangement.SpaceBetween, Alignment.CenterVertically) {
            Box(Modifier.size(48.dp)) { if (at > 0) BackButton({ at-- }) }
            val spoken = stringResource(R.string.step_of, at + 1, Step.entries.size)
            Row(Modifier.clearAndSetSemantics { contentDescription = spoken }, Arrangement.spacedBy(6.dp)) {
                Step.entries.indices.forEach { i ->
                    val width by animateDpAsState(if (i == at) 34.dp else 8.dp, spring(.75f, 290f), label = "step")
                    Box(Modifier.height(7.dp).width(width).background(if (i <= at) Pd.colors.accent else Pd.colors.inkTertiary.copy(alpha = 0.4f), Corner.pill))
                }
            }
            Box(Modifier.size(48.dp)) { if (replaying) BackButton(nav::back, close = true) }
        }
        AnimatedContent(step, Modifier.weight(1f), transitionSpec = { (slideInHorizontally(spring(.9f, 440f)) { direction * if (targetState > initialState) it / 5 else -it / 5 } + fadeIn()) togetherWith fadeOut() }, label = "step") { shown ->
            state.SaveableStateProvider(shown.name) {
                val advance = { if (shown == Step.entries[at]) next() }
                when (shown) { Step.MEET -> Meet(advance); Step.BRAIN -> Brain(advance); Step.CONNECT -> Connect(advance); Step.MORNING -> Morning(advance); Step.ALL_SET -> AllSet { finish("finished") } }
            }
        }
    }
}

@Composable
private fun StepPage(ornament: (@Composable () -> Unit)?, title: String, line: String, button: String, onButton: () -> Unit, second: String? = null, onSecond: () -> Unit = {}, note: String? = null, content: @Composable ColumnScope.() -> Unit) = Column(Modifier.widthIn(max = PAGE_WIDTH).fillMaxSize()) {
    Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Space.xl).padding(top = Space.s, bottom = Space.m), Arrangement.spacedBy(Space.l)) {
        ornament?.invoke()
        Column(verticalArrangement = Arrangement.spacedBy(Space.xs)) { Text(title, Modifier.semantics { heading() }, Pd.colors.ink, style = Type.hero); Text(line, color = Pd.colors.inkSecondary, style = Type.body) }
        content()
        if (note != null) Text(note, Modifier.fillMaxWidth(), Pd.colors.inkSecondary, style = Type.footnote)
    }
    Column(Modifier.fillMaxWidth().padding(horizontal = Space.xl).padding(bottom = Space.s), Arrangement.spacedBy(Space.xs), Alignment.CenterHorizontally) {
        PrimaryButton(button, onButton)
        if (second != null) TextLink(second, onSecond, color = Pd.colors.inkSecondary) else Spacer(Modifier.height(Space.xs))
    }
}

@Composable
private fun Meet(onNext: () -> Unit) = StepPage({
    Box(Modifier.fillMaxWidth().background(Night, Corner.card).padding(top = Space.l, bottom = Space.s), Alignment.Center) {
        PocketArc(Modifier.fillMaxWidth().height(196.dp))
        Box(Modifier.padding(top = 46.dp)) { AppMark(80.dp) }
    }
}, stringResource(R.string.meet_title), stringResource(R.string.meet_line), stringResource(R.string.get_started), onNext, note = stringResource(R.string.usage_note)) {
    Column(verticalArrangement = Arrangement.spacedBy(Space.s)) {
        for ((icon, text) in listOf(Icons.Rounded.PersonOff to R.string.promise_account, Icons.Rounded.Lock to R.string.promise_private, Icons.Rounded.WifiOff to R.string.promise_offline)) Row(horizontalArrangement = Arrangement.spacedBy(Space.m), verticalAlignment = Alignment.CenterVertically) {
            IconTile(icon, small = true)
            Text(stringResource(text), color = Pd.colors.ink, style = Type.body)
        }
    }
}

@Composable
private fun Brain(onNext: () -> Unit) {
    val graph = LocalGraph.current
    val installed by graph.store.installed.collectAsStateWithLifecycle()
    val transfers by graph.downloads.transfers.collectAsStateWithLifecycle()
    val pick = remember { graph.brains.recommended() }
    val here = installed.isNotEmpty()
    val coming = pick?.let { transfers[it.id] }
    if (pick == null && !here) return StepPage({ IconTile(Icons.Rounded.Psychology) }, stringResource(R.string.nothing_fits_title), stringResource(R.string.nothing_fits_line), stringResource(R.string.action_continue), onNext) {}
    val metered = remember { graph.app.getSystemService(android.net.ConnectivityManager::class.java).isActiveNetworkMetered }
    val asks = !here && coming?.isActive != true
    StepPage(
        null, stringResource(if (here) R.string.has_brain_title else R.string.get_brain_title), stringResource(if (here) R.string.has_brain_line else R.string.get_brain_line),
        stringResource(if (asks) R.string.download_and_continue else R.string.action_continue), { if (asks) pick?.let { graph.brains.download(it) }; onNext() }, if (asks) stringResource(R.string.not_now) else null, onNext,
    ) {
        val model = if (here) graph.brains.chosen() else pick
        val tall = androidx.compose.ui.platform.LocalWindowInfo.current.containerDpSize.height >= 850.dp
        if (model != null) BrainPanel(model, tall, transfers[model.id], here) {
            if (here || coming == null) Text(if (here) stringResource(R.string.on_phone_nothing_to_download) else stringResource(R.string.size_and_time, graph.words.bytes(model.sizeBytes), TransferPace.expectedMinutes(model.sizeBytes)), color = Pd.colors.ink, style = Type.rowTitle)
        }
        if (!here) Text(stringResource(R.string.keeps_downloading), color = Pd.colors.inkSecondary, style = Type.secondary)
        if (asks && metered && model != null) NoticeCard(Icons.Rounded.SignalCellularAlt, stringResource(R.string.on_mobile_data, graph.words.bytes(model.sizeBytes)), tint = Pd.colors.caution)
    }
}

@Composable
private fun Connect(onNext: () -> Unit) = StepPage({ Emblem(Icons.Rounded.CalendarToday) }, stringResource(R.string.connect_title), stringResource(R.string.connect_line), stringResource(R.string.next), onNext, note = stringResource(R.string.connect_primer)) { Sources("onboarding", stringResource(R.string.reminders_note)) }

@Composable
private fun Morning(onNext: () -> Unit) {
    val graph = LocalGraph.current
    val connect = LocalConnect.current
    val context = LocalContext.current
    val clock = rememberClock()
    val snapshot by graph.today.snapshot.collectAsStateWithLifecycle()
    val all by graph.routines.all.collectAsStateWithLifecycle()
    val existing = all?.firstOrNull { it.template == RoutineTemplate.MORNING_BRIEF }
    var minute by rememberSaveable(existing?.id) { mutableIntStateOf((existing?.time ?: RoutineTemplate.MORNING_BRIEF.time).let { it.hour * 60 + it.minute }) }
    var weekdays by rememberSaveable(existing?.id) { mutableStateOf((existing?.repeats as? Recurrence.Weekly)?.days?.let { it != EVERY_DAY } ?: true) }
    val time = LocalTime.of(minute / 60, minute % 60)
    StepPage({ Emblem(Icons.Rounded.WbTwilight) }, stringResource(R.string.morning_title), stringResource(R.string.morning_line), stringResource(R.string.action_continue), {
        val repeats = Recurrence.Weekly(if (weekdays) WORKDAYS else EVERY_DAY)
        graph.scope.launch { if (existing == null) graph.routines.add(RoutineTemplate.MORNING_BRIEF, time, repeats) else graph.routines.save(existing.copy(time = time, repeats = repeats, enabled = true)) }
        if (!Notifications.areAllowed(context)) connect.notifications()
        onNext()
    }, stringResource(R.string.not_now), onNext, if (Notifications.areAllowed(context)) null else stringResource(R.string.notifications_primer)) {
        Card(padding = Space.xs) {
            TimeRow(stringResource(R.string.time), minute, "", clearable = false) { it?.let { minute = it } }
            RowDivider()
            SwitchRow(stringResource(R.string.weekdays_only), weekdays, { weekdays = it })
        }
        Column(verticalArrangement = Arrangement.spacedBy(Space.xs)) {
            SectionLabel(stringResource(R.string.example_notification))
            Card(padding = Space.m, shape = Corner.callout) {
                Row(horizontalArrangement = Arrangement.spacedBy(Space.s)) {
                    Box(Modifier.size(24.dp).background(Pd.colors.accent, Corner.pill), Alignment.Center) { Icon(painterResource(R.drawable.ic_mark), null, Modifier.size(15.dp), Pd.colors.onAccent) }
                    Column(Modifier.weight(1f)) {
                        Text(stringResource(R.string.dot_pair, stringResource(R.string.app_name), graph.words.time(time)), color = Pd.colors.inkSecondary, style = Type.footnote)
                        Text(stringResource(R.string.morning_brief_ready), color = Pd.colors.ink, style = Type.rowTitle)
                        Text((if (snapshot.hasAnything) graph.words.briefNotification(snapshot, clock) else null) ?: stringResource(R.string.example_fallback), color = Pd.colors.inkSecondary, style = Type.secondary)
                    }
                }
            }
        }
    }
}

@Composable
private fun AllSet(onFinish: () -> Unit) {
    val graph = LocalGraph.current
    val clock = rememberClock()
    val brain by graph.brains.status.collectAsStateWithLifecycle()
    val snapshot by graph.today.snapshot.collectAsStateWithLifecycle()
    val all by graph.routines.all.collectAsStateWithLifecycle()
    val stored by graph.prefs.name.flow.collectAsStateWithLifecycle()
    var name by rememberSaveable { mutableStateOf(stored) }
    val morning = all?.firstOrNull { it.template == RoutineTemplate.MORNING_BRIEF }
    StepPage({ Emblem(Icons.Rounded.CheckCircle) }, stringResource(R.string.all_set_title), stringResource(R.string.all_set_line), stringResource(R.string.open_pocketd), { graph.prefs.name.value = name.trim(); onFinish() }) {
        val status = brain
        Text(when (status) {
            is BrainStatus.Arriving -> status.minutesLeft?.let { stringResource(R.string.pocketd_getting_ready_about, it) } ?: stringResource(R.string.pocketd_getting_ready)
            is BrainStatus.Failed -> graph.words.load(status.reason)
            is BrainStatus.None -> stringResource(if (status.hasDownloaded) R.string.brain_here else R.string.choose_any_time)
            else -> stringResource(R.string.brain_here)
        }, color = Pd.colors.ink, style = Type.body)
        Card(padding = Space.xs) {
            for ((i, row) in listOf(Triple(R.string.calendar, snapshot.calendar.isReadable, null), Triple(R.string.health, snapshot.health.isReadable, null), Triple(R.string.morning_brief, morning?.enabled == true, morning?.let { graph.words.recurrenceAt(it, clock.today) })).withIndex()) {
                val (title, done, detail) = row
                if (i > 0) RowDivider()
                ListRow(stringResource(title), detail ?: stringResource(if (done) R.string.connected else R.string.not_set_up), trailing = { Box(Modifier.size(24.dp).background(if (done) Pd.colors.positiveSoft else Pd.colors.fill, Corner.pill), Alignment.Center) { Icon(if (done) Icons.Rounded.Check else Icons.Rounded.Remove, null, Modifier.size(15.dp), if (done) Pd.colors.positive else Pd.colors.inkSecondary) } })
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(Space.xs)) {
            Text(stringResource(R.string.name_question), color = Pd.colors.ink, style = Type.rowTitle)
            Field(name, { name = it.take(40) }, stringResource(R.string.your_name_optional), keyboard = KeyboardOptions(KeyboardCapitalization.Words))
        }
    }
}
