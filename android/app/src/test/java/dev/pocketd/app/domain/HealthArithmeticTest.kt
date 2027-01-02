package dev.pocketd.app.domain

import dev.pocketd.app.domain.day.HealthArithmetic
import dev.pocketd.app.domain.day.HealthArithmetic.SleepInterval
import dev.pocketd.app.domain.day.HealthArithmetic.StepHour
import dev.pocketd.app.domain.day.Usual
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

class HealthArithmeticTest {
    private val zone = ZoneId.of("America/New_York")

    @Test fun aDayOfEmptyBucketsIsNotARecordedZero() {
        val first = Instant.parse("2026-11-04T05:00:00Z")
        val day = LocalDate.of(2026, 11, 4)
        val hours = List(24) { StepHour(first.plusSeconds(it * 3600L), null, false) } + listOf(
            StepHour(first.plusSeconds(86_400), 0, false),
            StepHour(first.plusSeconds(2 * 86_400), 0, true),
            StepHour(first.plusSeconds(3 * 86_400), 4_197, false), // Older providers omit origin metadata.
        )
        val days = HealthArithmetic.hourlySteps(hours, zone)
        assertNull(days[day]); assertNull(days[day.plusDays(1)])
        assertEquals(0, days[day.plusDays(2)]!!.sum())
        assertEquals(4_197, days[day.plusDays(3)]!!.sum())
        assertEquals(2_099, Usual.steps(days.values.map { it.sum() }))
    }

    @Test fun theRepeatedHourIsOneEntryWithBothCounts() {
        val hours = listOf(StepHour(Instant.parse("2026-11-01T05:00:00Z"), 120, true), StepHour(Instant.parse("2026-11-01T06:00:00Z"), 30, true))
        val day = HealthArithmetic.hourlySteps(hours, zone).values.single()
        assertEquals(150, day[1]); assertEquals(150, day.sum())
    }

    private fun sleep(from: String, until: String) = SleepInterval(Instant.parse(from), Instant.parse(until))

    @Test fun twoSourcesAndANapCountEachMinuteOnce() {
        val night = listOf(
            sleep("2026-10-21T05:00:00Z", "2026-10-21T11:00:00Z"),
            sleep("2026-10-21T03:00:00Z", "2026-10-21T08:00:00Z"),
            sleep("2026-10-21T03:30:00Z", "2026-10-21T03:40:00Z"),
            sleep("2026-10-21T16:00:00Z", "2026-10-21T16:30:00Z"),
        )
        assertEquals(mapOf(LocalDate.of(2026, 10, 21) to 510), HealthArithmetic.sleepMinutes(night, zone))
    }

    @Test fun springForwardAndLongInvalidSessions() {
        val nights = listOf(
            sleep("2026-03-08T04:00:00Z", "2026-03-08T11:00:00Z"), // 11 PM to 7 AM on a seven-hour night.
            sleep("2026-03-09T04:00:00Z", "2026-03-10T04:00:00Z"),
            sleep("2026-03-10T04:00:00Z", "2026-03-10T04:00:01Z"),
            sleep("2026-03-11T09:00:00Z", "2026-03-11T06:00:00Z"),
        )
        assertEquals(mapOf(LocalDate.of(2026, 3, 8) to 420), HealthArithmetic.sleepMinutes(nights, zone))
    }
}
