package dev.pocketd.app.ui

import android.content.ClipData
import android.graphics.BitmapFactory
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.interaction.DragInteraction
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.foundation.text.input.InputTransformation
import androidx.compose.foundation.text.input.maxLengthReject
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.runtime.snapshotFlow
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Undo
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.ArrowUpward
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Cancel
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.EditCalendar
import androidx.compose.material.icons.rounded.EditNote
import androidx.compose.material.icons.rounded.ErrorOutline
import androidx.compose.material.icons.rounded.History
import androidx.compose.material.icons.rounded.HourglassEmpty
import androidx.compose.material.icons.rounded.Image
import androidx.compose.material.icons.rounded.Mic
import androidx.compose.material.icons.rounded.NotificationsActive
import androidx.compose.material.icons.rounded.Stop
import androidx.compose.material.icons.rounded.StopCircle
import androidx.compose.material.icons.rounded.ThumbDown
import androidx.compose.material.icons.rounded.ThumbUp
import androidx.compose.material.icons.outlined.ThumbDown
import androidx.compose.material.icons.outlined.ThumbUp
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.toClipEntry
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import dev.pocketd.app.R
import dev.pocketd.app.domain.brain.BrainStatus
import dev.pocketd.app.domain.chat.AskNotice
import dev.pocketd.app.domain.chat.Markdown
import dev.pocketd.app.domain.chat.Source
import dev.pocketd.app.domain.chat.Suggestion
import dev.pocketd.app.domain.chat.Topic
import dev.pocketd.app.domain.chat.Turn
import dev.pocketd.app.domain.chat.VoiceTurn
import dev.pocketd.app.domain.day.AnswerCard
import dev.pocketd.app.domain.day.Clock
import dev.pocketd.app.domain.day.DayEvent
import dev.pocketd.app.domain.track.Event
import dev.pocketd.app.state.Chats
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AskScreen() {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val chat by graph.chats.current.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    val phase by graph.chats.phase.collectAsStateWithLifecycle()
    val brain by graph.brains.status.collectAsStateWithLifecycle()
    val topic = when (chat.topic) { null -> null; Topic.DAY -> R.string.your_day; Topic.REMINDERS -> R.string.reminders; Topic.SLEEP -> R.string.tile_sleep; Topic.ACTIVITY -> R.string.tile_activity; Topic.SHORTCUT -> R.string.shortcut_topic; else -> R.string.routines }
    // Somebody is about to ask something, so the brain comes up now rather than after they press Send.
    LaunchedEffect(Unit) { graph.brains.ready() }

    Scaffold(
        containerColor = Pd.colors.canvas, contentWindowInsets = WindowInsets.systemBars.union(WindowInsets.displayCutout).union(WindowInsets.ime), snackbarHost = { SnackbarHost(LocalSnackbar.current) },
        topBar = {
            TopAppBar(
                { Text(stringResource(topic ?: R.string.ask), color = Pd.colors.ink, style = Type.headline, maxLines = 2, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis) }, navigationIcon = { BackButton(nav::back, close = true) },
                actions = {
                    IconButton({ scope.launch { if (graph.chats.saveEditor()) nav.go(Route.HISTORY) } }) { Icon(Icons.Rounded.History, stringResource(R.string.past_conversations), tint = Pd.colors.ink) }
                    IconButton({ graph.chats.newChat() }, enabled = !chat.isEmpty) { Icon(Icons.Rounded.EditNote, stringResource(R.string.new_conversation), tint = if (chat.isEmpty) Pd.colors.inkTertiary else Pd.colors.ink) }
                },
                colors = TopAppBarDefaults.topAppBarColors(containerColor = Pd.colors.canvas, scrolledContainerColor = Pd.colors.canvas),
            )
        },
        bottomBar = { Composer(chat.draftImages, phase) },
    ) { inner ->
        Box(Modifier.fillMaxSize().padding(inner).consumeWindowInsets(inner), Alignment.TopCenter) {
            if (chat.turns.isEmpty() && phase == Chats.Phase.Idle) EmptyChat(brain != BrainStatus.CannotReadYourDay) else Transcript(chat.turns, phase)
        }
    }
}

// Nothing asked yet

@Composable
private fun EmptyChat(readsDay: Boolean) {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val landscape = androidx.compose.ui.platform.LocalWindowInfo.current.containerDpSize.height < 520.dp
    val connect = LocalConnect.current
    val snapshot by graph.today.snapshot.collectAsStateWithLifecycle()
    val thread by graph.chats.current.collectAsStateWithLifecycle()
    Column(Modifier.widthIn(max = PAGE_WIDTH).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = Space.l, vertical = Space.s), Arrangement.spacedBy(Space.l)) {
        val chosen = graph.brains.chosen()
        Card(color = Night, onClick = { nav.go(Route.BRAIN) }, padding = if (landscape) Space.s else Space.l) {
            Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(Space.s), Alignment.CenterHorizontally) {
                if (!landscape) BrainPortrait(chosen?.id ?: "ask", 86.dp)
                Text(stringResource(if (readsDay) R.string.ask_empty_title else R.string.ask_empty_title_chat), Modifier.semantics { heading() }, androidx.compose.ui.graphics.Color.White, style = if (landscape) Type.headline else Type.title, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(chosen?.displayName ?: stringResource(R.string.choose_how), Modifier.weight(1f, fill = false), color = Cyan, style = Type.secondary, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
                    Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, stringResource(R.string.brain), Modifier.size(18.dp), Cyan)
                }
            }
        }
        if (!snapshot.calendar.isReadable) Card(padding = Space.s) {
            ListRow(stringResource(R.string.calendar), stringResource(R.string.calendar_why), Source.CALENDAR.icon(), trailing = { PillButton(stringResource(R.string.action_continue), { connect.source(Source.CALENDAR, "chat_offer") }) })
        }
        Card(padding = Space.xs) {
            Suggestion.examples.forEachIndexed { i, example ->
                val words = suggestion(example)
                val question = if (example.sends) words else stringResource(R.string.remind_stem)
                if (i > 0) RowDivider()
                Row(Modifier.fillMaxWidth().clip(Corner.icon).clickable { graph.chats.suggest(thread.id, question, example) }.heightIn(min = 56.dp).padding(horizontal = Space.xs), Arrangement.spacedBy(Space.m), Alignment.CenterVertically) {
                    Icon(if (example == Suggestion.REMIND_ME) Icons.Rounded.NotificationsActive else example.source.icon(), null, Modifier.size(22.dp), Pd.colors.inkSecondary)
                    Text(words, Modifier.weight(1f), Pd.colors.ink, style = Type.body)
                    if (example.sends) Icon(Icons.Rounded.ArrowUpward, null, Modifier.size(16.dp), Pd.colors.inkTertiary)
                }
            }
        }
    }
}

// What has been said

@Composable
private fun Transcript(turns: List<Turn>, phase: Chats.Phase) {
    val clock = rememberClock()
    val graph = LocalGraph.current
    val list = rememberLazyListState()
    val waiting = phase !in listOf(Chats.Phase.Idle, Chats.Phase.Writing)
    // The end stays in view while the answer, the keyboard or the box under it grows, until somebody drags the page away.
    // Asking something, or going back down to the end, picks it up again.
    var follows by remember { mutableStateOf(true) }
    LaunchedEffect(turns.count { it.fromUser }) { follows = true }
    LaunchedEffect(list) { list.interactionSource.interactions.collect { if (it is DragInteraction.Start) follows = false } }
    LaunchedEffect(list) { snapshotFlow { list.canScrollForward }.collect { if (!it) follows = true } }
    LaunchedEffect(list) {
        snapshotFlow { val info = list.layoutInfo; listOf(follows, info.totalItemsCount, info.viewportSize.height, info.visibleItemsInfo.lastOrNull()?.let { it.offset + it.size }) }
            .collect { if (follows && list.canScrollForward) list.scrollToItem(maxOf(0, list.layoutInfo.totalItemsCount - 1)) }
    }

    LazyColumn(Modifier.widthIn(max = PAGE_WIDTH).fillMaxSize(), list, PaddingValues(Space.m, Space.xs, Space.m, Space.m), verticalArrangement = Arrangement.spacedBy(Space.m)) {
        itemsIndexed(turns) { i, turn ->
            val before = turns.getOrNull(i - 1)
            val newDay = turn.at > 0 && if (before == null) clock.dayGap(turn.at) != 0 else before.at > 0 && clock.date(before.at) != clock.date(turn.at)
            Column(verticalArrangement = Arrangement.spacedBy(Space.m)) {
                if (newDay) SectionLabel(graph.words.day(turn.at, clock))
                if (turn.fromUser) UserTurn(turn) else Answer(turn, i, clock, isLast = i == turns.lastIndex && phase == Chats.Phase.Idle)
            }
        }
        if (waiting) item("waiting") { Waiting(phase) }
        item("end") { Spacer(Modifier.height(1.dp)) }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun UserTurn(turn: Turn) {
    val copy = rememberCopy()
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(Space.xs), Alignment.End) {
        if (turn.images.isNotEmpty()) Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(Space.xs)) { turn.images.forEach { Photo(it, 104.dp) } }
        if (turn.text.isNotEmpty()) BoxWithConstraints(Modifier.fillMaxWidth(), Alignment.CenterEnd) {
            val copyLabel = stringResource(R.string.copy)
            Surface(Modifier.widthIn(max = maxWidth * 0.82f).semantics {
                customActions = listOf(CustomAccessibilityAction(copyLabel) { copy(turn.text); true })
            }, RoundedCornerShape(22.dp), Pd.colors.accent) {
                SelectionContainer { Text(turn.text, Modifier.padding(horizontal = Space.m, vertical = Space.s), Pd.colors.onAccent, style = Type.body) }
            }
        }
    }
}

@Composable
fun rememberCopy(sensitive: Boolean = false): (String) -> Unit {
    val clipboard = LocalClipboard.current
    val scope = rememberCoroutineScope()
    val toast = LocalToast.current
    val copied = stringResource(R.string.copied)
    val label = stringResource(R.string.app_name)
    return { text ->
        scope.launch {
            val clip = ClipData.newPlainText(label, text)
            if (sensitive) clip.description.extras = android.os.PersistableBundle().apply { putBoolean("android.content.extra.IS_SENSITIVE", true) }
            clipboard.setClipEntry(clip.toClipEntry())
        }
        // Android 13 and later show their own note when something is copied.
        if (android.os.Build.VERSION.SDK_INT < 33) toast.show(copied)
    }
}

@Composable
private fun Photo(name: String, size: androidx.compose.ui.unit.Dp) {
    val graph = LocalGraph.current
    val image by produceState<androidx.compose.ui.graphics.ImageBitmap?>(null, name) { value = withContext(Dispatchers.IO) { BitmapFactory.decodeFile(graph.chats.photo(name).path, BitmapFactory.Options().apply { inSampleSize = 2 })?.asImageBitmap() } }
    Box(Modifier.size(size).clip(Corner.icon).background(Pd.colors.fill)) { image?.let { Image(it, stringResource(R.string.photo), Modifier.fillMaxSize(), contentScale = ContentScale.Crop) } }
}

@Composable
private fun Answer(turn: Turn, at: Int, clock: Clock, isLast: Boolean) {
    val graph = LocalGraph.current
    val copy = rememberCopy()
    Column(verticalArrangement = Arrangement.spacedBy(Space.xxs)) {
        val change = turn.cards.singleOrNull() as? AnswerCard.Change
        if (change != null) ChangeReceipt(change, turn.text, at)
        else if (turn.text.isNotBlank() || turn.cards.isNotEmpty()) Card {
            Column(verticalArrangement = Arrangement.spacedBy(Space.m)) {
                if (turn.text.isNotBlank()) SelectionContainer { MarkdownText(turn.text, lead = turn.cards.isNotEmpty() && '\n' !in turn.text) }
                turn.cards.forEach { CardView(it, at, clock) }
                if (turn.stopped) Stopped()
            }
        } else if (turn.stopped) Stopped()
        if (isLast && !turn.stopped) Row(verticalAlignment = Alignment.CenterVertically) {
            Thumb(true, turn.liked) { graph.chats.rate(at, true) }
            Thumb(false, turn.liked) { graph.chats.rate(at, false) }
            IconButton({ copy(graph.chats.copyText(turn)) }) { Icon(Icons.Rounded.ContentCopy, stringResource(R.string.copy), Modifier.size(19.dp), Pd.colors.inkSecondary) }
        }
    }
}

/** Only the phone's saved change has this seal. An Undo updates the receipt in the original turn. */
@Composable
private fun ChangeReceipt(change: AnswerCard.Change, sentence: String, at: Int) {
    val animate = remember(change.id) { System.currentTimeMillis() - change.madeAt in 0..2_000L }
    val scale = remember(change.id) { androidx.compose.animation.core.Animatable(if (animate) .45f else 1f) }
    val touch = androidx.compose.ui.platform.LocalHapticFeedback.current
    LaunchedEffect(change.id) {
        if (animate) {
            touch.performHapticFeedback(androidx.compose.ui.hapticfeedback.HapticFeedbackType.Confirm)
            scale.animateTo(1f, androidx.compose.animation.core.spring(.54f, 285f))
        }
    }
    val source = if (change.kind == AnswerCard.Kind.EVENT_ADDED) Source.CALENDAR else Source.REMINDERS
    Card(padding = Space.m) {
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(Space.s), Alignment.CenterVertically) {
            val marker = if (change.undone) Icons.AutoMirrored.Rounded.Undo else Icons.Rounded.Check
            Box(Modifier.size(36.dp).scale(scale.value).background(if (change.undone) Pd.colors.fill else Pd.colors.accent, Corner.pill), Alignment.Center) {
                Icon(marker, null, Modifier.size(22.dp), if (change.undone) Pd.colors.inkSecondary else Pd.colors.onAccent)
            }
            SectionLabel(LocalGraph.current.words.source(source), Modifier.weight(1f))
            if (!isLargeText) UndoButton(change, at)
        }
        SelectionContainer { Text(sentence, Modifier.padding(top = Space.xs), if (change.undone) Pd.colors.inkSecondary else Pd.colors.ink, style = Type.lead.copy(fontFeatureSettings = "tnum")) }
        if (isLargeText) UndoButton(change, at)
    }
}

@Composable
private fun Thumb(up: Boolean, given: Boolean?, onRate: () -> Unit) {
    val chosen = given == up
    IconButton(onRate, enabled = given == null) {
        Icon(if (up) (if (chosen) Icons.Rounded.ThumbUp else Icons.Outlined.ThumbUp) else if (chosen) Icons.Rounded.ThumbDown else Icons.Outlined.ThumbDown, stringResource(if (up) R.string.good_answer else R.string.poor_answer), Modifier.size(19.dp), if (chosen) Pd.colors.accent else if (given == null) Pd.colors.inkSecondary else Pd.colors.inkTertiary)
    }
}

@Composable
private fun Stopped() = Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
    Icon(Icons.Rounded.StopCircle, null, Modifier.size(18.dp), Pd.colors.inkSecondary)
    Text(stringResource(R.string.stopped), color = Pd.colors.inkSecondary, style = Type.secondary)
}

@Composable
private fun Waiting(phase: Chats.Phase) {
    val text = when (phase) {
        Chats.Phase.Preparing -> stringResource(R.string.getting_ready)
        is Chats.Phase.Checking -> stringResource(when (phase.source) { Source.CALENDAR -> R.string.checking_calendar; Source.REMINDERS -> R.string.checking_reminders; Source.HEALTH -> R.string.reading_health })
        else -> stringResource(R.string.thinking)
    }
    Row(Modifier.padding(horizontal = Space.xs).semantics { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(Space.s), Alignment.CenterVertically) {
        val pulse = rememberInfiniteTransition(label = "waiting")
        Row(Modifier.width(30.dp), Arrangement.spacedBy(4.dp)) {
            repeat(3) { i ->
                val light by pulse.animateFloat(0.25f, 1f, infiniteRepeatable(tween(520, i * 160, LinearEasing), RepeatMode.Reverse), label = "dot")
                Box(Modifier.size(7.dp).alpha(light).background(Pd.colors.accent, Corner.pill))
            }
        }
        Text(text, color = Pd.colors.inkSecondary, style = Type.secondary)
    }
}

// Cards drawn from what the phone found

@Composable
fun CardView(card: AnswerCard, turnAt: Int, clock: Clock) {
    val graph = LocalGraph.current
    when (card) {
        is AnswerCard.Events -> if (card.events.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(Space.s)) {
            CardLabel(Source.CALENDAR, graph.words.range(card.range), graph.words.events(card.total))
            // The day is worth saying only when the list covers more than one of them.
            Timeline(card.events, clock, showDay = card.range == dev.pocketd.app.domain.day.CalendarRange.THIS_WEEK || card.range == dev.pocketd.app.domain.day.CalendarRange.NEXT_WEEK || card.events.map { clock.date(it.start) }.distinct().size > 1)
            More(card.total - card.events.size)
        }
        is AnswerCard.Reminders -> if (card.reminders.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(Space.xxs)) {
            CardLabel(Source.REMINDERS, graph.words.filter(card.filter), graph.words.reminders(card.total))
            val open by graph.reminders.open.collectAsStateWithLifecycle()
            card.reminders.forEachIndexed { i, reminder ->
                if (i > 0) RowDivider()
                val now = open?.firstOrNull { it.id == reminder.id }
                ReminderRow(reminder, clock, late = reminder.isOverdue(clock), done = open != null && (now == null || reminder.repeat != null && (now.due ?: 0) > (reminder.due ?: 0)))
            }
            More(card.total - card.reminders.size)
        }
        is AnswerCard.Sleep -> if (card.reportsSomething) TileGrid(listOf(R.string.usual to card.usual, R.string.last_night to card.lastNight)) { (label, value), modifier -> StatTile(stringResource(label), value?.let(graph.words::duration) ?: "—", modifier, quiet = label == R.string.usual) }
        is AnswerCard.Steps -> if (card.reportsSomething) TileGrid(listOf(R.string.usual_a_day to card.usual, R.string.today to card.today)) { (label, value), modifier -> StatTile(stringResource(label), value?.let(graph.words::number) ?: "—", modifier, stringResource(R.string.steps_unit), quiet = label == R.string.usual_a_day) }
        is AnswerCard.Change -> UndoButton(card, turnAt)
        is AnswerCard.Measurement -> if (card.reportsSomething) Column {
            for (sample in card.samples) {
                val caption = listOfNotNull(sample.title, graph.words.moment(sample.at, clock)).joinToString(" · ")
                ValueRow(caption, graph.words.measurement(card.focus, sample.value))
            }
        }
    }
}

@Composable
private fun CardLabel(source: Source, title: String, count: String) = Row(horizontalArrangement = Arrangement.spacedBy(Space.s), verticalAlignment = Alignment.CenterVertically) {
    IconTile(source.icon(), small = true)
    SectionLabel("$title · $count")
}

@Composable
private fun More(hidden: Int) { if (hidden > 0) Text(stringResource(R.string.and_more, LocalGraph.current.words.number(hidden)), Modifier.padding(horizontal = Space.xs), Pd.colors.inkSecondary, style = Type.secondary) }

@Composable
private fun Timeline(events: List<DayEvent>, clock: Clock, showDay: Boolean) {
    val graph = LocalGraph.current
    Column {
        events.forEachIndexed { i, event ->
            val day = if (showDay && (i == 0 || clock.date(events[i - 1].start) != clock.date(event.start))) graph.words.day(event.start, clock) else null
            if (day != null) Text(day, Modifier.padding(top = if (i == 0) 0.dp else Space.xs, bottom = Space.xs), Pd.colors.inkSecondary, style = Type.footnote.copy(fontWeight = FontWeight.SemiBold))
            val time = graph.words.eventTime(event, clock)
            Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min).semantics(mergeDescendants = true) { }, Arrangement.spacedBy(Space.s)) {
                if (!isLargeText) Text(time, Modifier.widthIn(min = 68.dp), Pd.colors.inkSecondary, style = Type.secondary.copy(fontWeight = FontWeight.Medium, fontFeatureSettings = "tnum"))
                Column(Modifier.width(8.dp).fillMaxHeight(), horizontalAlignment = Alignment.CenterHorizontally) {
                    Box(Modifier.padding(top = 6.dp).size(8.dp).background(Pd.colors.accent, Corner.pill))
                    if (i < events.lastIndex) Box(Modifier.width(1.dp).weight(1f).background(Pd.colors.stroke))
                }
                Column(Modifier.weight(1f).padding(bottom = if (i == events.lastIndex) 0.dp else Space.m)) {
                    if (isLargeText) Text(time, color = Pd.colors.inkSecondary, style = Type.secondary)
                    Text(event.title, color = Pd.colors.ink, style = Type.rowTitle)
                    val detail = listOfNotNull(event.location, if (event.allDay) null else stringResource(R.string.until, graph.words.eventEnd(event, clock))).joinToString(" · ")
                    if (detail.isNotEmpty()) Text(detail, color = Pd.colors.inkSecondary, style = Type.secondary)
                }
            }
        }
    }
}

@Composable
private fun UndoButton(card: AnswerCard.Change, turnAt: Int) {
    val graph = LocalGraph.current
    val toast = LocalToast.current
    val gone = stringResource(R.string.already_gone)
    var live by remember(card) { mutableStateOf(card.canUndo(System.currentTimeMillis())) }
    var undoing by remember(card) { mutableStateOf(false) }
    LaunchedEffect(card) { if (live) { delay(maxOf(0, card.madeAt + AnswerCard.UNDO_MILLIS - System.currentTimeMillis())); live = false } }
    if (live) PillButton(stringResource(R.string.undo), {
        undoing = true
        graph.scope.launch {
            try { if (!graph.chats.undo(turnAt, card)) toast.show(gone) }
            finally { undoing = false }
        }
    }, icon = Icons.AutoMirrored.Rounded.Undo, enabled = !undoing)
}

@Composable
fun MarkdownText(text: String, lead: Boolean = false) {
    val blocks = remember(text) { Markdown.blocks(text) }
    val body = if (lead) Type.lead else Type.body
    Column(verticalArrangement = Arrangement.spacedBy(Space.xs)) {
        blocks.forEach { block ->
            when (block) {
                is Markdown.Block.Paragraph -> Text(styled(block.text), color = Pd.colors.ink, style = body)
                is Markdown.Block.Heading -> Text(styled(block.text), Modifier.padding(top = Space.xxs), Pd.colors.ink, style = Type.headline)
                is Markdown.Block.Quote -> Text(styled(block.text), Modifier.padding(start = Space.m), Pd.colors.inkSecondary, style = Type.body)
                is Markdown.Block.Item -> Row(Modifier.padding(start = (block.depth.coerceAtMost(3) * 16).dp), Arrangement.spacedBy(Space.xs)) { Text(block.marker, Modifier.widthIn(min = 14.dp), Pd.colors.inkSecondary, style = Type.body); Text(styled(block.text), color = Pd.colors.ink, style = Type.body) }
                is Markdown.Block.Code -> Text(block.text, Modifier.fillMaxWidth().background(Pd.colors.chip, Corner.icon).horizontalScroll(rememberScrollState()).padding(Space.s), Pd.colors.ink, style = Type.mono, softWrap = false)
            }
        }
    }
}

private fun styled(spans: List<Markdown.Span>) = buildAnnotatedString {
    spans.forEach { span -> withStyle(SpanStyle(fontWeight = if (span.bold) FontWeight.SemiBold else null, fontStyle = if (span.italic) FontStyle.Italic else null, fontFamily = if (span.code) FontFamily.Monospace else null, fontSize = if (span.code) 14.sp else androidx.compose.ui.unit.TextUnit.Unspecified)) { append(span.text) } }
}

// The box

@Composable
private fun Composer(photos: List<String>, phase: Chats.Phase) {
    val graph = LocalGraph.current
    val toast = LocalToast.current
    val connect = LocalConnect.current
    val context = LocalContext.current
    val focus = remember { FocusRequester() }
    val keyboard = LocalFocusManager.current
    val scope = rememberCoroutineScope()
    val chat by graph.chats.current.collectAsStateWithLifecycle()
    val notice by graph.chats.notice.collectAsStateWithLifecycle()
    val brain by graph.brains.loaded.collectAsStateWithLifecycle()
    val installed by graph.store.installed.collectAsStateWithLifecycle()
    val owner = LocalLifecycleOwner.current
    val busy = phase != Chats.Phase.Idle
    val sees = (brain ?: remember(installed) { graph.brains.chosen() })?.vision == true
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(Chats.MAX_PHOTOS)) { picked -> scope.launch { picked.forEach { graph.chats.attach(it) } } }

    val box = remember { TextFieldState(graph.chats.current.value.draft) }
    val draftSet by graph.chats.draftSet.collectAsStateWithLifecycle()
    LaunchedEffect(chat.id, draftSet) {
        val revision = draftSet
        val id = chat.id
        graph.chats.current.value.draft.let { if (it != box.text.toString()) box.setTextAndPlaceCursorAtEnd(it) }
        snapshotFlow { box.text.toString() }.collect { graph.chats.typed(it, id, revision) }
    }

    val dictation = rememberDictation()
    var interrupted by remember(chat.id) { mutableStateOf(false) }
    LaunchedEffect(chat.id) { dictation.close() }
    val nothingHeard = stringResource(R.string.nothing_heard); val noLanguage = stringResource(R.string.dictation_language); val micTrouble = stringResource(R.string.dictation_failed); val review = stringResource(R.string.dictation_review); val micOff = stringResource(R.string.microphone_off)
    fun listen() {
        val original = graph.chats.current.value.copy(draft = box.text.toString())
        val turn = VoiceTurn(original, graph.brains.destination())
        interrupted = false
        dictation.start(onWords = { said, isFinal ->
            val edit = turn.hear(said, isFinal, graph.chats.current.value, graph.brains.destination(), graph.chats.isWriting) ?: return@start
            box.setTextAndPlaceCursorAtEnd(edit.text)
            graph.chats.typed(edit.text, original.id)
            if (edit.send) { graph.track.record(Event.voiceAskUsed()); graph.chats.send(edit.text) }
            else if (isFinal) toast.show(review)
        }, onProblem = { problem -> interrupted = true; toast.show(when (problem) { Dictation.Problem.NOTHING_HEARD -> nothingHeard; Dictation.Problem.LANGUAGE -> noLanguage; Dictation.Problem.OTHER -> micTrouble }) })
    }
    fun mic() = when {
        dictation.phase != Dictation.Phase.IDLE -> dictation.finish()
        context.checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) == android.content.pm.PackageManager.PERMISSION_GRANTED -> { keyboard.clearFocus(); listen() }
        else -> {
            val id = chat.id
            connect.microphone { granted ->
                if (granted && owner.lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED) && graph.chats.current.value.id == id && !graph.chats.isWriting) listen()
                else if (!granted) toast.show(micOff)
            }
        }
    }
    val startMic by rememberUpdatedState(::mic)
    // Only the resumed destination handles the tap. Acknowledging it must not cancel our own focus request.
    LaunchedEffect(owner, chat.id) {
        val id = chat.id
        owner.lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            graph.chats.arrival.collect { wanted ->
                if (wanted == null || graph.chats.current.value.id != id || !graph.chats.arrival.compareAndSet(wanted, null)) return@collect
                if (wanted == Chats.Arrival.VOICE && dictation.isAvailable) startMic() else focus.requestFocus()
            }
        }
    }

    fun send() {
        if (dictation.phase != Dictation.Phase.IDLE || graph.chats.isWriting) return
        keyboard.clearFocus()
        graph.chats.typed(box.text.toString())
        graph.chats.send(box.text.toString(), photos)
    }

    Box(Modifier.fillMaxWidth().background(Pd.colors.canvas).windowInsetsPadding(WindowInsets.navigationBars.union(WindowInsets.ime).union(WindowInsets.displayCutout).only(WindowInsetsSides.Bottom + WindowInsetsSides.Horizontal)), Alignment.TopCenter) {
        Column(Modifier.widthIn(max = PAGE_WIDTH).fillMaxWidth().padding(horizontal = Space.m).padding(top = Space.xs, bottom = Space.s), Arrangement.spacedBy(Space.xs)) {
            when {
                dictation.phase == Dictation.Phase.LISTENING -> Listening(dictation.level)
                dictation.phase == Dictation.Phase.FINISHING -> Text(stringResource(R.string.finishing_dictation), Modifier.padding(horizontal = Space.xs), Pd.colors.inkSecondary, style = Type.secondary)
                busy -> PillButton(stringResource(R.string.stop), { graph.chats.stop() }, icon = Icons.Rounded.Stop, description = stringResource(R.string.stop_answer))
                interrupted && dictation.isAvailable -> PillButton(stringResource(R.string.continue_dictating), ::mic, icon = Icons.Rounded.Mic)
                notice != null && notice != AskNotice.ChooseBrain(false) && !(notice == AskNotice.ChatOnly && chat.turns.lastOrNull()?.cards?.isNotEmpty() == true) -> NoticeView(notice!!)
                !chat.hasDraft -> FollowUp(chat.turns, chat.id)
            }
            if (photos.isNotEmpty()) Row(Modifier.horizontalScroll(rememberScrollState()), Arrangement.spacedBy(Space.xs)) {
                photos.forEachIndexed { i, name -> Box { Photo(name, 64.dp); IconButton({ graph.chats.detach(name) }, Modifier.align(Alignment.TopEnd).size(48.dp)) { Icon(Icons.Rounded.Cancel, stringResource(R.string.remove_photo, i + 1), Modifier.size(22.dp).background(Pd.colors.card, Corner.pill), Pd.colors.ink) } } }
            }
            Surface(shape = RoundedCornerShape(27.dp), color = Pd.colors.float, border = BorderStroke(1.dp, Pd.colors.stroke), shadowElevation = if (Pd.colors.isDark) 0.dp else 3.dp) {
                Row(Modifier.fillMaxWidth().heightIn(min = 54.dp).padding(horizontal = Space.xxs), verticalAlignment = Alignment.Bottom) {
                    if (sees) IconButton({ picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }, Modifier.padding(vertical = 3.dp), enabled = photos.size < Chats.MAX_PHOTOS) { Icon(Icons.Rounded.Image, stringResource(R.string.add_photo), tint = Pd.colors.ink) }
                    val hint = stringResource(R.string.ask_anything)
                    BasicTextField(
                        box, Modifier.weight(1f).align(Alignment.CenterVertically).focusRequester(focus).padding(start = if (sees) Space.xxs else Space.m, end = Space.xs, top = Space.s, bottom = Space.s).semantics { contentDescription = hint },
                        inputTransformation = InputTransformation.maxLengthReject(Chats.MAX_QUESTION),
                        enabled = dictation.phase == Dictation.Phase.IDLE, textStyle = Type.body.copy(color = Pd.colors.ink), cursorBrush = SolidColor(Pd.colors.accent), lineLimits = TextFieldLineLimits.MultiLine(maxHeightInLines = 6),
                        keyboardOptions = KeyboardOptions(KeyboardCapitalization.Sentences, imeAction = ImeAction.Send), onKeyboardAction = { send() },
                        decorator = { inner -> Box { if (box.text.isEmpty()) Text(hint, color = Pd.colors.inkSecondary, style = Type.body); inner() } },
                    )
                    val canSend = !busy && (box.text.isNotBlank() || photos.isNotEmpty()) && dictation.phase == Dictation.Phase.IDLE
                    if (dictation.isAvailable && !busy) MicButton(dictation, ::mic)
                    if (!dictation.isAvailable || busy || canSend) IconButton(::send, Modifier.padding(vertical = 3.dp), enabled = canSend) {
                        Box(Modifier.size(36.dp).background(if (canSend) Pd.colors.primary else Pd.colors.fill, Corner.pill), Alignment.Center) { Icon(Icons.Rounded.ArrowUpward, stringResource(R.string.send), Modifier.size(20.dp), if (canSend) Pd.colors.onPrimary else Pd.colors.inkTertiary) }
                    }
                }
            }
        }
    }
}

@Composable
private fun MicButton(dictation: Dictation, toggle: () -> Unit) {
    val latest by rememberUpdatedState(toggle)
    val idle = dictation.phase == Dictation.Phase.IDLE
    val label = stringResource(if (idle) R.string.ask_by_voice else R.string.finish_dictation)
    val touch = androidx.compose.ui.platform.LocalHapticFeedback.current
    Box(Modifier.padding(vertical = 3.dp).size(48.dp).clip(Corner.pill)
        .semantics { role = Role.Button; contentDescription = label; onClick { latest(); true } }
        .pointerInput(dictation) {
            detectTapGestures(onPress = {
                val began = android.os.SystemClock.uptimeMillis()
                val wasIdle = dictation.phase == Dictation.Phase.IDLE
                touch.performHapticFeedback(androidx.compose.ui.hapticfeedback.HapticFeedbackType.SegmentTick)
                latest()
                val released = tryAwaitRelease()
                if (wasIdle && !released) dictation.close()
                else if (wasIdle && android.os.SystemClock.uptimeMillis() - began >= 350L) dictation.finish()
            })
        }, Alignment.Center) {
        Icon(if (idle) Icons.Rounded.Mic else Icons.Rounded.StopCircle, null, tint = if (idle) Pd.colors.ink else Pd.colors.danger)
    }
}

@Composable
private fun Listening(level: Float) = Row(Modifier.fillMaxWidth().padding(horizontal = Space.xs).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(Space.s), Alignment.CenterVertically) {
    var heard by remember { mutableStateOf(List(18) { 0f }) }
    LaunchedEffect(level) { heard = (heard + level).takeLast(18) }
    Row(Modifier.height(24.dp), Arrangement.spacedBy(3.dp), Alignment.CenterVertically) { heard.forEach { Box(Modifier.width(3.dp).height((3 + it * 21).dp).background(Pd.colors.accent, Corner.pill)) } }
    Text(stringResource(R.string.listening), color = Pd.colors.inkSecondary, style = Type.secondary)
}

@Composable
private fun FollowUp(turns: List<Turn>, id: String) {
    val graph = LocalGraph.current
    val clock = rememberClock()
    val last = turns.lastOrNull()?.takeIf { !it.fromUser && it.cards.isNotEmpty() && !it.stopped } ?: return
    val asked = turns.dropLast(1).lastOrNull { it.fromUser }
    val justAsked = Suggestion.entries.firstOrNull { it.name == asked?.suggestion }
    val next = Suggestion.after(last.cards, justAsked, clock) ?: return
    val words = suggestion(next)
    Chip(words, next.source.icon()) { graph.chats.suggest(id, words, next) }
}

@Composable
private fun NoticeView(notice: AskNotice) {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val connect = LocalConnect.current
    data class Shown(val icon: ImageVector, val text: String, val link: String?, val caution: Boolean, val act: () -> Unit, val canDismiss: Boolean = true)
    val shown = when (notice) {
        is AskNotice.Failed -> Shown(Icons.Rounded.ErrorOutline, graph.words.reply(notice.failure), stringResource(if (notice.failure.needsNewChat) R.string.start_new_chat else R.string.try_again), true, { if (notice.failure.needsNewChat) graph.chats.newChat() else graph.chats.retry() })
        is AskNotice.Offer -> {
            val label = graph.chats.requestedHealth?.takeIf { notice.source == Source.HEALTH }?.let { "Health Connect · ${graph.words.metric(it)}" } ?: graph.words.yourSource(notice.source)
            Shown(notice.source.icon(), stringResource(R.string.needs_source, label), stringResource(R.string.action_continue), false, { connect.source(notice.source, "chat_offer") })
        }
        is AskNotice.CannotRead -> Shown(Icons.Rounded.EditCalendar, stringResource(R.string.brain_cannot_read, graph.words.yourSource(notice.source)), stringResource(R.string.switch_brain), true, { nav.go(Route.BRAIN) })
        is AskNotice.GettingReady -> Shown(Icons.Rounded.HourglassEmpty, (notice.minutesLeft?.let { stringResource(R.string.pocketd_getting_ready_about, it) } ?: stringResource(R.string.pocketd_getting_ready)) + if (notice.questionWaiting) " " + stringResource(R.string.answers_then) else "", null, false, {}, false)
        is AskNotice.ChooseBrain -> Shown(Icons.Rounded.AutoAwesome, stringResource(if (notice.questionWaiting) R.string.choose_brain_waiting else R.string.choose_brain), stringResource(R.string.choose), false, { nav.go(Route.BRAIN) }, false)
        is AskNotice.BrainFailed -> Shown(Icons.Rounded.ErrorOutline, stringResource(R.string.feed_brain_failed), stringResource(R.string.see_why), true, { nav.go(Route.BRAIN) }, false)
        AskNotice.Notifications -> Shown(Icons.Rounded.NotificationsActive, stringResource(R.string.ring_offer), stringResource(R.string.action_continue), false, { connect.notifications() })
        AskNotice.ChatOnly -> Shown(Icons.Rounded.EditCalendar, stringResource(R.string.chat_only_notice), stringResource(R.string.switch_brain), false, { nav.go(Route.BRAIN) })
    }
    NoticeCard(shown.icon, shown.text, tint = if (shown.caution) Pd.colors.caution else Pd.colors.ink, link = shown.link, onLink = shown.act, onDismiss = if (shown.canDismiss) ({ graph.chats.dismiss(notice) }) else null)
}
