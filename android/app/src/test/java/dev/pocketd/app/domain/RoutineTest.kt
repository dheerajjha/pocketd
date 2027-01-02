package dev.pocketd.app.domain

import dev.pocketd.app.data.RoutineRow
import dev.pocketd.app.domain.day.CalendarRange
import dev.pocketd.app.domain.day.ReminderFilter
import dev.pocketd.app.domain.pro.ProAccess
import dev.pocketd.app.domain.routine.EVERY_DAY
import dev.pocketd.app.domain.routine.Recurrence
import dev.pocketd.app.domain.routine.Routine
import dev.pocketd.app.domain.routine.RoutineTemplate
import dev.pocketd.app.domain.routine.WORKDAYS
import dev.pocketd.app.domain.routine.Work
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId

class RoutineTest {
    private val london = ZoneId.of("Europe/London")
    private fun at(year: Int, month: Int, day: Int, hour: Int, minute: Int = 0, zone: ZoneId = london) = LocalDateTime.of(year, month, day, hour, minute).atZone(zone).toInstant().toEpochMilli()
    private fun wall(at: Long, zone: ZoneId = london) = Instant.ofEpochMilli(at).atZone(zone).toLocalDateTime()
    private fun routine(repeats: Recurrence, time: LocalTime = LocalTime.of(9, 0), created: Long = 0) = Routine(title = "R", work = Work.Brief, repeats = repeats, time = time, createdAt = created)
    private val daily = routine(Recurrence.Weekly(EVERY_DAY))

    @Test fun nextIsLaterTodayOrElseTomorrowAndNeverTheOneJustDone() {
        assertEquals(at(2026, 9, 14, 9), daily.next(at(2026, 9, 14, 8), london))
        assertEquals(at(2026, 9, 15, 9), daily.next(at(2026, 9, 14, 9), london))
        assertEquals("over a month end", at(2026, 2, 1, 9), daily.next(at(2026, 1, 31, 10), london))
        assertEquals(at(2026, 9, 15, 0), routine(Recurrence.Weekly(EVERY_DAY), LocalTime.MIDNIGHT).next(at(2026, 9, 14, 0), london))
    }

    @Test fun nineStaysNineWhenTheClocksChange() {
        val spring = daily.next(at(2026, 3, 28, 9), london)!!
        assertEquals(LocalDateTime.of(2026, 3, 29, 9, 0), wall(spring)); assertEquals(23 * 3_600_000L, spring - at(2026, 3, 28, 9))
        val autumn = daily.next(at(2026, 10, 24, 9), london)!!
        assertEquals(LocalDateTime.of(2026, 10, 25, 9, 0), wall(autumn)); assertEquals(25 * 3_600_000L, autumn - at(2026, 10, 24, 9))
    }

    @Test fun aTimeThatDoesNotExistStillComesThatDayAndOneThatComesTwiceComesOnce() {
        val early = routine(Recurrence.Weekly(EVERY_DAY), LocalTime.of(1, 30))
        assertEquals(LocalDate.of(2026, 3, 29), wall(early.next(at(2026, 3, 28, 12), london)!!).toLocalDate())
        val first = early.next(at(2026, 10, 24, 12), london)!!
        assertEquals(LocalDateTime.of(2026, 10, 25, 1, 30), wall(first))
        assertEquals("the second half past one isn't another", LocalDate.of(2026, 10, 26), wall(early.next(first, london)!!).toLocalDate())
    }

    @Test fun nineIsNineWhereverThePhoneIs() {
        val tokyo = ZoneId.of("Asia/Tokyo"); val now = at(2026, 9, 14, 0)
        assertEquals(9, wall(daily.next(now, tokyo)!!, tokyo).hour); assertTrue(daily.next(now, tokyo)!! < daily.next(now, london)!!)
    }

    @Test fun weekdaysPointFridayEveningAtMonday() {
        assertEquals(at(2026, 9, 21, 9), routine(Recurrence.Weekly(WORKDAYS)).next(at(2026, 9, 18, 18), london))
        assertEquals("today's weekday, already gone, waits a week", at(2026, 9, 21, 9), routine(Recurrence.Weekly(setOf(DayOfWeek.MONDAY))).next(at(2026, 9, 14, 10), london))
        assertNull(routine(Recurrence.Weekly(emptySet())).next(at(2026, 9, 14, 10), london))
    }

    @Test fun theThirtyFirstOfAShortMonth() {
        val last = routine(Recurrence.Monthly(31)); val skip = routine(Recurrence.Monthly(31, skipsShortMonths = true))
        assertEquals(at(2026, 2, 28, 9), last.next(at(2026, 1, 31, 10), london)); assertEquals(at(2026, 3, 31, 9), skip.next(at(2026, 1, 31, 10), london))
        assertEquals("a leap year", at(2028, 2, 29, 9), last.next(at(2028, 1, 31, 10), london)); assertEquals("not twice in a long month", at(2026, 4, 30, 9), last.next(at(2026, 3, 31, 9), london))
        assertEquals(at(2026, 3, 30, 9), routine(Recurrence.Monthly(30, skipsShortMonths = true)).next(at(2026, 1, 30, 10), london))
    }

    @Test fun onceIsOnce() {
        val once = routine(Recurrence.Once(LocalDate.of(2028, 5, 1).toEpochDay()))
        assertEquals("however far off", at(2028, 5, 1, 9), once.next(at(2026, 9, 14, 9), london)); assertNull(once.next(at(2028, 5, 1, 9), london))
    }

    @Test fun aMissedOneIsStillWorthDoingForThreeHours() {
        val made = daily.copy(createdAt = at(2026, 9, 1, 12), settledThrough = at(2026, 9, 13, 9))
        assertEquals(at(2026, 9, 14, 9), made.missed(at(2026, 9, 14, 11, 59), london)); assertNull(made.missed(at(2026, 9, 14, 12, 1), london))
        assertNull("dealt with", made.copy(settledThrough = at(2026, 9, 14, 9)).missed(at(2026, 9, 14, 9, 30), london))
        assertNull(made.copy(enabled = false).missed(at(2026, 9, 14, 9, 30), london))
        assertEquals("only the latest of several", at(2026, 9, 14, 9), made.copy(settledThrough = at(2026, 9, 2, 9)).missed(at(2026, 9, 14, 9, 30), london))
    }

    @Test fun whatStopsOneBeingSaved() {
        val now = at(2026, 9, 14, 9)
        assertNull(daily.problem(now, london)); assertEquals(Routine.Problem.NO_NAME, daily.copy(title = " ").problem(now, london)); assertEquals(Routine.Problem.NO_QUESTION, daily.copy(work = Work.Question("  ")).problem(now, london))
        assertEquals(Routine.Problem.NO_DAYS, daily.copy(repeats = Recurrence.Weekly(emptySet())).problem(now, london)); assertEquals(Routine.Problem.PAST, daily.copy(repeats = Recurrence.Once(LocalDate.of(2026, 9, 13).toEpochDay())).problem(now, london))
    }

    @Test fun everyShapeSurvivesTheDatabase() {
        for (work in listOf(Work.Brief, Work.Events(CalendarRange.NEXT_WEEK, true), Work.Reminders(ReminderFilter.ALL_OPEN), Work.Question("What's \"on\"?"))) for (repeats in listOf(Recurrence.Weekly(WORKDAYS), Recurrence.Monthly(31, true), Recurrence.Once(20_000))) {
            val routine = Routine(title = "A", work = work, repeats = repeats, time = LocalTime.of(7, 5), template = RoutineTemplate.WEEKLY_REVIEW, createdAt = 5, settledThrough = 9)
            assertEquals(routine, RoutineRow.of(routine).routine())
        }
    }

    @Test fun theFourOnOffer() {
        assertEquals(listOf(LocalTime.of(7, 30), LocalTime.of(21, 0), LocalTime.of(9, 0), LocalTime.of(18, 0)), RoutineTemplate.entries.map { it.time })
        assertEquals(listOf("morning_brief", "evening_wrap_up", "overdue_watcher", "weekly_review"), RoutineTemplate.entries.map { it.wire })
        assertEquals(Recurrence.Weekly(setOf(DayOfWeek.SUNDAY)), RoutineTemplate.WEEKLY_REVIEW.repeats)
    }
}

class ProAccessTest {
    @Test fun twoTemplatesAreFreeAndANewCustomOneIsNot() {
        assertEquals(listOf(RoutineTemplate.MORNING_BRIEF, RoutineTemplate.OVERDUE_NUDGE), RoutineTemplate.entries.filter { !it.needsPro })
        assertTrue(ProAccess.routineNeedsPro(Work.Brief, null))
    }

    @Test fun whatSomebodyHasIsTheirsToChangeUnlessItBecomesSomethingElse() {
        assertFalse(ProAccess.routineNeedsPro(Work.Brief, Work.Brief)); assertFalse(ProAccess.routineNeedsPro(Work.Reminders(evenWhenEmpty = true), Work.Reminders()))
        assertTrue(ProAccess.routineNeedsPro(Work.Question("x"), Work.Brief)); assertTrue(ProAccess.routineNeedsPro(Work.Reminders(ReminderFilter.TODAY), Work.Reminders()))
        assertFalse("a Pro one stays editable after a refund", ProAccess.routineNeedsPro(Work.Brief, Work.Question("x")))
    }

    @Test fun theRecommendedBrainAndAnyBrainHereAreFree() {
        assertFalse(ProAccess.brainNeedsPro("gemma-4-e2b", "gemma-4-e2b", emptySet())); assertTrue(ProAccess.brainNeedsPro("gemma-4-e4b", "gemma-4-e2b", emptySet())); assertFalse(ProAccess.brainNeedsPro("gemma-4-e4b", "gemma-4-e2b", setOf("gemma-4-e4b")))
    }
}
