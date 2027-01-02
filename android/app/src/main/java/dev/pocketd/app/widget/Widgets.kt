package dev.pocketd.app.widget

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalSize
import androidx.glance.action.Action
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.appWidgetBackground
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.appwidget.updateAll
import androidx.glance.background
import androidx.glance.color.ColorProvider
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import dev.pocketd.app.MainActivity
import dev.pocketd.app.R
import dev.pocketd.app.domain.day.Tile
import dev.pocketd.app.domain.day.Tone
import dev.pocketd.app.domain.day.Verdict
import dev.pocketd.app.domain.routine.Routine
import dev.pocketd.app.domain.routine.RoutineRun
import dev.pocketd.app.graph
import dev.pocketd.app.notify.AlarmReceiver
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.filterNotNull

/** Drawn from the same day and the same sentences as Today, and redrawn whenever either changes. */
object Widgets {
    suspend fun update(context: Context) {
        val manager = GlanceAppWidgetManager(context)
        val placed = runCatching { manager.getGlanceIds(TodayWidget::class.java).size + manager.getGlanceIds(RoutinesWidget::class.java).size }.getOrDefault(0)
        if (placed == 0) return
        TodayWidget().updateAll(context)
        RoutinesWidget().updateAll(context)
        wakeForNextTurn(context)
    }

    /** "Lunch is next" stops being true at one o'clock. The phone isn't woken for it: a widget nobody can see can wait. */
    fun wakeForNextTurn(context: Context) {
        val clock = context.graph.clock()
        val midnight = clock.startOf(clock.today.plusDays(1))
        val turn = minOf(context.graph.today.snapshot.value.nextTurn(clock.now) ?: midnight, midnight)
        val intent = PendingIntent.getBroadcast(context, 3, Intent(context, AlarmReceiver::class.java).setAction(AlarmReceiver.WIDGETS), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        context.getSystemService(AlarmManager::class.java).set(AlarmManager.RTC, turn + 1000, intent)
    }
}

private object Ink {
    val card = ColorProvider(day = Color(0xFF0B202A), night = Color(0xFF061218))
    val main = ColorProvider(day = Color(0xFFF7FCFF), night = Color(0xFFF7FCFF))
    val quiet = ColorProvider(day = Color(0xFFBBD3DC), night = Color(0xFFA8BBC3))
    val accent = ColorProvider(day = Color(0xFF36E9FF), night = Color(0xFF72F2FF))
    val caution = ColorProvider(day = Color(0xFFFFD6A2), night = Color(0xFFFFCC8F))
    val line = ColorProvider(day = Color(0xFF274650), night = Color(0xFF263C46))
}

private val label = TextStyle(Ink.accent, 12.sp, FontWeight.Bold)
private val title = TextStyle(Ink.main, 15.sp, FontWeight.Bold)
private val body = TextStyle(Ink.main, 14.sp)
private val quiet = TextStyle(Ink.quiet, 13.sp)

private fun link(context: Context, to: String): Action = actionStartActivity(Intent(Intent.ACTION_VIEW, Uri.parse("pocketd://$to"), context, MainActivity::class.java))

@Composable
private fun Face(open: Action, content: @Composable () -> Unit) {
    val narrow = LocalSize.current.width < WIDE.width
    Box(GlanceModifier.fillMaxSize().appWidgetBackground().cornerRadius(26.dp).background(Ink.card).clickable(open).padding(horizontal = if (narrow) 12.dp else 16.dp, vertical = 12.dp)) { content() }
}

@Composable
private fun Wordmark(context: Context, text: String, ask: Boolean = false) {
    Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Image(ImageProvider(R.drawable.ic_mark_colour), context.getString(R.string.app_name), GlanceModifier.size(26.dp))
        Spacer(GlanceModifier.width(8.dp))
        Text(text.uppercase(context.resources.configuration.locales[0]), GlanceModifier.defaultWeight(), label, maxLines = 1)
        if (ask) Box(GlanceModifier.clickable(link(context, "ask")).height(48.dp), contentAlignment = Alignment.Center) {
            Text(context.getString(R.string.ask), GlanceModifier.background(Ink.accent).cornerRadius(20.dp).padding(horizontal = 18.dp, vertical = 8.dp), TextStyle(Ink.card, 14.sp, FontWeight.Bold), maxLines = 1)
        }
    }
}

private val SMALL = DpSize(110.dp, 100.dp)
private val WIDE = DpSize(250.dp, 105.dp)
private val TALL = DpSize(144.dp, 174.dp)
private val FULL = DpSize(274.dp, 166.dp)
private val widgetSizes = SizeMode.Responsive(setOf(SMALL, WIDE, TALL, FULL))

@Composable
private fun Separator() = Box(GlanceModifier.fillMaxWidth().height(1.dp).background(Ink.line)) {}

class TodayWidget : GlanceAppWidget() {
    override val sizeMode = widgetSizes

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        // The first pin can happen just after the last refresh, when there were no widgets to wake.
        Widgets.wakeForNextTurn(context)
        val horizon = ImageProvider(WidgetArt.horizon())
        // A live Glance session recomposes on updateAll without rerunning provideGlance. Read the day here
        // so a reminder written immediately after pinning is reflected on the launcher too.
        provideContent { Today(context, horizon) }
    }

    @Composable
    private fun Today(context: Context, horizon: ImageProvider) {
        val graph = context.graph
        val snapshot by graph.today.snapshot.collectAsState()
        val clock = graph.clock()
        // A phone that was off, or an app Android put away, leaves an old day behind. Better to say so than to show it as today.
        val fresh = snapshot.at > 0 && clock.dayGap(snapshot.at) == 0
        val next = Verdict.of(Tile.UP_NEXT, snapshot, clock).takeIf { fresh }
        val due = Verdict.of(Tile.DUE, snapshot, clock).takeIf { fresh }
        val nextWords = next?.let { graph.words.tile(Tile.UP_NEXT, it, clock) }
        val dueWords = due?.takeIf { it is Verdict.Overdue || it is Verdict.DueToday }?.let { graph.words.tile(Tile.DUE, it, clock) }
        val sentence = if (fresh) graph.words.briefBody(snapshot, clock) else context.getString(R.string.widget_open)
        val today = context.getString(R.string.today) + "  ·  " + graph.words.headerDate(clock.today)
        val event = when (next) { is Verdict.Next -> next.event; is Verdict.OnNow -> next.event; else -> null }
        val detail = event?.let { listOfNotNull(graph.words.eventTime(it, clock), it.location, dueWords?.status).joinToString("  ·  ") }
        val largeType = context.resources.configuration.fontScale >= 1.4f
        Face(link(context, "today")) {
                val roomy = LocalSize.current.height >= FULL.height && !largeType
                if (LocalSize.current.width >= FULL.width && roomy) Column(GlanceModifier.fillMaxSize()) {
                    Wordmark(context, today, ask = true)
                    Spacer(GlanceModifier.height(4.dp))
                    Separator()
                    Row(GlanceModifier.fillMaxWidth().defaultWeight(), verticalAlignment = Alignment.CenterVertically) {
                        Column(GlanceModifier.defaultWeight()) {
                            if (event != null) {
                                Text(event.title, style = TextStyle(Ink.main, 21.sp, FontWeight.Bold), maxLines = 1)
                                Spacer(GlanceModifier.height(4.dp))
                                Text(detail.orEmpty(), style = TextStyle(Ink.quiet, 14.sp), maxLines = 2)
                            } else Text(sentence, style = TextStyle(Ink.main, 18.sp, FontWeight.Medium), maxLines = 3)
                        }
                        Spacer(GlanceModifier.width(8.dp))
                        Image(horizon, null, GlanceModifier.width(88.dp).height(70.dp))
                    }
                } else if (LocalSize.current.width >= WIDE.width) Column(GlanceModifier.fillMaxSize()) {
                    Wordmark(context, if (largeType) context.getString(R.string.today) else today, ask = LocalSize.current.height >= FULL.height)
                    Spacer(GlanceModifier.height(5.dp))
                    if (event != null) {
                        Text(event.title, style = TextStyle(Ink.main, 19.sp, FontWeight.Bold), maxLines = 1)
                        Text(detail.orEmpty(), style = body, maxLines = 1)
                    } else Text(sentence, GlanceModifier.defaultWeight(), body, maxLines = 2)
                } else if (largeType) Column(GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
                    if (event != null) {
                        Text(graph.words.eventTime(event, clock), style = TextStyle(Ink.accent, 13.sp, FontWeight.Bold), maxLines = 1)
                        Text(event.title, style = body, maxLines = if (LocalSize.current.height >= FULL.height) 3 else 1)
                    } else Text(dueWords?.status ?: nextWords?.takeIf { next !is Verdict.Off }?.status ?: sentence, style = body, maxLines = if (LocalSize.current.height >= FULL.height) 4 else 2)
                } else Column(GlanceModifier.fillMaxSize()) {
                    Wordmark(context, context.getString(if (event == null) R.string.today else R.string.tile_up_next))
                    Spacer(GlanceModifier.height(6.dp))
                    if (roomy) Image(horizon, null, GlanceModifier.fillMaxWidth().height(48.dp))
                    if (event != null) {
                        Text(event.title, style = title, maxLines = 2)
                        // The hour and not "in 20 min", which would be wrong a minute later.
                        Text(if (next is Verdict.OnNow) context.getString(R.string.until, graph.words.time(event.end, clock)) else graph.words.time(event.start, clock), style = TextStyle(Ink.accent, 13.sp, FontWeight.Medium))
                    } else Text(nextWords?.takeIf { next !is Verdict.Off }?.let { it.status + "\n" + it.sentence } ?: sentence, style = quiet, maxLines = if (roomy) 3 else 2)
                    Spacer(GlanceModifier.defaultWeight())
                    if (dueWords != null && roomy && next !is Verdict.Off) Text(dueWords.status, style = TextStyle(if (due.tone == Tone.WARNING) Ink.caution else Ink.accent, 13.sp, FontWeight.Bold), maxLines = 1)
                }
        }
    }
}

class RoutinesWidget : GlanceAppWidget() {
    override val sizeMode = widgetSizes

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        Widgets.wakeForNextTurn(context)
        val graph = context.graph
        val initial = graph.routines.all.filterNotNull().first()
        provideContent { Schedule(context, initial) }
    }

    @Composable
    private fun Schedule(context: Context, initial: List<Routine>) {
        val graph = context.graph
        val stored by graph.routines.all.collectAsState()
        val runs by graph.routines.runs.collectAsState()
        val routines = stored ?: initial
        val clock = graph.clock()
        val next = routines.filter { it.enabled }.mapNotNull { r -> r.next(clock.now, clock.zone)?.let { r to it } }.minByOrNull { it.second }
        val latest = runs.firstOrNull()?.let { run -> routines.firstOrNull { it.id == run.routineId }?.let { it to run } }
        val largeType = context.resources.configuration.fontScale >= 1.4f
        val art = remember(next?.second, clock.zone) { ImageProvider(next?.let { WidgetArt.clock(java.time.Instant.ofEpochMilli(it.second).atZone(clock.zone).toLocalTime()) } ?: WidgetArt.horizon()) }
        val whenText = next?.let { (_, at) ->
            if (clock.dayGap(at) == 0) graph.words.time(at, clock)
            else context.getString(R.string.day_at_time, graph.words.day(at, clock), graph.words.time(at, clock))
        }
        Face(link(context, "routines")) {
            if (largeType) {
                // Keep the time, date and name on separate lines. An oversized header can otherwise push the
                // time out of a two-cell widget, leaving just “Monday at …”.
                Column(GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
                    if (next == null) Text(context.getString(if (routines.isEmpty()) R.string.no_routines else R.string.nothing_coming_up), style = body, maxLines = 3)
                    else {
                        val tall = LocalSize.current.height >= FULL.height
                        Text(graph.words.time(next.second, clock), style = TextStyle(Ink.accent, 14.sp, FontWeight.Bold), maxLines = 1)
                        if (tall) Text(graph.words.day(next.second, clock), style = TextStyle(Ink.quiet, 12.sp), maxLines = 1)
                        Text(next.first.title, style = body, maxLines = if (tall) 2 else 1)
                    }
                }
            } else {
                Column(GlanceModifier.fillMaxSize()) {
                    val roomy = LocalSize.current.height >= FULL.height
                    val wide = LocalSize.current.width >= WIDE.width
                    Wordmark(context, context.getString(R.string.routines))
                    if (roomy && !wide) Box(GlanceModifier.fillMaxWidth().defaultWeight(), contentAlignment = Alignment.Center) {
                        Image(art, null, GlanceModifier.size(68.dp))
                    } else Spacer(GlanceModifier.height(6.dp))
                    if (next != null) {
                        Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                            if (roomy && wide) {
                                Image(art, null, GlanceModifier.size(58.dp))
                                Spacer(GlanceModifier.width(12.dp))
                            }
                            Column(GlanceModifier.defaultWeight()) {
                                Text(next.first.title, style = if (roomy) TextStyle(Ink.main, 17.sp, FontWeight.Bold) else title, maxLines = if (roomy && !wide) 2 else 1)
                                Text(whenText.orEmpty(), style = TextStyle(Ink.accent, 13.sp, FontWeight.Medium), maxLines = if (roomy) 2 else 1)
                            }
                        }
                    } else {
                        Text(context.getString(if (routines.isEmpty()) R.string.no_routines else R.string.nothing_coming_up), style = title, maxLines = 2)
                        if (routines.isEmpty()) Text(context.getString(R.string.widget_routines_empty), style = quiet, maxLines = 2)
                    }
                    if (latest != null && wide && roomy) {
                        val (routine, run) = latest
                        val trouble = run.outcome !in setOf(RoutineRun.Outcome.DONE, RoutineRun.Outcome.NOTHING)
                        Spacer(GlanceModifier.defaultWeight())
                        Separator()
                        Spacer(GlanceModifier.height(6.dp))
                        Row { Text(routine.title, style = TextStyle(if (trouble) Ink.caution else Ink.main, 12.sp), maxLines = 1); Spacer(GlanceModifier.width(6.dp)); Text(if (clock.dayGap(run.ranAt) == 0) graph.words.time(run.ranAt, clock) else graph.words.day(run.ranAt, clock), style = TextStyle(Ink.quiet, 12.sp), maxLines = 1) }
                    }
                }
            }
        }
    }
}

class TodayWidgetReceiver : GlanceAppWidgetReceiver() { override val glanceAppWidget = TodayWidget() }
class RoutinesWidgetReceiver : GlanceAppWidgetReceiver() { override val glanceAppWidget = RoutinesWidget() }
