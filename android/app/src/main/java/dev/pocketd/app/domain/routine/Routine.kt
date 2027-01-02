package dev.pocketd.app.domain.routine

import dev.pocketd.app.domain.day.CalendarRange
import dev.pocketd.app.domain.day.ReminderFilter
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.YearMonth
import java.time.ZoneId
import java.util.UUID

/** What a routine does when its time comes. */
@Serializable
sealed interface Work {
    /** The name usage data knows it by. */
    val wire: String

    /** Today's brief, delivered. */
    @Serializable @SerialName("brief") data object Brief : Work { override val wire get() = "brief" }

    /** Looks at the calendar, and speaks up when there is something, or always if asked to. */
    @Serializable @SerialName("events")
    data class Events(val range: CalendarRange = CalendarRange.TODAY, val evenWhenEmpty: Boolean = false) : Work { override val wire get() = "watcher" }

    @Serializable @SerialName("reminders")
    data class Reminders(val filter: ReminderFilter = ReminderFilter.OVERDUE, val evenWhenEmpty: Boolean = false) : Work { override val wire get() = "watcher" }

    @Serializable @SerialName("question")
    data class Question(val prompt: String) : Work { override val wire get() = "prompt" }
}

/** Which days it comes round on. */
@Serializable
sealed interface Recurrence {
    fun fallsOn(day: LocalDate): Boolean
    /** Whether it can ever come round. */
    val isPossible: Boolean

    @Serializable @SerialName("weekly")
    data class Weekly(val days: Set<DayOfWeek>) : Recurrence {
        override fun fallsOn(day: LocalDate) = day.dayOfWeek in days
        override val isPossible get() = days.isNotEmpty()
    }

    /** [skipsShortMonths] is what somebody who chose the 31st wants in June. The other answer is the last day. */
    @Serializable @SerialName("monthly")
    data class Monthly(val day: Int, val skipsShortMonths: Boolean = false) : Recurrence {
        override fun fallsOn(day: LocalDate): Boolean {
            val length = YearMonth.from(day).lengthOfMonth()
            return if (skipsShortMonths) day.dayOfMonth == this.day else day.dayOfMonth == minOf(this.day, length)
        }
        override val isPossible get() = day in 1..31
    }

    @Serializable @SerialName("once")
    data class Once(val epochDay: Long) : Recurrence {
        override fun fallsOn(day: LocalDate) = day.toEpochDay() == epochDay
        override val isPossible get() = true
    }
}

val WORKDAYS: Set<DayOfWeek> = setOf(DayOfWeek.MONDAY, DayOfWeek.TUESDAY, DayOfWeek.WEDNESDAY, DayOfWeek.THURSDAY, DayOfWeek.FRIDAY)
val EVERY_DAY: Set<DayOfWeek> = DayOfWeek.entries.toSet()

enum class RoutineTemplate(
    val wire: String, val work: Work, val time: LocalTime, val repeats: Recurrence,
    /** The Morning brief and the Overdue nudge are free. The rest is "Every routine", part of Pocketd Pro. */
    val needsPro: Boolean,
) {
    MORNING_BRIEF("morning_brief", Work.Brief, LocalTime.of(7, 30), Recurrence.Weekly(WORKDAYS), false),
    EVENING_WRAP_UP("evening_wrap_up", Work.Brief, LocalTime.of(21, 0), Recurrence.Weekly(WORKDAYS), true),
    OVERDUE_NUDGE("overdue_watcher", Work.Reminders(ReminderFilter.OVERDUE), LocalTime.of(9, 0), Recurrence.Weekly(WORKDAYS), false),
    WEEKLY_REVIEW(
        "weekly_review",
        Work.Question("Look at the week ahead. In three or four sentences: what the week looks like, which days have the most on them, and anything already overdue. Plain and specific. No lists and no headings. Only mention things you actually found."),
        LocalTime.of(18, 0), Recurrence.Weekly(setOf(DayOfWeek.SUNDAY)), true,
    );

    val originalTitle: String get() = when (this) {
        MORNING_BRIEF -> "Morning brief"; EVENING_WRAP_UP -> "Evening wrap-up"
        OVERDUE_NUDGE -> "Overdue nudge"; WEEKLY_REVIEW -> "Weekly review"
    }
}

data class Routine(
    val id: String = UUID.randomUUID().toString(),
    val title: String,
    val work: Work,
    val repeats: Recurrence,
    val time: LocalTime,
    val enabled: Boolean = true,
    val template: RoutineTemplate? = null,
    val createdAt: Long,
    /** Every firing up to here has been dealt with, one way or another. */
    val settledThrough: Long = createdAt,
) {
    /** The next time it goes off after [after], or null when it never will. */
    fun next(after: Long, zone: ZoneId): Long? {
        if (!repeats.isPossible) return null
        val from = Instant.ofEpochMilli(after).atZone(zone).toLocalDate()
        // A little over a year reaches the 31st of anything, and a leap year's extra day.
        return (0L..HORIZON_DAYS).asSequence().map { from.plusDays(it) }.filter { repeats.fallsOn(it) }.map { instant(it, zone) }.firstOrNull { it > after }
            ?: (repeats as? Recurrence.Once)?.let { instant(LocalDate.ofEpochDay(it.epochDay), zone) }?.takeIf { it > after }
    }

    /** A clock change can remove 2:30 altogether. atZone moves it on, so the routine still happens that day. */
    private fun instant(day: LocalDate, zone: ZoneId) = day.atTime(time).atZone(zone).toInstant().toEpochMilli()

    /**
     * The latest firing nobody has dealt with, if it is still worth doing. A phone that was off at 7:30 and on again at
     * eight still wants its brief; one switched on in the evening doesn't.
     */
    fun missed(now: Long, zone: ZoneId): Long? {
        if (!enabled) return null
        var last: Long? = null
        var at = next(maxOf(settledThrough, now - 8 * 86_400_000L), zone)
        while (at != null && at <= now) { last = at; at = next(at, zone) }
        return last?.takeIf { now - it <= GRACE_MILLIS }
    }

    enum class Problem { NO_NAME, NO_QUESTION, NO_DAYS, PAST }

    /** What stops it being saved, or nothing. */
    fun problem(now: Long, zone: ZoneId): Problem? = when {
        title.isBlank() -> Problem.NO_NAME
        work is Work.Question && work.prompt.isBlank() -> Problem.NO_QUESTION
        !repeats.isPossible -> Problem.NO_DAYS
        repeats is Recurrence.Once && next(now, zone) == null -> Problem.PAST
        else -> null
    }

    companion object {
        const val GRACE_MILLIS = 3 * 60 * 60 * 1000L
        const val HISTORY = 20
        private const val HORIZON_DAYS = 400L

        fun of(template: RoutineTemplate, title: String, now: Long, time: LocalTime = template.time, repeats: Recurrence = template.repeats) =
            Routine(title = title, work = template.work, repeats = repeats, time = time, template = template, createdAt = now)
    }
}

data class RoutineRun(val id: Long = 0, val routineId: String, val firedAt: Long, val ranAt: Long = firedAt, val outcome: Outcome, val text: String = "") {
    enum class Outcome {
        DONE,
        /** It looked and there was nothing to say. */
        NOTHING,
        /** It couldn't read what it needed. */
        CANNOT_READ,
        /** There was no brain to write it. */
        NO_BRAIN,
        FAILED,
    }
}
