package dev.pocketd.app.domain.day

import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/** Calendar days and elapsed time follow different clocks when the offset changes overnight. */
object HealthArithmetic {
    data class StepHour(val start: Instant, val steps: Long?, val hasSource: Boolean)
    data class SleepInterval(val start: Instant, val end: Instant)

    /** A provider can send empty groups for every hour in the query. Keep a recorded zero, and leave
     * days without a reading out of the median and the chart. When an hour repeats, both halves count. */
    fun hourlySteps(hours: List<StepHour>, zone: ZoneId): Map<LocalDate, IntArray> {
        val days = sortedMapOf<LocalDate, IntArray>()
        for (hour in hours) {
            val count = hour.steps ?: continue
            if (count < 0L || (count == 0L && !hour.hasSource)) continue
            val at = hour.start.atZone(zone)
            days.getOrPut(at.toLocalDate()) { IntArray(24) }[at.hour] += count.toInt()
        }
        return days
    }

    /** Merge overlapping reports first. Each uninterrupted interval belongs to the day it ended on.
     * A broken tracker can leave a record open for days; PocketdKit discards those runs entirely. */
    fun sleepMinutes(intervals: List<SleepInterval>, zone: ZoneId): Map<LocalDate, Int> {
        val totals = sortedMapOf<LocalDate, Duration>()
        fun add(interval: SleepInterval) {
            val duration = Duration.between(interval.start, interval.end)
            if (duration > Duration.ofDays(1)) return
            val day = interval.end.atZone(zone).toLocalDate()
            totals[day] = (totals[day] ?: Duration.ZERO) + duration
        }
        var current: SleepInterval? = null
        for (period in intervals.sortedBy { it.start }) {
            if (period.end <= period.start) continue
            val previous = current
            if (previous != null && period.start <= previous.end) {
                current = previous.copy(end = maxOf(previous.end, period.end))
            } else {
                if (previous != null) add(previous)
                current = period
            }
        }
        current?.let(::add)
        return totals.mapValues { it.value.toMinutes().toInt() }.filterValues { it > 0 }
    }
}
