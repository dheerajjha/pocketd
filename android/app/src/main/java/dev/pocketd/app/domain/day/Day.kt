package dev.pocketd.app.domain.day

import kotlinx.serialization.Serializable
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.time.temporal.TemporalAdjusters
import kotlin.math.abs
import kotlin.math.roundToInt

/** Now, where the phone is. Passed in everywhere, so midnight and a clock change can be tested on any day. */
data class Clock(val now: Long, val zone: ZoneId) {
    val local: LocalDateTime get() = LocalDateTime.ofInstant(Instant.ofEpochMilli(now), zone)
    val today: LocalDate get() = local.toLocalDate()
    fun date(at: Long): LocalDate = Instant.ofEpochMilli(at).atZone(zone).toLocalDate()
    fun startOf(day: LocalDate): Long = day.atStartOfDay(zone).toInstant().toEpochMilli()
    fun millis(at: LocalDateTime): Long = at.atZone(zone).toInstant().toEpochMilli()
    /** Whole days from today: 0 today, 1 tomorrow, -1 yesterday. */
    fun dayGap(at: Long): Int = ChronoUnit.DAYS.between(today, date(at)).toInt()
}

/** Text somebody else can write: an invitation's title, a shared calendar's place. Chat markers and line breaks come out before a brain or a screen sees it. */
fun plain(text: String, limit: Int = 200): String = text
    .replace(Regex("<\\|[^>]{0,40}\\|?>|<\\|?/?(?:think|im_start|im_end|start_of_turn|end_of_turn|turn|system|user|assistant|channel)\\|?>", RegexOption.IGNORE_CASE), " ")
    .replace(Regex("[\\p{Cntrl}\\u2028\\u2029\\u200b-\\u200f\\u202a-\\u202e\\u2066-\\u2069]+"), " ").replace(Regex("\\s+"), " ").trim()
    .let { if (it.length > limit) it.take(limit).trimEnd() + "…" else it }

/** Cut at a word where there is one, so a title never ends half way through. */
fun clipped(title: String, limit: Int = 48): String {
    val flat = title.split(Regex("\\s+")).joinToString(" ").trim()
    if (flat.length <= limit) return flat
    val head = flat.take(limit)
    val space = head.lastIndexOf(' ')
    return (if (space > limit / 2) head.take(space) else head) + "…"
}

@Serializable
data class DayEvent(val id: Long, val title: String, val start: Long, val end: Long, val allDay: Boolean = false, val location: String? = null) {
    fun isOn(now: Long) = now in start until end
    val minutes get() = ((end - start) / 60_000).toInt()
}

@Serializable
data class DayReminder(val id: String, val title: String, val due: Long? = null, val dueHasTime: Boolean = false, val repeat: Repeat? = null) {
    /** Due on a day and no time, it is late once that day is over and not at one minute past midnight. */
    fun isOverdue(clock: Clock): Boolean = due != null && if (dueHasTime) due < clock.now else clock.date(due) < clock.today
}

/** Whether a source can be read, and if not, whose turn it is. */
@Serializable
enum class Access { CONNECTED, OFF, REFUSED, UNAVAILABLE; val isReadable get() = this == CONNECTED }

/** Everything Today is drawn from, read once so the tiles and the brief can't disagree. */
@Serializable
data class Snapshot(
    val at: Long = 0,
    val calendar: Access = Access.OFF,
    val reminders: Access = Access.OFF,
    val health: Access = Access.OFF,
    /** Today and tomorrow. */
    val events: List<DayEvent> = emptyList(),
    /** Every open reminder with a date. */
    val due: List<DayReminder> = emptyList(),
    val sleptMinutes: Int? = null,
    val usualSleepMinutes: Int? = null,
    val steps: Int? = null,
    val usualSteps: Int? = null,
    val usualStepsByNow: Int? = null,
) {
    val hasAnything get() = calendar.isReadable || reminders.isReadable || health.isReadable
    fun next(now: Long) = events.filter { !it.allDay && it.start > now }.minWithOrNull(compareBy({ it.start }, { it.title }))
    fun current(now: Long) = events.filter { !it.allDay && it.isOn(now) }.minWithOrNull(compareBy({ it.end }, { it.title }))
    fun hasNothingToday(clock: Clock) = events.none { clock.date(it.start) == clock.today || it.start < clock.now && it.end > clock.now }
    fun overdue(clock: Clock) = due.filter { it.isOverdue(clock) }.sortedWith(compareBy({ it.due ?: Long.MAX_VALUE }, { it.title }))
    fun dueToday(clock: Clock) = due.filter { it.due != null && clock.date(it.due) == clock.today && !it.isOverdue(clock) }.sortedWith(soonest)

    /** The next moment something here stops being true, so the brief is rewritten then and not on a timer. */
    fun nextTurn(now: Long): Long? =
        (events.filter { !it.allDay }.flatMap { listOf(it.start, it.end) } + due.filter { it.dueHasTime }.mapNotNull { it.due }).filter { it > now }.minOrNull()

    companion object {
        /** A time first, since "today" has all day. */
        val soonest = compareByDescending<DayReminder> { it.dueHasTime }.thenBy { it.due ?: Long.MAX_VALUE }.thenBy { it.title }
    }
}

enum class Comparison { ABOVE, BELOW, USUAL;
    companion object {
        /** Within a tenth of the usual is the usual. */
        fun of(value: Double, usual: Double, tolerance: Double = 0.1): Comparison {
            if (!value.isFinite() || !usual.isFinite() || usual <= 0) return USUAL
            val band = usual * tolerance
            return if (value > usual + band) ABOVE else if (value < usual - band) BELOW else USUAL
        }
    }
}

object Usual {
    /** Shorter than this is a nap or a watch that came off, and would drag the usual down. */
    const val SHORTEST_NIGHT = 120
    const val BASELINE_DAYS = 14

    fun median(values: List<Double>): Double? {
        val sorted = values.filter { it.isFinite() }.sorted()
        if (sorted.isEmpty()) return null
        val middle = sorted.size / 2
        return if (sorted.size % 2 == 0) (sorted[middle - 1] + sorted[middle]) / 2 else sorted[middle]
    }

    fun sleep(nights: List<Int>): Int? = median(nights.filter { it >= SHORTEST_NIGHT }.takeLast(BASELINE_DAYS).map { it.toDouble() })?.roundToInt()
    fun steps(days: List<Int>): Int? = median(days.takeLast(BASELINE_DAYS).map { it.toDouble() })?.roundToInt()

    /** Usual steps by this time of day, from hourly totals. Null until three days have any, which is too few to call usual. */
    fun stepsByNow(hourly: Map<LocalDate, IntArray>, at: LocalDateTime): Int? {
        val totals = hourly.entries.filter { it.key < at.toLocalDate() && it.value.sum() > 0 }.sortedBy { it.key }.takeLast(BASELINE_DAYS)
            .map { (_, hours) -> hours.take(at.hour).sum() + hours.getOrElse(at.hour) { 0 } * at.minute / 60.0 }
        return if (totals.size < 3) null else median(totals)?.roundToInt()
    }
}

enum class Tile(val wire: String) { UP_NEXT("up_next"), DUE("due"), SLEEP("sleep"), ACTIVITY("steps") }
enum class Tone { GOOD, WARNING, NEUTRAL }

/** What a tile has to say, before it is put into words. The word is for a glance, and the number is in the sentence under it. */
sealed interface Verdict {
    val tone: Tone get() = Tone.NEUTRAL

    data class Off(val access: Access) : Verdict { override val tone get() = if (access == Access.REFUSED) Tone.WARNING else Tone.NEUTRAL }
    data class Next(val event: DayEvent, val minutesAway: Int) : Verdict
    data class OnNow(val event: DayEvent) : Verdict
    data class Free(val nothingAllDay: Boolean) : Verdict
    data class Overdue(val count: Int, val first: DayReminder) : Verdict { override val tone get() = Tone.WARNING }
    data class DueToday(val count: Int, val first: DayReminder) : Verdict
    data object AllClear : Verdict { override val tone get() = Tone.GOOD }
    data class Slept(val minutes: Int, val usual: Int?, val against: Comparison) : Verdict {
        override val tone get() = when (against) { Comparison.BELOW -> Tone.WARNING; Comparison.ABOVE -> Tone.NEUTRAL; Comparison.USUAL -> Tone.GOOD }
    }
    data object NoSleep : Verdict
    /** [against] is null when there is no usual to compare with yet. */
    data class Steps(val count: Int, val usualByNow: Int?, val usualDaily: Int?, val against: Comparison?) : Verdict {
        override val tone get() = when { against == Comparison.ABOVE -> Tone.GOOD; against == Comparison.BELOW && usualByNow != null -> Tone.WARNING; else -> Tone.NEUTRAL }
    }
    data object NoSteps : Verdict

    companion object {
        fun of(tile: Tile, s: Snapshot, clock: Clock): Verdict = when (tile) { Tile.UP_NEXT -> upNext(s, clock); Tile.DUE -> due(s, clock); Tile.SLEEP -> sleep(s); Tile.ACTIVITY -> activity(s, clock) }

        private fun upNext(s: Snapshot, clock: Clock): Verdict {
            if (!s.calendar.isReadable) return Off(s.calendar)
            val next = s.next(clock.now)?.takeIf { clock.date(it.start) == clock.today }
            if (next != null) return Next(next, ((next.start - clock.now + 59_999) / 60_000).toInt())
            return s.current(clock.now)?.let { OnNow(it) } ?: Free(s.hasNothingToday(clock))
        }

        private fun due(s: Snapshot, clock: Clock): Verdict {
            if (!s.reminders.isReadable) return Off(s.reminders)
            s.overdue(clock).let { if (it.isNotEmpty()) return Overdue(it.size, it.first()) }
            s.dueToday(clock).let { if (it.isNotEmpty()) return DueToday(it.size, it.first()) }
            return AllClear
        }

        private fun sleep(s: Snapshot): Verdict {
            if (!s.health.isReadable) return Off(s.health)
            val slept = s.sleptMinutes?.takeIf { it > 0 } ?: return NoSleep
            val usual = s.usualSleepMinutes?.takeIf { it > 0 }
            val against = when {
                usual != null -> Comparison.of(slept.toDouble(), usual.toDouble())
                slept < 6 * 60 -> Comparison.BELOW
                slept > 9 * 60 + 30 -> Comparison.ABOVE
                else -> Comparison.USUAL
            }
            return Slept(slept, usual, against)
        }

        private fun activity(s: Snapshot, clock: Clock): Verdict {
            if (!s.health.isReadable) return Off(s.health)
            val steps = s.steps ?: return NoSteps
            val byNow = s.usualStepsByNow?.takeIf { it > 0 }
            if (byNow != null) return Steps(steps, byNow, s.usualSteps, Comparison.of(steps.toDouble(), byNow.toDouble()))
            val daily = s.usualSteps?.takeIf { it > 0 } ?: return Steps(steps, null, null, null)
            // Only a whole day's usual to go on, so this much of it by this time, and a wider margin for guessing.
            val expected = daily * share(clock.local)
            return Steps(steps, null, daily, if (steps >= daily) Comparison.ABOVE else Comparison.of(steps.toDouble(), expected, 0.2))
        }

        /** How much of a day's walking is usually done, between seven in the morning and nine at night. */
        private fun share(at: LocalDateTime) = ((at.hour * 60 + at.minute - 7 * 60) / (14.0 * 60)).coerceIn(0.0, 1.0)
    }
}

/** Your day: what is on, what is left and tomorrow. */
data class DayAgenda(val now: List<DayEvent>, val later: List<DayEvent>, val tomorrow: List<DayEvent>, val leftToday: Int, val freeAfter: Long?, val runsPastMidnight: Boolean, val hadNothing: Boolean) {
    val isEmpty get() = now.isEmpty() && later.isEmpty() && tomorrow.isEmpty()

    companion object {
        fun of(events: List<DayEvent>, clock: Clock): DayAgenda {
            val ordered = events.sortedWith(compareBy<DayEvent> { it.start }.thenByDescending { it.allDay }.thenBy { it.title })
            val on = ordered.filter { it.isOn(clock.now) || it.allDay && clock.date(it.start) == clock.today }
            val later = ordered.filter { it !in on && it.start > clock.now && clock.date(it.start) == clock.today }
            val tomorrow = ordered.filter { it !in on && clock.dayGap(it.start) == 1 }
            val left = (on + later).filter { !it.allDay }
            val lastEnd = left.maxOfOrNull { it.end }
            val past = lastEnd != null && clock.date(lastEnd - 1) != clock.today
            return DayAgenda(on, later, tomorrow, left.size, lastEnd.takeIf { !past }, past, ordered.none { clock.date(it.start) == clock.today || it.isOn(clock.now) })
        }
    }
}

data class ReminderAgenda(val overdue: List<DayReminder>, val today: List<DayReminder>, val later: List<DayReminder>) {
    val isEmpty get() = overdue.isEmpty() && today.isEmpty() && later.isEmpty()

    companion object {
        fun of(open: List<DayReminder>, clock: Clock): ReminderAgenda {
            val (late, rest) = open.partition { it.isOverdue(clock) }
            val (today, later) = rest.partition { it.due != null && clock.date(it.due) <= clock.today }
            val byDate = compareBy<DayReminder>({ it.due ?: Long.MAX_VALUE }, { it.title })
            return ReminderAgenda(late.sortedWith(byDate), today.sortedWith(Snapshot.soonest), later.sortedWith(byDate))
        }
    }
}

/** The windows a question or a routine names. A week is the phone's own calendar week, whichever day it starts on. */
object Ranges {
    fun of(range: CalendarRange, clock: Clock, weekStart: DayOfWeek): Pair<LocalDate, LocalDate> {
        val today = clock.today
        val monday = today.with(TemporalAdjusters.previousOrSame(weekStart))
        return when (range) {
            CalendarRange.TODAY -> today to today.plusDays(1)
            CalendarRange.TOMORROW -> today.plusDays(1) to today.plusDays(2)
            CalendarRange.THIS_WEEK -> monday to monday.plusWeeks(1)
            CalendarRange.NEXT_WEEK -> monday.plusWeeks(1) to monday.plusWeeks(2)
        }
    }

    fun holds(filter: ReminderFilter, reminder: DayReminder, clock: Clock, weekStart: DayOfWeek): Boolean {
        val day = reminder.due?.let(clock::date)
        fun within(range: CalendarRange) = day != null && of(range, clock, weekStart).let { (from, to) -> day >= from && day < to }
        return when (filter) {
            ReminderFilter.OVERDUE -> reminder.isOverdue(clock)
            ReminderFilter.TODAY -> within(CalendarRange.TODAY)
            ReminderFilter.TOMORROW -> within(CalendarRange.TOMORROW)
            ReminderFilter.THIS_WEEK -> within(CalendarRange.THIS_WEEK)
            ReminderFilter.ALL_OPEN -> true
        }
    }
}

/** Minutes either side of the usual that still count as about the same. */
fun isAboutUsual(difference: Int) = abs(difference) < 5
