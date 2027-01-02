package dev.pocketd.app.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.DirectionsWalk
import androidx.compose.material.icons.automirrored.rounded.VolumeUp
import androidx.compose.material.icons.rounded.Alarm
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Bedtime
import androidx.compose.material.icons.rounded.CalendarToday
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Checklist
import androidx.compose.material.icons.rounded.FavoriteBorder
import androidx.compose.material.icons.rounded.Mic
import androidx.compose.material.icons.rounded.PriorityHigh
import androidx.compose.material.icons.rounded.ArrowUpward
import androidx.compose.material.icons.rounded.Stop
import androidx.compose.material.icons.rounded.WbTwilight
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import dev.pocketd.app.R
import dev.pocketd.app.domain.brain.BrainStatus
import dev.pocketd.app.domain.chat.Entry
import dev.pocketd.app.domain.chat.Source
import dev.pocketd.app.domain.chat.Suggestion
import dev.pocketd.app.domain.day.Access
import dev.pocketd.app.domain.day.Clock
import dev.pocketd.app.domain.day.Tile
import dev.pocketd.app.domain.day.TodayFeed
import dev.pocketd.app.domain.day.Tone
import dev.pocketd.app.domain.day.Verdict
import dev.pocketd.app.domain.routine.RoutineTemplate
import dev.pocketd.app.domain.track.Event
import dev.pocketd.app.notify.Notifications
import dev.pocketd.app.state.Chats
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Now, moving on with each minute, so "In 20m" doesn't sit there for an hour. */
@Composable
fun rememberClock(): Clock {
    val graph = LocalGraph.current
    val clock by produceState(graph.clock()) { while (true) { value = graph.clock(); delay(60_000 - value.now % 60_000 + 50) } }
    return clock
}

fun Tile.icon(): ImageVector = when (this) { Tile.UP_NEXT -> Icons.Rounded.CalendarToday; Tile.DUE -> Icons.Rounded.Checklist; Tile.SLEEP -> Icons.Rounded.Bedtime; Tile.ACTIVITY -> Icons.AutoMirrored.Rounded.DirectionsWalk }
fun Source.icon(): ImageVector = when (this) { Source.CALENDAR -> Icons.Rounded.CalendarToday; Source.REMINDERS -> Icons.Rounded.Checklist; Source.HEALTH -> Icons.Rounded.FavoriteBorder }

@Composable
fun suggestion(s: Suggestion): String = stringResource(when (s) {
    Suggestion.TODAY -> R.string.ask_today; Suggestion.TOMORROW -> R.string.ask_tomorrow; Suggestion.THIS_WEEK -> R.string.ask_this_week; Suggestion.NEXT_WEEK -> R.string.ask_next_week; Suggestion.OVERDUE -> R.string.ask_overdue
    Suggestion.DUE_TODAY -> R.string.ask_due_today; Suggestion.DUE_TOMORROW -> R.string.ask_due_tomorrow; Suggestion.DUE_THIS_WEEK -> R.string.ask_due_this_week; Suggestion.SLEPT -> R.string.ask_slept; Suggestion.STEPS -> R.string.ask_steps; Suggestion.REMIND_ME -> R.string.ask_remind
})

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TodayScreen() {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val clock = rememberClock()
    val snapshot by graph.today.snapshot.collectAsStateWithLifecycle()
    val written by graph.today.written.collectAsStateWithLifecycle()
    val isRead by graph.today.isRead.collectAsStateWithLifecycle()
    val name by graph.prefs.name.flow.collectAsStateWithLifecycle()
    val brain by graph.brains.status.collectAsStateWithLifecycle()
    val offered = Suggestion.forToday(snapshot, clock)
    val scope = rememberCoroutineScope()
    var pulling by remember { mutableStateOf(false) }
    val scroll = rememberScrollState()

    // The brain comes up while somebody reads, so a question a moment later is answered at once.
    LaunchedEffect(clock.today) { graph.today.refresh(); if (graph.brains.chosen() != null) { graph.brains.ready(); graph.today.refresh() } }

    Scaffold(
        containerColor = Pd.colors.canvas, contentWindowInsets = WindowInsets(0), snackbarHost = { SnackbarHost(LocalSnackbar.current) },
        bottomBar = { AskDock(null, stringResource(R.string.ask_anything), Entry.Main) },
    ) { inner ->
        PullToRefreshBox(pulling, { scope.launch { pulling = true; try { graph.today.refresh(manual = true) } finally { pulling = false } } }, Modifier.fillMaxSize().padding(bottom = inner.calculateBottomPadding())) {
            Box(Modifier.fillMaxWidth().heightIn(min = 260.dp).background(Brush.verticalGradient(listOf(Pd.colors.canvasTop, Pd.colors.canvas))))
            Column(Modifier.fillMaxSize().verticalScroll(scroll).windowInsetsPadding(WindowInsets.statusBars.union(WindowInsets.displayCutout)), horizontalAlignment = Alignment.CenterHorizontally) {
                val wide = LocalWindowInfo.current.containerDpSize.width >= 720.dp && !isLargeText
                Column(Modifier.widthIn(max = if (wide) 960.dp else PAGE_WIDTH).fillMaxWidth().padding(horizontal = Space.m).padding(top = Space.xs, bottom = Space.l), verticalArrangement = Arrangement.spacedBy(Space.s)) {
                    Header(name)
                    val day: @Composable () -> Unit = {
                        val feed = feed(clock)
                        BriefLead(clock, graph.today.briefText(snapshot, written, clock), status(brain))
                        feed.filter { it != TodayFeed.Card.MorningBrief && it != TodayFeed.Card.ChooseBrain }.forEach { FeedCard(it) }
                        val waiting = !isRead && !clock.date(snapshot.at).isEqual(clock.today)
                        TileGrid(Tile.entries, 2) { tile, modifier ->
                            val verdict = Verdict.of(tile, snapshot, clock)
                            VerdictTile(tile, verdict, clock, waiting, modifier) { open(tile, graph, nav) }
                        }
                        if (offered != null) QuestionChip(offered, Entry.Main)
                        feed.filter { it == TodayFeed.Card.MorningBrief }.forEach { FeedCard(it) }
                    }
                    if (wide) Row(horizontalArrangement = Arrangement.spacedBy(Space.l)) {
                        ServerLamp(Modifier.weight(1f))
                        Column(Modifier.weight(1.1f), Arrangement.spacedBy(Space.m)) { day() }
                    } else { ServerLamp(); day() }
                }
            }
        }
    }
}

/** What a tile does when it is tapped. One that is off opens the page that turns it on, not a system question out of nowhere. */
private fun open(tile: Tile, graph: dev.pocketd.app.AppGraph, nav: Nav) {
    graph.track.record(Event.tileTapped(tile.wire))
    nav.go(when (tile) { Tile.UP_NEXT -> Route.DAY; Tile.DUE -> Route.REMINDERS; Tile.SLEEP -> Route.SLEEP; Tile.ACTIVITY -> Route.ACTIVITY })
}

@Composable
private fun status(brain: BrainStatus): String? {
    val writing by LocalGraph.current.today.isWriting.collectAsStateWithLifecycle()
    return when {
        writing -> stringResource(R.string.writing)
        brain is BrainStatus.Arriving -> brain.minutesLeft?.let { stringResource(R.string.getting_ready_about, it) } ?: stringResource(R.string.getting_ready)
        brain == BrainStatus.Loading -> stringResource(R.string.getting_ready)
        else -> null
    }
}

@Composable
private fun Header(name: String) {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val unread by graph.routines.unread.collectAsStateWithLifecycle()
    val title: @Composable (Modifier) -> Unit = { modifier ->
        Row(modifier.semantics(mergeDescendants = true) { heading() }, Arrangement.spacedBy(Space.s), Alignment.CenterVertically) {
            AppMark(40.dp)
            Text(stringResource(R.string.app_name), color = Pd.colors.ink, style = Type.title)
        }
    }
    val doors: @Composable () -> Unit = {
        Surface(shape = Corner.pill, color = Pd.colors.float, border = BorderStroke(1.dp, Pd.colors.stroke), shadowElevation = if (Pd.colors.isDark) 0.dp else 2.dp) {
            Row(Modifier.padding(horizontal = 2.dp), verticalAlignment = Alignment.CenterVertically) {
                val news = stringResource(R.string.new_result)
                IconButton({ nav.go(Route.ROUTINES) }, Modifier.semantics { if (unread != null) stateDescription = news }) {
                    Box {
                        Icon(Icons.Rounded.Alarm, stringResource(R.string.routines), tint = Pd.colors.ink)
                        if (unread != null) Box(Modifier.align(Alignment.TopEnd).offset(3.dp, (-2).dp).size(10.dp).background(Pd.colors.float, Corner.pill).padding(1.5.dp).background(Pd.colors.accent, Corner.pill))
                    }
                }
                val you = stringResource(R.string.you)
                Box(Modifier.size(48.dp).clip(Corner.pill).clickable(role = Role.Button) { nav.go(Route.YOU) }.semantics(mergeDescendants = true) { contentDescription = you }, Alignment.Center) { Avatar(name, 34.dp) }
            }
        }
    }
    if (isLargeText) FlowRow(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) { title(Modifier); doors() }
    else Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(Space.s), Alignment.CenterVertically) { title(Modifier.weight(1f)); doors() }
}

@Composable
private fun BriefLead(clock: Clock, text: String, status: String?) {
    val graph = LocalGraph.current
    val reader = rememberReadAloud()
    // The hello is quieter than what follows it. It ends at the first full stop only when it is one.
    val hello = text.takeWhile { it !in ".!。।" }.takeIf { it.length in 1..48 && text.length > it.length }?.let { text.take(it.length + 1) }.orEmpty()
    Column(Modifier.padding(horizontal = Space.xxs)) {
        FlowRow(Modifier.fillMaxWidth(), Arrangement.SpaceBetween, itemVerticalAlignment = Alignment.CenterVertically) {
            Text("${graph.words.weekday(clock.today.dayOfWeek)} · ${graph.words.headerDate(clock.today)}", Modifier.semantics { heading() }, Pd.colors.ink, style = Type.headline)
            if (reader.isReady) IconButton({ if (reader.isSpeaking) reader.stop() else { graph.track.record(Event.briefReadAloud()); reader.speak(text) } }) {
                Icon(if (reader.isSpeaking) Icons.Rounded.Stop else Icons.AutoMirrored.Rounded.VolumeUp, stringResource(if (reader.isSpeaking) R.string.stop else R.string.read_aloud), tint = Pd.colors.accent)
            }
        }
        AnimatedContent(text, transitionSpec = { fadeIn() togetherWith fadeOut() }, label = "brief") { shown ->
            Text(buildAnnotatedString {
                val greeting = if (shown.startsWith(hello)) hello else ""
                withStyle(SpanStyle(Pd.colors.inkSecondary)) { append(greeting) }
                append(shown.removePrefix(greeting))
            }, Modifier.fillMaxWidth(), Pd.colors.ink, style = Type.body)
        }
        if (status != null) Text(status, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, Pd.colors.inkSecondary, style = Type.secondary)
    }
}

@Composable
private fun VerdictTile(tile: Tile, verdict: Verdict, clock: Clock, waiting: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val graph = LocalGraph.current
    val words = graph.words.tile(tile, verdict, clock)
    val label = graph.words.tileLabel(tile)
    val off = verdict is Verdict.Off
    val tone = if (waiting) Tone.NEUTRAL else verdict.tone
    val (tint, soft) = when { off && tone != Tone.WARNING -> Pd.colors.inkSecondary to null; tone == Tone.GOOD -> Pd.colors.positive to Pd.colors.positiveSoft; tone == Tone.WARNING -> Pd.colors.caution to Pd.colors.cautionSoft; else -> Pd.colors.ink to null }
    val spoken = if (waiting) stringResource(R.string.reading_named, label) else "$label. ${words.status}. ${words.sentence}"
    Card(modifier.semantics(mergeDescendants = true) { contentDescription = spoken }, Space.s, Corner.tile, onClick) {
        Row(horizontalArrangement = Arrangement.spacedBy(Space.xs), verticalAlignment = Alignment.CenterVertically) {
            Icon(tile.icon(), null, Modifier.size(18.dp), Pd.colors.accent)
            Text(label.caps(), color = Pd.colors.accent, style = Type.label)
        }
        Spacer(Modifier.size(Space.xs))
        if (waiting) {
            Box(Modifier.fillMaxWidth(0.6f).size(20.dp).background(Pd.colors.fill, Corner.iconSmall)); Spacer(Modifier.size(Space.s)); Box(Modifier.fillMaxWidth(0.9f).size(14.dp).background(Pd.colors.fill, Corner.iconSmall))
            return@Card
        }
        Row(horizontalArrangement = Arrangement.spacedBy(Space.xs)) {
            if (soft != null) Box(Modifier.padding(top = 2.dp).size(21.dp).background(soft, Corner.pill), Alignment.Center) { Icon(if (tone == Tone.GOOD) Icons.Rounded.Check else Icons.Rounded.PriorityHigh, null, Modifier.size(14.dp), tint) }
            Text(words.status, color = tint, style = Type.headline, maxLines = if (isLargeText) 5 else 2, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
        }
        Spacer(Modifier.size(Space.xxs))
        Text(words.sentence, color = Pd.colors.inkSecondary, style = Type.secondary)
    }
}

@Composable
private fun feed(clock: Clock): List<TodayFeed.Card> {
    val graph = LocalGraph.current
    val brain by graph.brains.status.collectAsStateWithLifecycle()
    val snapshot by graph.today.snapshot.collectAsStateWithLifecycle()
    val unread by graph.routines.unread.collectAsStateWithLifecycle()
    val routines by graph.routines.all.collectAsStateWithLifecycle()
    val offerDismissed by graph.prefs.morningOfferDismissed.flow.collectAsStateWithLifecycle()
    val dismissed by graph.prefs.dismissedNotices.flow.collectAsStateWithLifecycle()
    val result = unread?.let { (routine, run) -> graph.words.run(run, routine).let { TodayFeed.Card.RoutineResult(routine.id, routine.title, graph.words.preview(it.text), it.isTrouble) } }
    return TodayFeed.cards(brain, result, snapshot, routines?.any { it.template == RoutineTemplate.MORNING_BRIEF }, offerDismissed, Source.entries.filter { "refused_${it.wire}" in dismissed }.toSet())
}

@Composable
private fun FeedCard(card: TodayFeed.Card) {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val context = LocalContext.current
    when (card) {
        TodayFeed.Card.ChooseBrain -> NoticeCard(Icons.Rounded.AutoAwesome, stringResource(R.string.feed_choose_brain), link = stringResource(R.string.choose), onLink = { nav.go(Route.BRAIN) })
        TodayFeed.Card.BrainFailed -> NoticeCard(Icons.Rounded.AutoAwesome, stringResource(R.string.feed_brain_failed), tint = Pd.colors.caution, link = stringResource(R.string.see_why), onLink = { nav.go(Route.BRAIN) })
        is TodayFeed.Card.RoutineResult -> NoticeCard(Icons.Rounded.Alarm, card.text, title = card.title, tint = if (card.isTrouble) Pd.colors.caution else Pd.colors.ink, link = stringResource(R.string.open), onLink = { nav.go(Route.routine(card.routineId)) }, onDismiss = { graph.routines.markSeen() })
        is TodayFeed.Card.Refused -> NoticeCard(
            card.sources.first().icon(), if (card.sources.size == 1) stringResource(R.string.refused_one, graph.words.source(card.sources[0])) else stringResource(R.string.refused_two, graph.words.source(card.sources[0]), graph.words.source(card.sources[1])),
            tint = Pd.colors.caution, link = stringResource(R.string.open_settings), onLink = { if (card.sources.first() == Source.HEALTH) context.openHealthSettings() else context.openAppSettings() },
            onDismiss = { graph.prefs.dismissedNotices.value += card.sources.map { "refused_${it.wire}" } },
        )
        TodayFeed.Card.MorningBrief -> MorningBriefOffer()
    }
}

@Composable
private fun MorningBriefOffer() {
    val graph = LocalGraph.current
    val connect = LocalConnect.current
    val toast = LocalToast.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val set = stringResource(R.string.morning_brief_set, graph.words.time(RoutineTemplate.MORNING_BRIEF.time))
    NoticeCard(Icons.Rounded.WbTwilight, stringResource(R.string.feed_morning_brief), link = stringResource(R.string.action_continue), onLink = {
        scope.launch {
            graph.routines.add(RoutineTemplate.MORNING_BRIEF)
            toast.show(set)
            if (!Notifications.areAllowed(context)) connect.notifications()
        }
    }, onDismiss = { graph.prefs.morningOfferDismissed.value = true })
}

/** The way into the conversation from any page: one question worth asking, and the box. */
@Composable
fun AskDock(suggestion: Suggestion?, placeholder: String, entry: Entry) {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val context = LocalContext.current
    val canListen = remember { Dictation(context).isAvailable }
    val scope = rememberCoroutineScope()
    fun door(entry: Entry, arrival: Chats.Arrival?) {
        scope.launch {
            if (graph.chats.open(entry, voice = arrival == Chats.Arrival.VOICE)) {
                graph.chats.arrival.value = arrival
                nav.go(Route.ASK)
            }
        }
    }
    val fade = Brush.verticalGradient(0f to Pd.colors.canvas.copy(0f), .29f to Pd.colors.canvas, 1f to Pd.colors.canvas)
    Column(Modifier.fillMaxWidth().background(fade).windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Bottom + WindowInsetsSides.Horizontal)), horizontalAlignment = Alignment.CenterHorizontally) {
        Column(Modifier.widthIn(max = PAGE_WIDTH).fillMaxWidth().padding(horizontal = Space.m, vertical = Space.s), Arrangement.spacedBy(Space.xs)) {
            if (suggestion != null && LocalWindowInfo.current.containerDpSize.height > 540.dp && !isLargeText) QuestionChip(suggestion, entry)
            Surface(shape = Corner.pill, color = Pd.colors.float, border = BorderStroke(1.dp, Pd.colors.accent.copy(.32f)), shadowElevation = if (Pd.colors.isDark) 0.dp else 3.dp) {
                Row(Modifier.fillMaxWidth().clickable(role = Role.Button) { door(entry, Chats.Arrival.KEYBOARD) }.heightIn(min = 54.dp).padding(start = Space.l, end = Space.xxs), verticalAlignment = Alignment.CenterVertically) {
                    Text(placeholder, Modifier.weight(1f).padding(vertical = Space.xs), Pd.colors.inkSecondary, style = Type.body)
                    IconButton({ door(entry, if (canListen) Chats.Arrival.VOICE else Chats.Arrival.KEYBOARD) }) {
                        Box(Modifier.size(40.dp).background(Pd.colors.primary, Corner.pill), Alignment.Center) {
                            Icon(if (canListen) Icons.Rounded.Mic else Icons.Rounded.ArrowUpward, stringResource(if (canListen) R.string.ask_by_voice else R.string.ask), tint = Pd.colors.onPrimary)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun QuestionChip(offer: Suggestion, entry: Entry) {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val scope = rememberCoroutineScope()
    val label = suggestion(offer)
    val question = if (offer.sends) label else stringResource(R.string.remind_stem)
    val destination = if (entry == Entry.Main) Entry.Page(offer.topic) else entry
    Chip(label, offer.source.icon()) {
        scope.launch {
            if (graph.chats.open(destination, question, offer)) {
                graph.chats.arrival.value = if (offer.sends) null else Chats.Arrival.KEYBOARD
                nav.go(Route.ASK)
            }
        }
    }
}

@Composable
fun Chip(text: String, icon: ImageVector? = null, onClick: () -> Unit) = Surface(onClick, shape = Corner.pill, color = Pd.colors.float, border = BorderStroke(1.dp, Pd.colors.stroke), shadowElevation = if (Pd.colors.isDark) 0.dp else 1.dp) {
    Row(Modifier.heightIn(min = 48.dp).padding(horizontal = Space.m, vertical = Space.xs), Arrangement.spacedBy(Space.xs), Alignment.CenterVertically) {
        if (icon != null) Icon(icon, null, Modifier.size(17.dp), Pd.colors.inkSecondary)
        Text(text, color = Pd.colors.ink, style = Type.secondary.copy(fontWeight = androidx.compose.ui.text.font.FontWeight.Medium))
    }
}
