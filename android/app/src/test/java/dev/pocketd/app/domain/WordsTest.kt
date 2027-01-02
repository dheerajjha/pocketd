package dev.pocketd.app.domain

import dev.pocketd.app.domain.chat.Source
import dev.pocketd.app.domain.day.CalendarRange
import dev.pocketd.app.domain.day.HealthFocus
import dev.pocketd.app.domain.day.MomentPhrase
import dev.pocketd.app.domain.day.MomentPhrase.Reading
import dev.pocketd.app.domain.day.QuestionPlan
import dev.pocketd.app.domain.day.Questions
import dev.pocketd.app.domain.day.Read
import dev.pocketd.app.domain.day.ReminderFilter
import dev.pocketd.app.domain.day.Repeat
import dev.pocketd.app.domain.day.WriteCommand
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.DayOfWeek
import java.time.LocalDateTime

/** The iPhone app's phrases. Monday 14 September 2026, a quarter to two in the morning, unless a test says otherwise. */
class MomentPhraseTest {
    private val now = LocalDateTime.of(2026, 9, 14, 1, 45)
    private fun read(phrase: String, at: LocalDateTime = now) = MomentPhrase.resolve(phrase, at)
    private fun moment(phrase: String, at: LocalDateTime = now) = read(phrase, at) as? Reading.Moment ?: error("$phrase was ${read(phrase, at)}")
    private fun at(day: Int, hour: Int, minute: Int = 0, month: Int = 9) = LocalDateTime.of(2026, month, day, hour, minute)

    @Test fun repeatingPhrasesBecomeAPatternAndAFirstTime() {
        for ((phrase, every, hour) in listOf(
            Triple("every day at 7am", Repeat.DAILY, 7), Triple("each day at 9am", Repeat.DAILY, 9), Triple("daily at 9am", Repeat.DAILY, 9), Triple("every weekday at 8am", Repeat.WEEKDAYS, 8),
            Triple("every week at 10am", Repeat.WEEKLY, 10), Triple("weekly at 10am", Repeat.WEEKLY, 10), Triple("every month at 11am", Repeat.MONTHLY, 11), Triple("every year at 6pm", Repeat.YEARLY, 18),
            Triple("every morning at 7", Repeat.DAILY, 7), Triple("every evening at 9", Repeat.DAILY, 21),
        )) {
            val reading = read(phrase) as? Reading.Repeating ?: error(phrase)
            assertEquals(phrase, every, reading.every)
            assertEquals(phrase, hour, reading.first.hour)
        }
        val tuesday = read("every Tuesday at 6pm") as Reading.Repeating
        assertEquals(Repeat.WEEKLY to at(15, 18), tuesday.every to tuesday.first)
        val friday = read("every Friday") as Reading.Repeating
        assertTrue(!friday.hasTime && friday.first.dayOfWeek == DayOfWeek.FRIDAY)
        assertEquals("a weekday routine starts on one", DayOfWeek.MONDAY, (read("every weekday at 8am", at(19, 10)) as Reading.Repeating).first.dayOfWeek)
    }

    @Test fun refusesARepeatItCannotPlace() {
        for (phrase in listOf("every so often", "every now and then", "every day", "every weekday", "every morning", "repeat", "always")) assertEquals(phrase, Reading.Recurring, read(phrase))
    }

    @Test fun aBareTimeMeansTheNextOne() {
        assertEquals(at(14, 9), moment("at 9").at)
        assertEquals(at(14, 21), moment("at 9", at(14, 9, 30)).at)
        assertEquals(at(14, 17, 30), moment("17:30").at)
        assertEquals("nobody means six in the morning", at(14, 18), moment("6").at)
        assertEquals(at(15, 7), moment("7am", at(14, 8)).at)
    }

    @Test fun aNamedDayKeepsItsDay() {
        for (phrase in listOf("tomorrow at 9", "tomorrow 9", "9 tomorrow", "Tomorrow 9", "tomorrow, 9", "tomorrow 09", "9 tomorrow morning", "tomorrow at nine")) assertEquals(phrase, at(15, 9), moment(phrase).at)
        for ((phrase, hour) in listOf("tomorrow 21" to 21, "tomorrow evening 7" to 19, "8 tomorrow morning" to 8, "tomorrow at 3pm" to 15, "tomorrow at noon" to 12, "half past four tomorrow" to 16, "tomorrow at 5 o\u2019clock" to 17))
            assertEquals(phrase, hour, moment(phrase).at.run { assertEquals(phrase, 15, dayOfMonth); this.hour })
        assertEquals(45, moment("quarter to six tomorrow").at.minute)
        for ((phrase, hour) in listOf("tonight 8" to 20, "8 tonight" to 20, "today 6" to 18, "2 AM today" to 2)) assertEquals(phrase, at(14, hour), moment(phrase).at)
        assertEquals("today is today even when it has gone", at(14, 0, 30), moment("00:30 today").at)
    }

    @Test fun aWeekdayIsTheOneComing() {
        assertEquals(at(18, 17), moment("Friday 5").at)
        assertEquals(at(18, 0), moment("on Friday").at)
        assertEquals("next Monday isn't today", at(21, 0), moment("next Monday").at)
        assertEquals(at(14, 10), moment("monday 10").at)
        assertEquals("Monday at ten, said on Monday at eleven", at(21, 10), moment("monday 10am", at(14, 11)).at)
    }

    @Test fun daysWithoutATimeHaveNone() {
        for ((phrase, day) in listOf("tomorrow" to at(15, 0), "the 25th" to at(25, 0), "on the 25th" to at(25, 0), "by the 25th" to at(25, 0), "the 25" to at(25, 0), "the 14th" to at(14, 0), "the 10th" to at(10, 0, month = 10),
            "the 31st" to at(31, 0, month = 10), "this weekend" to at(19, 0), "at the weekend" to at(19, 0), "next week" to at(21, 0), "in 3 days" to at(17, 0), "25 December" to at(25, 0, month = 12), "december 25th" to at(25, 0, month = 12))) {
            val reading = moment(phrase)
            assertEquals(phrase, day, reading.at)
            assertTrue(phrase, !reading.hasTime)
        }
        assertEquals("a date that has gone is next year's", 2027, moment("3 march").at.year)
        assertEquals("a weekend that has begun is today", at(19, 0), moment("this weekend", at(19, 10)).at)
    }

    @Test fun countsForwardFromNow() {
        assertEquals(at(14, 2, 5), moment("in 20 minutes").at)
        assertEquals(at(14, 3, 45), moment("in 2 hours").at)
        assertEquals(at(14, 2, 45), moment("in an hour").at)
        assertEquals(at(14, 2, 15), moment("in half an hour").at)
        for (phrase in listOf("in zero minutes", "in -5 minutes", "in 20 bananas")) assertEquals(phrase, Reading.Unresolved, read(phrase))
    }

    @Test fun nothingItCannotReadBecomesATime() {
        for (phrase in listOf("", "   ", "later", "soon", "sometime", "banana", "when I get round to it", "2025-13-01T00:00:00", "tomorrow 24", "tomorrow 9 9", "before lunch", "at 9 or 10")) assertEquals("'$phrase'", Reading.Unresolved, read(phrase))
        assertEquals(at(14, 2), moment("2026-09-14T02:00:00").at)
    }
}

class WriteCommandTest {
    private val now = LocalDateTime.of(2026, 9, 14, 10, 0)
    private fun parse(text: String) = WriteCommand.parse(text, now)
    private fun reminder(title: String, at: LocalDateTime? = null, hasTime: Boolean = at != null, repeat: Repeat? = null) = WriteCommand.AddReminder(title, at, hasTime, repeat)
    private fun at(day: Int, hour: Int, minute: Int = 0) = LocalDateTime.of(2026, 9, day, hour, minute)

    @Test fun readsADirectInstruction() {
        for ((text, expected) in listOf(
            "Remind me to buy milk at 6pm" to reminder("Buy milk", at(14, 18)),
            "Remind me to call Jun at 2pm." to reminder("Call Jun", at(14, 14)),
            "remind me to call mom" to reminder("Call mom"),
            "Please remind me to 買牛奶." to reminder("買牛奶"),
            "Remind me tomorrow at 9 to buy milk" to reminder("Buy milk", at(15, 9)),
            "Remind me in 20 minutes about the oven" to reminder("The oven", at(14, 10, 20)),
            "Would you please set a reminder for 6 PM to buy milk?" to reminder("Buy milk", at(14, 18)),
            "Please remind me again to water the plants." to reminder("Water the plants"),
            "Remind me not to call Jun." to reminder("Not to call Jun"),
            "Remind me to buy milk tomorrow." to reminder("Buy milk", at(15, 0), hasTime = false),
            "Remind me to take the pills every day at 8am" to reminder("Take the pills", at(15, 8), repeat = Repeat.DAILY),
            "add bread to my shopping list" to reminder("Bread"),
            "Remind me to meet Sam at the station at 5" to reminder("Meet Sam at the station", at(14, 17)),
        )) assertEquals(text, expected, parse(text))
    }

    @Test fun readsAnEventAndItsLength() {
        assertEquals(WriteCommand.AddEvent("Lunch with Sam", at(14, 15), 60, null), parse("Could you please add lunch with Sam to my calendar at 3pm?"))
        assertEquals(WriteCommand.AddEvent("Workout", at(14, 18), 90, null), parse("Add a 90-minute workout at 6pm"))
        assertEquals(WriteCommand.AddEvent("Lunch", at(14, 15), 30, null), parse("Add lunch at 3pm for 30 minutes."))
        assertEquals(WriteCommand.AddEvent("Standup", at(15, 9), 60, Repeat.WEEKDAYS), parse("Schedule standup every weekday at 9am"))
        assertEquals("an event needs a time", WriteCommand.Unclear(WriteCommand.Kind.EVENT, WriteCommand.Why.NO_TIME), parse("Add lunch with Sam to my calendar"))
    }

    @Test fun readsATick() {
        assertEquals(WriteCommand.TickOff("Buy milk"), parse("Tick off buy milk"))
        assertEquals(WriteCommand.TickOff("Return cobalt key"), parse("Please mark the reminder ‘Return cobalt key’ as done."))
        assertEquals(WriteCommand.TickOff("Return cobalt key"), parse("Please mark Return cobalt key as done."))
    }

    /** Every sentence the iPhone's tests use to tempt a brain into a change nobody asked for. */
    @Test fun leavesEverythingElseAlone() {
        for (text in listOf(
            "I really should call Jun after lunch.", "If I added a reminder called 'Pick up tiles' without a due date, would it still appear in my open reminders?", "Which reminder is due tomorrow, and at what time?",
            "A box holds 6 pencils. How many pencils are in 7 full boxes?", "Can you tell me how to add a reminder to return the key?", "Please do not schedule lunch at 3pm.", "Add lunch at 3pm only if I tell you to.",
            "Add lunch at 3pm, not tomorrow.", "Please explain how to mark Return cobalt key done.", "Create a reminder app in Python.", "Create a reminder for example, not a real one.", "¿Debería llamar a Jun después de comer?",
            "Add the numbers 6 and 7", "Remind me who wrote Hamlet?", "Could you remind me where Hamlet was written?", "Remind me which play features Ophelia?", "Remind me when Hamlet was written?", "Please remind me again who wrote it.",
            "Remind me of the author’s name.", "Remind me about Hamlet.", "Remind me to whom Hamlet is speaking.", "Remind me when my next meeting starts?", "What's on tomorrow?", "book a flight to Oslo", "set a timer for 10 minutes",
        )) assertNull(text, parse(text))
    }

    /** Nothing is saved when part of it can't be read, and the title never swallows the time. */
    @Test fun saysSoWhenItCannotReadTheTime() {
        val unclear = WriteCommand.Unclear(WriteCommand.Kind.REMINDER, WriteCommand.Why.UNREADABLE_TIME)
        for (text in listOf("Remind me to buy milk before lunch", "Remind me to buy milk every so often on monday or tuesday", "Remind me to call at 9 or 10")) assertEquals(text, unclear, parse(text))
        assertEquals("a quoted name may hold a day", reminder("Friday report", at(15, 9)), parse("Remind me to “Friday report” tomorrow at 9"))
    }
}

class QuestionsTest {
    @Test fun aWholeListQuestionIsAnsweredByThePhone() {
        for ((text, read) in listOf(
            "What's on tomorrow?" to Read.Calendar(CalendarRange.TOMORROW), "what’s on today" to Read.Calendar(CalendarRange.TODAY), "What is on my calendar next week?" to Read.Calendar(CalendarRange.NEXT_WEEK),
            "Anything overdue?" to Read.Reminders(ReminderFilter.OVERDUE), "What's due today?" to Read.Reminders(ReminderFilter.TODAY), "show my reminders" to Read.Reminders(ReminderFilter.ALL_OPEN),
            "How did I sleep last night?" to Read.Health(HealthFocus.SLEEP), "how active have I been" to Read.Health(HealthFocus.STEPS),
        )) assertEquals(text, QuestionPlan.Direct(read), Questions.plan(text))
    }

    @Test fun anythingMoreIsForTheBrainWithTheFactsInFrontOfIt() {
        for ((text, sources) in listOf(
            "What meetings do I have tomorrow?" to listOf(Source.CALENDAR), "Am I free on Friday?" to listOf(Source.CALENDAR), "When is my next appointment?" to listOf(Source.CALENDAR), "Am I busy tomorrow afternoon" to listOf(Source.CALENDAR),
            "How many steps did I walk this week?" to listOf(Source.HEALTH), "Did I sleep better than my usual?" to listOf(Source.HEALTH), "What tasks are left for today?" to listOf(Source.REMINDERS),
            "Sort my day out" to listOf(Source.CALENDAR, Source.REMINDERS), "Do I have anything on?" to listOf(Source.CALENDAR, Source.REMINDERS),
        )) assertEquals(text, sources, (Questions.plan(text) as? QuestionPlan.Grounded)?.reads?.map { it.source })
        assertEquals(CalendarRange.TOMORROW, ((Questions.plan("What meetings do I have tomorrow?") as QuestionPlan.Grounded).reads.single() as Read.Calendar).range)
    }

    @Test fun conversationReadsNothing() {
        for (text in listOf("hello", "", "thanks, that's great", "Write me a poem about the sea", "Find me a restaurant", "Listen to some music", "It worked out eventually", "Write a heartbreaking story", "Tell me about Stephen King",
            "Explain why that trend is alarming", "help me plan a party", "Write a story about tomorrow", "What time is it?", "How do I schedule a cron job?", "Describe an inviting living room")) assertEquals(text, QuestionPlan.Chat, Questions.plan(text))
    }

}
