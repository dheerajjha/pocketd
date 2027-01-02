package dev.pocketd.app.state

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import dev.pocketd.app.R
import dev.pocketd.app.domain.Demo
import dev.pocketd.app.domain.chat.Suggestion
import dev.pocketd.app.domain.day.Access
import dev.pocketd.app.domain.day.AnswerCard
import dev.pocketd.app.domain.day.CalendarRange
import dev.pocketd.app.domain.day.Clock
import dev.pocketd.app.domain.day.DayAgenda
import dev.pocketd.app.domain.day.DayReminder
import dev.pocketd.app.domain.day.Questions
import dev.pocketd.app.domain.day.ReminderAgenda
import dev.pocketd.app.domain.day.ReminderFilter
import dev.pocketd.app.domain.day.Repeat
import dev.pocketd.app.domain.day.Snapshot
import dev.pocketd.app.domain.day.Tile
import dev.pocketd.app.domain.day.Verdict
import dev.pocketd.app.domain.day.WriteCommand
import dev.pocketd.app.domain.routine.Recurrence
import dev.pocketd.app.domain.routine.Routine
import dev.pocketd.app.domain.routine.RoutineRun
import dev.pocketd.app.domain.routine.RoutineTemplate
import dev.pocketd.app.domain.routine.WORKDAYS
import dev.pocketd.app.domain.routine.Work
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime

/** The sentences the iPhone app says about the same day, read from this app's own strings. */
@RunWith(RobolectricTestRunner::class)
class WordingTest {
    private val context: Context = ApplicationProvider.getApplicationContext()
    private val words = Words(context)
    private fun tile(tile: Tile, s: Snapshot = Demo.snapshot, clock: Clock = Demo.clock(9, 41)) = words.tile(tile, Verdict.of(tile, s, clock), clock).let { it.status to it.sentence }

    @Test fun theFourTiles() {
        assertEquals("Lunch at The Arches" to "In 3h 19m · The Arches", tile(Tile.UP_NEXT))
        assertEquals("Dentist" to "In 2h 45m · 4:30 PM", tile(Tile.UP_NEXT, clock = Demo.clock(13, 45)))
        assertEquals("Dentist" to "On now · until 5:15 PM", tile(Tile.UP_NEXT, clock = Demo.clock(16, 45)))
        assertEquals("Free" to "Nothing else today.", tile(Tile.UP_NEXT, clock = Demo.clock(20)))
        assertEquals("1 overdue" to "Submit expenses was due yesterday.", tile(Tile.DUE))
        assertEquals("1 overdue" to "Call the plumber was due at 5:00 PM.", tile(Tile.DUE, Demo.snapshot.copy(due = listOf(Demo.plumber)), Demo.clock(18)))
        assertEquals("1 overdue" to "Send the invoice was due on Monday.", tile(Tile.DUE, Demo.snapshot.copy(due = listOf(DayReminder("9", "Send the invoice", Demo.at(0, day = 19))))))
        assertEquals("2 today" to "Call the dentist is due at 4:00 PM.", tile(Tile.DUE, Demo.snapshot.copy(due = listOf(Demo.plumber, Demo.dentistCall))))
        assertEquals("All clear" to "Nothing due today.", tile(Tile.DUE, Demo.snapshot.copy(due = emptyList())))
        assertEquals("Rested" to "6h 36m — 29 min under your usual.", tile(Tile.SLEEP))
        assertEquals("Rested" to "7h 2m — about your usual.", tile(Tile.SLEEP, Demo.snapshot.copy(sleptMinutes = 422)))
        assertEquals("Rested" to "6h 36m last night.", tile(Tile.SLEEP, Demo.snapshot.copy(usualSleepMinutes = null)))
        assertEquals("No data" to "No sleep recorded last night.", tile(Tile.SLEEP, Demo.snapshot.copy(sleptMinutes = null)))
        assertEquals("Ahead" to "4,120 steps — you’re usually at 1,187 by now.", tile(Tile.ACTIVITY))
        assertEquals("Ahead" to "4,120 steps — usually 6,100 a day.", tile(Tile.ACTIVITY, Demo.snapshot.copy(usualStepsByNow = null)))
        assertEquals("So far" to "1 step today.", tile(Tile.ACTIVITY, Demo.snapshot.copy(steps = 1, usualStepsByNow = null, usualSteps = null)))
    }

    @Test fun aTileThatIsOffSaysWhatItWouldShow() {
        assertEquals("Off" to "Shows what’s next once connected.", tile(Tile.UP_NEXT, Snapshot())); assertEquals("Off" to "Turn on in Settings to see what’s next.", tile(Tile.UP_NEXT, Snapshot(calendar = Access.REFUSED)))
        assertEquals("None yet" to "Ask Pocketd to remind you, and it shows here.", tile(Tile.DUE, Snapshot())); assertEquals("Not here", tile(Tile.SLEEP, Snapshot(health = Access.UNAVAILABLE)).first)
    }

    @Test fun theBrief() {
        assertEquals("Good morning, Sam. Standup runs until 9:45 AM, then Lunch at The Arches at 1:00 PM. You have 2 reminders due today and 1 overdue, and you slept 6h 36m, 29 min under your usual.", words.brief(Demo.snapshot, " Sam ", Demo.clock(9, 41)))
        assertEquals("Good afternoon. Dentist at 4:30 PM is next. You have nothing due today.", words.brief(Demo.snapshot.copy(due = emptyList(), health = Access.OFF), "", Demo.clock(15)))
        assertEquals("Good evening. Nothing else is on today, and tomorrow starts with Design review at 10:00 AM.", words.brief(Demo.snapshot.copy(reminders = Access.OFF, health = Access.OFF), "", Demo.clock(20)))
        assertEquals("Good evening. Your day shows here once Pocketd can read your calendar.", words.brief(Snapshot(), "", Demo.clock(20)))
    }

    @Test fun aLockScreenIsToldHowManyAndNeverWhat() {
        val said = words.briefNotification(Demo.snapshot, Demo.clock(9, 41))!!
        assertEquals("Your next event is at 1:00 PM, you have 2 reminders due today and 1 overdue, and you slept 6h 36m.", said)
        for (title in Demo.snapshot.events.map { it.title } + Demo.snapshot.due.map { it.title }) assertFalse(title, title in said)
    }

    @Test fun thePages() {
        fun day(clock: Clock, s: Snapshot = Demo.snapshot) = words.agendaSummary(DayAgenda.of(s.events, clock), clock)
        assertEquals("3 events left today. You’re free after 5:15 PM.", day(Demo.clock(9, 41))); assertEquals("Nothing else today. Tomorrow starts at 10:00 AM.", day(Demo.clock(20))); assertEquals("Nothing on your calendar today.", day(Demo.clock(9), Snapshot()))
        fun list(vararg open: DayReminder, clock: Clock = Demo.clock(9)) = words.reminderSummary(ReminderAgenda.of(open.toList(), clock), clock)
        assertEquals("1 overdue and 1 due today.", list(Demo.expenses, Demo.plumber)); assertEquals("1 overdue. Nothing else due today.", list(Demo.expenses)); assertEquals("1 due today, the first at 5:00 PM.", list(Demo.plumber)); assertEquals("Nothing due today. 1 more on your list.", list(DayReminder("8", "Someday"))); assertEquals("Your list is clear.", list())
    }

    @Test fun everyQuestionOnOfferIsOneThePhoneAnswersItself() {
        val asked = mapOf(Suggestion.TODAY to R.string.ask_today, Suggestion.TOMORROW to R.string.ask_tomorrow, Suggestion.THIS_WEEK to R.string.ask_this_week, Suggestion.NEXT_WEEK to R.string.ask_next_week, Suggestion.OVERDUE to R.string.ask_overdue, Suggestion.DUE_TODAY to R.string.ask_due_today,
            Suggestion.DUE_TOMORROW to R.string.ask_due_tomorrow, Suggestion.DUE_THIS_WEEK to R.string.ask_due_this_week, Suggestion.SLEPT to R.string.ask_slept, Suggestion.STEPS to R.string.ask_steps)
        for (suggestion in Suggestion.entries.filter { it.sends }) { val read = Questions.direct(context.getString(asked.getValue(suggestion))); assertNotNull(suggestion.name, read); assertEquals(suggestion.source, read!!.source) }
    }

    /** A reply that says "try this" has to be right about it. */
    @Test fun everySentencePocketdTeachesWorks() {
        val now = LocalDateTime.of(2026, 10, 21, 9, 41)
        fun taught(text: Int) = Regex("“(.+?)”").find(context.getString(text))!!.groupValues[1]
        assertEquals(WriteCommand.AddReminder("Call Mum", LocalDateTime.of(2026, 10, 22, 18, 0), true, null), WriteCommand.parse(taught(R.string.reminder_unclear), now))
        assertEquals(WriteCommand.AddEvent("Lunch with Sam", LocalDateTime.of(2026, 10, 22, 13, 0), 60, null), WriteCommand.parse(taught(R.string.event_unclear), now)); assertEquals(taught(R.string.event_unclear), taught(R.string.event_needs_time))
        assertEquals(WriteCommand.AddReminder("Water the plants", LocalDateTime.of(2026, 10, 25, 9, 0), true, Repeat.WEEKLY), WriteCommand.parse(taught(R.string.no_reminders_text), now))
    }

    @Test fun aReceiptSaysExactlyWhatWasSaved() {
        val clock = Demo.clock(9, 41)
        val call = AnswerCard.Change(AnswerCard.Kind.REMINDER_ADDED, "1", "Call the bank", Demo.at(11, day = 22), true, madeAt = 0)
        assertEquals("“Call the bank” is set for tomorrow at 11:00 AM.", words.change(call, clock)); assertEquals("“Call the bank” is set for Friday.", words.change(call.copy(at = Demo.at(0, day = 23), hasTime = false), clock)); assertEquals("“Call the bank” is on your list.", words.change(call.copy(at = null), clock))
        assertEquals("“Call the bank” is set for tomorrow at 11:00 AM, then every week.", words.change(call.copy(repeat = Repeat.WEEKLY), clock))
        assertEquals("“Lunch” is on your calendar, today at 1:00 PM, for 1h.", words.change(AnswerCard.Change(AnswerCard.Kind.EVENT_ADDED, "2", "Lunch", Demo.at(13), true, 60, madeAt = 0), clock))
        assertEquals("“Call the bank” is off your list again.", words.change(call.copy(undone = true), clock)); assertEquals("“Call the bank” is back on your list.", words.change(call.copy(kind = AnswerCard.Kind.TICKED_OFF, undone = true), clock))
    }

    @Test fun answersThePhoneGives() {
        val clock = Demo.clock(9)
        assertEquals("1 event today.", words.answer(AnswerCard.Events(CalendarRange.TODAY, emptyList(), 1), clock)); assertEquals("No events next week.", words.answer(AnswerCard.Events(CalendarRange.NEXT_WEEK, emptyList()), clock))
        assertEquals("2 reminders are overdue.", words.answer(AnswerCard.Reminders(ReminderFilter.OVERDUE, emptyList(), 2), clock)); assertEquals("Nothing is overdue.", words.answer(AnswerCard.Reminders(ReminderFilter.OVERDUE, emptyList()), clock))
    }

    @Test fun routines() {
        val monday = LocalDate.of(2026, 10, 19)
        assertEquals(listOf("Weekdays", "Weekends", "Every day", "Mon–Wed", "Mon and Thu", "Mon, Wed and Fri", "Tue"), listOf(WORKDAYS, setOf(DayOfWeek.SATURDAY, DayOfWeek.SUNDAY), DayOfWeek.entries.toSet(), setOf(DayOfWeek.MONDAY, DayOfWeek.TUESDAY, DayOfWeek.WEDNESDAY), setOf(DayOfWeek.MONDAY, DayOfWeek.THURSDAY), setOf(DayOfWeek.MONDAY, DayOfWeek.WEDNESDAY, DayOfWeek.FRIDAY), setOf(DayOfWeek.TUESDAY)).map(words::days))
        assertEquals("Monthly on the 31st, or the last day", words.recurrence(Recurrence.Monthly(31), monday)); assertEquals("Monthly on the 2nd", words.recurrence(Recurrence.Monthly(2), monday)); assertEquals("Tomorrow", words.recurrence(Recurrence.Once(monday.plusDays(1).toEpochDay()), monday))
        val nudge = Routine(title = "Overdue nudge", work = RoutineTemplate.OVERDUE_NUDGE.work, repeats = RoutineTemplate.OVERDUE_NUDGE.repeats, time = LocalTime.of(9, 0), template = RoutineTemplate.OVERDUE_NUDGE, createdAt = 0)
        assertEquals("Weekdays at 9:00 AM", words.recurrenceAt(nudge, monday)); assertEquals("Pocketd checks for overdue reminders and tells you when there is something.", words.purpose(nudge.work)); assertEquals("Pocketd checks what is on your calendar today and tells you, even when there is nothing.", words.purpose(Work.Events(evenWhenEmpty = true)))
        assertEquals("Nothing is overdue.", words.run(RoutineRun(routineId = "1", firedAt = 0, outcome = RoutineRun.Outcome.NOTHING), nudge).text); assertTrue(words.run(RoutineRun(routineId = "1", firedAt = 0, outcome = RoutineRun.Outcome.NO_BRAIN), nudge).isTrouble)
        assertEquals("1 reminder is overdue.\nSubmit expenses — due yesterday", words.reminderList(ReminderFilter.OVERDUE, listOf(Demo.expenses), Demo.clock(9)))
        assertEquals("1 reminder is overdue. · Submit expenses — due yesterday", words.preview(words.reminderList(ReminderFilter.OVERDUE, listOf(Demo.expenses), Demo.clock(9))))
    }

    @Test fun sizes() { assertEquals(listOf("2.48 GB", "373 MB", "12 KB"), listOf(2_481_831_936, 373_719_040, 12_400).map(words::bytes)); assertEquals(listOf("999", "1.2K", "48K", "3.4M"), listOf(999, 1234, 48_200, 3_400_000).map(words::compact)) }
}
