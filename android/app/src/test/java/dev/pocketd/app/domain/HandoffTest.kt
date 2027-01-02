package dev.pocketd.app.domain

import dev.pocketd.app.domain.chat.Conversation
import dev.pocketd.app.domain.chat.Entry
import dev.pocketd.app.domain.chat.Suggestion
import dev.pocketd.app.domain.chat.Topic
import dev.pocketd.app.domain.chat.VoiceTurn
import dev.pocketd.app.domain.chat.VoiceTurn.Destination
import dev.pocketd.app.domain.day.AnswerCard
import dev.pocketd.app.domain.day.HealthFocus
import dev.pocketd.app.domain.day.Questions
import dev.pocketd.app.domain.day.Read
import dev.pocketd.app.domain.day.WriteCommand
import dev.pocketd.app.domain.pro.ProAccess
import dev.pocketd.app.domain.server.PairingSession
import org.junit.Assert.*
import org.junit.Test
import java.util.Locale

class HandoffTest {
    private val ready = Destination("chosen", "chosen", 8)
    private val chat = Conversation()

    @Test fun onlyOneFinalSendsAndHypothesesReplaceOneAnother() {
        val turn = VoiceTurn(chat, ready)
        assertEquals(VoiceTurn.Edit("How did", false), turn.hear("How did", false, chat, ready, false))
        assertEquals(VoiceTurn.Edit("How did I sleep?", true), turn.hear("How did I sleep?", true, chat.copy(draft = "How did"), ready, false))
        assertNull(turn.hear("another", true, chat, ready, false))
    }

    @Test fun aDifferentBrainOrAnUnavailableOneOnlyGetsADraft() {
        for (d in listOf(ready.copy(resident = null), ready.copy(selected = "other"), ready.copy(revision = 9), Destination(null, null, 8))) {
            assertFalse(VoiceTurn(chat, ready).hear("Hello", true, chat, d, false)!!.send)
            assertFalse(VoiceTurn(chat, d).hear("Hello", true, chat, ready, false)!!.send)
        }
        assertFalse(VoiceTurn(chat, ready).hear("Hello", true, chat, ready, true)!!.send)
        assertNull(VoiceTurn(chat, ready).hear("Hello", true, Conversation(), ready, false))
    }

    @Test fun photosAndTextWaitForExplicitSend() {
        assertEquals(VoiceTurn.Edit("A new word", false), VoiceTurn(chat.copy(draft = "A new "), ready).hear("word", true, chat, ready, false))
        val photos = chat.copy(draftImages = listOf("photo.jpg"))
        assertFalse(VoiceTurn(photos, ready).hear("describe", true, photos, ready, false)!!.send)
        assertFalse(VoiceTurn(chat, ready).hear("describe", true, photos, ready, false)!!.send)
    }

    @Test fun aReminderIsMatchedAsAWholeAndOnlyTodaysPastTimeMoves() {
        assertNotEquals(WriteCommand.titleKey("Learn C#"), WriteCommand.titleKey("Learn C++"))
        assertNotEquals(WriteCommand.titleKey("Buy bread"), WriteCommand.titleKey("bread"))
        assertEquals(WriteCommand.titleKey("Neil’s lunch"), WriteCommand.titleKey("NEIL'S   Lunch!"))
        val now = java.time.LocalDateTime.of(2026, 12, 25, 10, 30)
        val early = WriteCommand.AddReminder("Wake", now.minusHours(1), true, null)
        assertEquals(now.plusDays(1).minusHours(1), early.dueForSave(now))
        assertEquals(early.at, early.copy(hasTime = false).dueForSave(now))
        assertEquals(now.minusDays(1), early.copy(at = now.minusDays(1)).dueForSave(now))
    }

    @Test fun invocationAndMainAreDistinctEvenForIdenticalWords() {
        val main = chat.copy(draft = "hi")
        val first = Entry.Shortcut("one").destination(main, listOf(main), main.id, true, 100).copy(draft = "hi")
        val second = Entry.Shortcut("two").destination(first, listOf(main, first), main.id, true, 101)
        assertEquals(Topic.SHORTCUT, first.topic); assertEquals("two", second.id); assertTrue(second.isEmpty)
        assertEquals(main, Entry.Main.destination(first, listOf(main), main.id, false, 102))
        assertEquals(first, Entry.Shortcut("one").destination(second, listOf(first), main.id, true, 103))
        assertTrue(Entry.Main.leadsTo(first, first.id)); assertFalse(Entry.Shortcut("one").leadsTo(first, first.id))
    }

    @Test fun theSetupOfferRequiresAFreeVerifiedIdleFirstRun() {
        assertTrue(ProAccess.offerOnOpen(false, false, false, false, false, false))
        for (i in 0..4) assertFalse(ProAccess.offerOnOpen(i == 0, i == 1, i == 2, false, i == 3, i == 4))
        for (unknownOrOwned in listOf(null, true)) assertFalse(ProAccess.offerOnOpen(false, false, false, unknownOrOwned, false, false))
    }

    @Test fun thePairingCodeIsAlwaysAsciiIncludingArabicPhones() {
        val was = Locale.getDefault()
        try {
            Locale.setDefault(Locale.forLanguageTag("ar-EG"))
            val pairing = PairingSession()
            repeat(10) { assertTrue(pairing.open().matches(Regex("[0-9]{6}"))) }
        } finally { Locale.setDefault(was) }
    }

    @Test fun offeredQuestionsAlwaysResolveByIdAndAddedHealthReadingsStaySeparate() {
        for (s in Suggestion.entries.filter { it.sends }) assertEquals(s.source, Questions.direct(s.prompt)?.source)
        for ((text, metric) in listOf("What's my resting heart rate?" to HealthFocus.RESTING_HEART, "What's my weight?" to HealthFocus.WEIGHT, "Show my recent workouts" to HealthFocus.WORKOUTS, "My distance today" to HealthFocus.DISTANCE)) {
            assertEquals(Read.Health(metric), Questions.direct(text))
        }
        assertFalse(AnswerCard.Measurement(HealthFocus.WEIGHT, emptyList()).reportsSomething)
    }
}
