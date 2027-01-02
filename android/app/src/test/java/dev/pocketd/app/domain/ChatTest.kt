package dev.pocketd.app.domain

import dev.pocketd.app.domain.brain.BrainStatus
import dev.pocketd.app.domain.brain.LoadFailure
import dev.pocketd.app.domain.chat.AnswerTracker
import dev.pocketd.app.domain.chat.EndReason
import dev.pocketd.app.domain.chat.AskNotice
import dev.pocketd.app.domain.chat.ChatPrompt
import dev.pocketd.app.domain.chat.ClaimScreen
import dev.pocketd.app.domain.chat.Conversation
import dev.pocketd.app.domain.chat.Entry
import dev.pocketd.app.domain.chat.Markdown
import dev.pocketd.app.domain.chat.Markdown.Block
import dev.pocketd.app.domain.chat.Markdown.Span
import dev.pocketd.app.domain.chat.ReplyFailure
import dev.pocketd.app.domain.chat.Source
import dev.pocketd.app.domain.chat.Suggestion
import dev.pocketd.app.domain.chat.Topic
import dev.pocketd.app.domain.chat.Turn
import dev.pocketd.app.domain.day.Access
import dev.pocketd.app.domain.day.AnswerCard
import dev.pocketd.app.domain.day.CalendarRange
import dev.pocketd.app.domain.day.Snapshot
import dev.pocketd.app.domain.inference.Role
import dev.pocketd.app.domain.server.WireJson
import kotlinx.serialization.encodeToString
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ConversationTest {
    @Test fun anUntitledOneIsKnownByTheFirstThingSaid() {
        assertEquals("Plan my week", Conversation(turns = listOf(Turn(true, "Plan my\nweek"))).listTitle)
        assertEquals("Holiday", Conversation(title = "Holiday", turns = listOf(Turn(true, "Plan my week"))).listTitle)
        assertEquals("unsent", Conversation(draft = "unsent").listTitle); assertNull(Conversation().listTitle)
        assertEquals(49, Conversation(draft = "x".repeat(200)).listTitle!!.length)
    }

    @Test fun aTurnAndItsCardsSurviveBeingWrittenDown() {
        val turn = Turn(false, "3 events today.", cards = listOf(AnswerCard.Events(CalendarRange.TODAY, Demo.snapshot.events), AnswerCard.Reminders(dev.pocketd.app.domain.day.ReminderFilter.OVERDUE, Demo.snapshot.due), AnswerCard.Sleep(396, 425, listOf(AnswerCard.Day(1, null))),
            AnswerCard.Change(AnswerCard.Kind.EVENT_ADDED, "5", "Lunch", 7, true, 60, null, 9)), at = 3, liked = false, sentAs = "Facts")
        assertEquals(listOf(turn), WireJson.decodeFromString<List<Turn>>(WireJson.encodeToString(listOf(turn))))
        assertEquals("a file from an older build", listOf(Turn(true, "hello")), WireJson.decodeFromString<List<Turn>>("""[{"fromUser":true,"text":"hello","somethingNew":1}]"""))
    }

    @Test fun aChangeCanBeTakenBackForFiveMinutes() {
        val change = AnswerCard.Change(AnswerCard.Kind.REMINDER_ADDED, "1", "Call", madeAt = 1000)
        assertTrue(change.canUndo(1000 + 299_999)); assertFalse(change.canUndo(1000 + 300_000)); assertFalse(change.copy(undone = true).canUndo(1000))
    }
}

/** Each way into the conversation opens the right one, and none of them walks over something half written. */
class EntryTest {
    private val now = 10_000_000L
    private val main = Conversation("main", updatedAt = now, turns = listOf(Turn(true, "hi")))
    private val sleep = Conversation("sleep", topic = Topic.SLEEP, updatedAt = now - 60_000, turns = listOf(Turn(true, "how did I sleep")))

    @Test fun theMainDoorOpensTheOneSomebodyChose() {
        assertEquals("main", Entry.Main.destination(sleep, listOf(main, sleep), "main", false, now).id)
        assertEquals("main", Entry.Main.destination(main, listOf(main), "main", true, now).id)
        assertNull("no page's own chat is ever taken for it", Entry.Main.destination(sleep, listOf(sleep), null, false, now).topic)
        assertNotEquals("one that has been deleted isn't brought back", "gone", Entry.Main.destination(main, listOf(main), "gone", false, now).id)
    }

    @Test fun aPagePicksUpItsOwnForHalfAnHour() {
        fun open(age: Long, question: Boolean = true) = Entry.Page(Topic.SLEEP).destination(main, listOf(main, sleep.copy(updatedAt = now - age)), "main", question, now)
        assertEquals("sleep", open(1_800_000).id)
        open(1_800_001).let { assertNotEquals("sleep", it.id); assertEquals(Topic.SLEEP, it.topic); assertTrue(it.isEmpty) }
    }

    @Test fun aQuestionNeverLandsOnADraft() {
        val drafted = sleep.copy(draft = "UNSENT"); val draftedMain = main.copy(draft = "UNSENT")
        assertNotEquals("sleep", Entry.Page(Topic.SLEEP).destination(main, listOf(main, drafted), "main", true, now).id)
        assertEquals("opened to carry on, the words are still there", "UNSENT", Entry.Page(Topic.SLEEP).destination(main, listOf(main, drafted.copy(updatedAt = 0)), "main", false, now).draft)
        assertTrue(Entry.Main.destination(draftedMain, listOf(draftedMain), "main", true, now).isEmpty)
        assertEquals("UNSENT", Entry.Main.destination(draftedMain, listOf(draftedMain), "main", false, now).draft)
    }

    @Test fun twoRoutinesDoNotShareAChat() { assertNotEquals(Topic.routine("a"), Topic.routine("b")) }
}

class NoticeTest {
    private fun decide(brain: BrainStatus = BrainStatus.Ready, failure: ReplyFailure? = null, offer: Source? = null, cannot: Source? = null, waiting: Boolean = false, dismissed: Set<String> = emptySet(), ring: Boolean = false) = AskNotice.decide(brain, failure, offer, cannot, waiting, dismissed, ring)

    @Test fun oneThingIsSaidAtATimeAndTheNewestFirst() {
        assertEquals(AskNotice.Failed(ReplyFailure.OTHER), decide(BrainStatus.None(false), ReplyFailure.OTHER, Source.CALENDAR, Source.HEALTH))
        assertEquals(AskNotice.CannotRead(Source.HEALTH), decide(offer = Source.CALENDAR, cannot = Source.HEALTH)); assertEquals(AskNotice.Offer(Source.CALENDAR), decide(BrainStatus.None(false), offer = Source.CALENDAR)); assertEquals(AskNotice.Notifications, decide(ring = true)); assertNull(decide())
    }

    @Test fun aBrainAlreadyOnThePhoneIsNotWorthAWordUntilAQuestionWaitsForIt() {
        assertNull(decide(BrainStatus.None(true))); assertEquals(AskNotice.GettingReady(null, true), decide(BrainStatus.None(true), waiting = true)); assertNull(decide(BrainStatus.Loading)); assertEquals(AskNotice.GettingReady(null, true), decide(BrainStatus.Loading, waiting = true))
        assertEquals(AskNotice.ChooseBrain(false), decide(BrainStatus.None(false))); assertEquals(AskNotice.GettingReady(4, false), decide(BrainStatus.Arriving(0.5, 4))); assertEquals(AskNotice.BrainFailed(true), decide(BrainStatus.Failed(LoadFailure.OTHER), waiting = true))
    }

    @Test fun chatOnlyIsSaidOnce() { assertEquals(AskNotice.ChatOnly, decide(BrainStatus.CannotReadYourDay)); assertNull(decide(BrainStatus.CannotReadYourDay, dismissed = setOf(AskNotice.CHAT_ONLY_KEY))) }

    @Test fun aNewChatIsTheWayOutOfExactlyOneFailure() { assertEquals(listOf(ReplyFailure.TOO_LONG), ReplyFailure.entries.filter { it.needsNewChat }) }
}

class SuggestionTest {
    @Test fun theOneUnderTheBriefFitsTheHour() {
        val clear = Demo.snapshot.copy(due = emptyList())
        assertEquals(Suggestion.TOMORROW, Suggestion.forToday(Demo.snapshot, Demo.clock(19))); assertEquals(Suggestion.OVERDUE, Suggestion.forToday(Demo.snapshot, Demo.clock(9))); assertEquals(Suggestion.TODAY, Suggestion.forToday(clear, Demo.clock(9)))
        assertEquals(Suggestion.REMIND_ME, Suggestion.forToday(clear, Demo.clock(14))); assertEquals(Suggestion.REMIND_ME, Suggestion.forToday(Snapshot(calendar = Access.OFF), Demo.clock(19)))
    }

    @Test fun whatToAskNextIsNeverWhatWasJustAsked() {
        val today = listOf(AnswerCard.Events(CalendarRange.TODAY, emptyList()))
        assertEquals(Suggestion.TOMORROW, Suggestion.after(today, Suggestion.TODAY, Demo.clock(9))); assertEquals(Suggestion.THIS_WEEK, Suggestion.after(today, Suggestion.TOMORROW, Demo.clock(9)))
        val made = listOf(AnswerCard.Change(AnswerCard.Kind.REMINDER_ADDED, "1", "Call", Demo.at(9, day = 22), madeAt = 0))
        assertEquals("the day it was just put on", Suggestion.DUE_TOMORROW, Suggestion.after(made, null, Demo.clock(9))); assertNull(Suggestion.after(emptyList(), null, Demo.clock(9)))
    }
}

class AnswerTrackerTest {
    @Test fun itKeepsTimesAndSizesAndNeverTheWords() {
        var now = 0L
        val tracker = AnswerTracker("gemma-4-e2b") { now }
        tracker.read(Source.CALENDAR); now = 400; tracker.words("\n "); now = 900; tracker.words("Your secret surprise party is at 8."); now = 2000
        val report = tracker.succeeded()
        assertEquals("the wait ends at a word, not at a blank line", 900L, report.firstWordMillis); assertEquals(2000L, report.totalMillis); assertEquals("chars_1_99", report.length); assertEquals("calendar", report.tool)
        assertFalse(report.properties.values.any { "party" in it.toString() })
        tracker.read(Source.HEALTH); assertEquals("several", tracker.stopped(EndReason.STOP_BUTTON).tool)
        assertEquals("stop_button", tracker.stopped(EndReason.STOP_BUTTON).reason)
        val empty = AnswerTracker("x") { 5 }.failed(EndReason.NO_WORDS)
        assertEquals("no_words", empty.reason)
        assertFalse("no word is not a fast word", "first_word_ms" in empty.properties)
    }
}

/** From the iPhone's tests: a brain that says it has done something it can't do. */
class ClaimTest {
    private val said = "Pocketd didn’t change your calendar or reminders."
    private fun screened(text: String, size: Int = 3): String { val screen = ClaimScreen(said); return text.chunked(size).joinToString("") { screen.feed(it) } + screen.finish() }

    @Test fun aClaimToHaveChangedSomethingIsTakenOut() {
        for (claim in listOf("I've set a reminder for you.", "Sure! I've added the event to your calendar.", "Done. Your reminder has been set.", "I’ll remind you at 6 PM.", "I have scheduled a meeting with Sam for tomorrow.", "Okay, I just added milk to your reminders list.", "Reminder set: call the bank.", "Your appointment has been booked.", "Added lunch with Sam to your calendar.")) {
            assertTrue(claim, ClaimScreen.claimsChange(claim)); assertTrue("$claim became ${screened(claim)}", said in screened(claim)); assertEquals("however it is cut up", screened(claim), screened(claim, 1))
        }
    }

    @Test fun ordinaryAnswersGoStraightThrough() {
        for (text in listOf("You have a design review at 10:00 AM.", "I can't set reminders, but you can type “Remind me to…”.", "Your reminders are clear.", "I will add two and three: that makes five.", "Set the oven to 180 degrees.", "I set out early. The road was long.", "Added sugar is worth avoiding.", "To create a reminder app in Python, start with a class.", "I'll remind you that Paris is the capital of France.", "The event was wonderful.", "Yes", "Sure"))
            assertEquals(text, screened(text))
    }

    @Test fun onlyTheSentenceThatClaimsItGoesAndTheCorrectionIsSaidOnce() {
        assertEquals("Lunch is at 1. $said It lasts an hour.", screened("Lunch is at 1. I've added it to your calendar. It lasts an hour."))
        assertEquals("$said", screened("I've set a reminder. I've added an event.").trim())
    }

    @Test fun wordsAreHeldNoLongerThanTheyHaveToBe() { val screen = ClaimScreen(said); assertEquals("You have", screen.feed("You have")); assertEquals("", ClaimScreen(said).feed("I've a")) }
}

class MarkdownTest {
    private fun text(block: Block) = when (block) { is Block.Paragraph -> block.text; is Block.Heading -> block.text; is Block.Item -> block.text; is Block.Quote -> block.text; is Block.Code -> listOf(Span(block.text)) }.joinToString("") { it.text }

    @Test fun theShapesASmallBrainWrites() {
        val blocks = Markdown.blocks("## Plan\nFirst line\nsecond line\n\n1. **Run** early\n2) Eat\n- one\n  - two\n\n```kotlin\nval x = 1\n```\n> quoted\n---\nend")
        assertEquals(listOf("Plan", "First line\nsecond line", "Run early", "Eat", "one", "two", "val x = 1", "quoted", "end"), blocks.map(::text))
        assertEquals(listOf("1." to 0, "2." to 0, "•" to 0, "•" to 1), blocks.filterIsInstance<Block.Item>().map { it.marker to it.depth })
    }

    @Test fun emphasisAndCodeAndNothingThatOnlyLooksLikeThem() {
        assertEquals(listOf(Span("a "), Span("b", bold = true), Span(" "), Span("c", italic = true), Span(" "), Span("d", code = true)), Markdown.spans("a **b** *c* `d`"))
        assertEquals(listOf(Span("2 * 3 * 4 and snake_case_name")), Markdown.spans("2 * 3 * 4 and snake_case_name"))
        assertEquals("a brain's link is a guess, so nobody is sent there", listOf(Span("see "), Span("this")), Markdown.spans("see [this](https://example.com/x)"))
    }

    @Test fun anUnfinishedFenceIsStillCode() { assertEquals(Block.Code("half"), Markdown.blocks("```\nhalf").last()); assertTrue(Markdown.blocks("```").isEmpty()) }
    @Test fun aNotificationGetsTheWordsAndNoneOfTheMarks() { assertEquals("Plan\n• Run early", Markdown.plain("# Plan\n* **Run** early")) }
}

class PromptTest {
    @Test fun aConversationGoesBackExactlyAsTheBrainFirstSawIt() {
        val turns = listOf(Turn(true, "When am I free?", sentAs = "Facts… Question: When am I free?"), Turn(false, "After 5."), Turn(false, "  "), Turn(true, "Thanks"))
        val messages = ChatPrompt.messages("S", turns, { it.text }) { emptyList() }
        assertEquals(listOf(Role.SYSTEM to "S", Role.USER to "Facts… Question: When am I free?", Role.ASSISTANT to "After 5.", Role.USER to "Thanks"), messages.map { it.role to it.content })
    }

    @Test fun theInstructionsHoldTheDateAndNotTheTime() {
        val system = ChatPrompt.system("  Be brief. ", "Wednesday, 21 October 2026")
        assertTrue(system.startsWith("Be brief.\nToday is Wednesday, 21 October 2026.")); assertFalse(Regex("\\d:\\d\\d").containsMatchIn(system)); assertTrue("never say you have" in system)
        assertTrue(ChatPrompt.system(" ", "x").startsWith("Today is"))
    }
}
