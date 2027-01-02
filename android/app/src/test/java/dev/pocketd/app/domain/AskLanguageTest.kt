package dev.pocketd.app.domain

import dev.pocketd.app.domain.chat.ClaimScreen
import dev.pocketd.app.domain.day.CalendarRange
import dev.pocketd.app.domain.day.HealthFocus
import dev.pocketd.app.domain.day.QuestionPlan
import dev.pocketd.app.domain.day.Questions
import dev.pocketd.app.domain.day.Read
import dev.pocketd.app.domain.day.ReminderFilter
import dev.pocketd.app.domain.day.WriteCommand
import dev.pocketd.app.domain.language.AskCommand
import dev.pocketd.app.domain.language.AskLanguage
import dev.pocketd.app.domain.language.CommandReading
import dev.pocketd.app.domain.language.command
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.DayOfWeek
import java.time.LocalDateTime

/** The Swift suite's original hand-written sentences. No synthetic translation and no model. */
class AskLanguageTest {
    private fun vectors(name: String) = javaClass.getResourceAsStream("/ask/$name.txt")!!.bufferedReader().useLines { lines ->
        lines.map { it.replace("\\n", "\n").split('\t') }.toList()
    }
    private val now = LocalDateTime.of(2026, 12, 25, 10, 30)
    private fun read(code: String, text: String) = AskLanguage.of(code)!!.command(text)

    @Test fun dayListsAndGeneralQuestions() {
        val rows = vectors("questions")
        assertEquals(33, rows.map { it.first() }.distinct().size)
        assertNull(AskLanguage.of("en"))
        val mismatches = mutableListOf<String>()
        for ((code, tomorrow, overdue, sleep, other) in rows) {
            val language = AskLanguage.of(code)!!
            for ((text, read) in listOf(tomorrow to Read.Calendar(CalendarRange.TOMORROW), overdue to Read.Reminders(ReminderFilter.OVERDUE), sleep to Read.Health(HealthFocus.SLEEP), other to null)) {
                val plan = Questions.plan(language.routed(text))
                val actual = when (plan) { QuestionPlan.Chat -> null; is QuestionPlan.Direct -> plan.read; is QuestionPlan.Grounded -> plan.reads.singleOrNull() }
                if (read != actual || read == null && plan != QuestionPlan.Chat || language.command(text) != CommandReading.None) mismatches += "$code: $text → $plan ${language.command(text)}"
            }
        }
        assertEquals(emptyList<String>(), mismatches)
    }

    @Test fun noPersonalDataForGeneralQuestions() {
        val rows = vectors("anythingElse")
        assertEquals(23, rows.size)
        for ((code, text) in rows) {
            assertNull(text, AskLanguage.of(code)!!.question(text))
            assertEquals(text, QuestionPlan.Chat, Questions.plan(AskLanguage.of(code)!!.routed(text)))
            assertEquals(text, CommandReading.None, read(code, text))
        }
    }

    @Test fun remindersPreserveTheTitleAndTime() {
        val rows = vectors("reminders")
        assertEquals(47, rows.size)
        val mismatches = mutableListOf<String>()
        for ((i, row) in rows.withIndex()) {
            val (code, text, title, moment) = row
            val change = read(code, text)
            val expected = AskCommand(WriteCommand.Kind.REMINDER, title, moment.takeUnless { it == "-" })
            if (change != CommandReading.Understood(expected)) mismatches += "$text → $change expected $expected"
            if (i < 33) assertEquals(text, WriteCommand.AddReminder(title, now.plusDays(1).withHour(9).withMinute(0), true, null), expected.resolve(now, DayOfWeek.MONDAY))
        }
        assertEquals(emptyList<String>(), mismatches)
    }

    @Test fun everyTranslatedSampleReminderIsReadWhole() {
        val days = java.io.File("src/debug/resources/sample-days.txt").readLines().map { it.split('|') }
        assertEquals(34, days.size)
        for (row in days.filterNot { it.first() == "en" }) {
            val text = row.last()
            val parsed = read(row.first(), text) as? CommandReading.Understood
            val reminder = parsed?.change?.resolve(now, DayOfWeek.MONDAY) as? WriteCommand.AddReminder
            assertEquals(text, now.withHour(16).withMinute(0), reminder?.at)
        }
    }

    @Test fun eventsAndTicks() {
        for ((code, text, title, tick, open) in listOf(
            listOf("de", "Füge Mittagessen mit Sam morgen um 13 Uhr zu meinem Kalender hinzu", "Mittagessen mit Sam", "Hake Milch kaufen ab", "Milch kaufen"),
            listOf("ja", "明日の午後1時に歯医者をカレンダーに追加して", "歯医者", "牛乳を買うを完了にして", "牛乳を買う"),
            listOf("ar", "أضف غداء مع سام إلى تقويمي غدًا في الساعة 13:00", "غداء مع سام", "أكمل شراء الحليب", "شراء الحليب"),
            listOf("hi", "मेरे कैलेंडर में कल दोपहर 1 बजे सैम के साथ लंच जोड़ें", "सैम के साथ लंच", "दूध खरीदें पूरा करें", "दूध खरीदें"),
        )) {
            val event = (read(code, text) as? CommandReading.Understood)?.change
            assertEquals(text, WriteCommand.AddEvent(title, now.plusDays(1).withHour(13).withMinute(0), 60, null), event?.resolve(now, DayOfWeek.MONDAY))
            assertEquals(tick, CommandReading.Understood(AskCommand(WriteCommand.Kind.TICK, open)), read(code, tick))
        }
    }

    @Test fun incompleteAndConditionalCommandsChangeNothing() {
        val rows = vectors("unread")
        assertEquals(15, rows.size)
        assertEquals(emptyList<String>(), rows.mapNotNull { (code, text) -> "$text → ${read(code, text)}".takeIf { read(code, text) != CommandReading.Unclear(WriteCommand.Kind.REMINDER) } })
    }

    @Test fun recallIsNotACommand() {
        val rows = vectors("recall")
        assertEquals(13, rows.size)
        for ((code, text) in rows) assertEquals(text, CommandReading.None, read(code, text))
    }

    @Test fun aClaimIsNeverAReceipt() {
        fun shown(text: String, code: String, hasRead: Boolean = false): String {
            val filter = ClaimScreen("No change.", AskLanguage.of(code), hasRead)
            return text.map { filter.feed(it.toString()) }.joinToString("") + filter.finish()
        }
        assertEquals(8, vectors("claims").size)
        for ((code, text) in vectors("claims")) {
            assertEquals(text, "No change. OK 123!", shown("$text OK 123!", code))
            assertEquals("No change.", shown("I've added a reminder for tomorrow.", code))
        }
        assertEquals(4, vectors("ordinary").size)
        for ((code, text) in vectors("ordinary")) assertEquals(text, shown(text, code))
        val fact = "Für morgen ist kein Termin eingetragen."
        assertEquals(fact, shown(fact, "de", true))
        assertEquals("No change.", shown(fact, "de"))
        assertTrue(shown("Ich habe den Termin für dich eingetragen.", "de", true) == "No change.")
    }
}
