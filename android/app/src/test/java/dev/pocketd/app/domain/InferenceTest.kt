package dev.pocketd.app.domain

import dev.pocketd.app.domain.inference.ChatMessage
import dev.pocketd.app.domain.inference.ContextGuard
import dev.pocketd.app.domain.inference.GenerationOptions
import dev.pocketd.app.domain.inference.InferenceException
import dev.pocketd.app.domain.inference.ReasoningFilter
import dev.pocketd.app.domain.inference.Role
import dev.pocketd.app.domain.inference.SamplingParameters
import dev.pocketd.app.domain.inference.StopScreen
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class SamplingTest {
    private val defaults = SamplingParameters()

    @Test fun aFieldLeftOutKeepsTheServersSetting() {
        assertEquals(defaults, defaults.overriding(GenerationOptions()))
        assertEquals(defaults.copy(temperature = 0.0, topK = 5), defaults.overriding(GenerationOptions(temperature = 0.0, topK = 5)))
    }

    @Test fun nonsenseFromASocketIsHeldToWhatTheEngineAccepts() {
        val read = defaults.overriding(GenerationOptions(temperature = Double.NaN, topP = 7.0, topK = -4, repeatPenalty = -1.0, presencePenalty = 9.0, frequencyPenalty = Double.NEGATIVE_INFINITY))
        assertEquals(defaults.temperature, read.temperature, 0.0); assertEquals(1.0, read.topP, 0.0); assertEquals(0, read.topK); assertEquals(0.0, read.repeatPenalty, 0.0); assertEquals(2.0, read.presencePenalty, 0.0); assertEquals(0.0, read.frequencyPenalty, 0.0)
    }
}

class ContextGuardTest {
    /** Three bytes make a token, and every message costs four more. */
    private fun turn(tag: String, tokens: Int, role: Role = Role.USER) = ChatMessage(role, tag + "x".repeat(tokens * 3 - tag.length))
    private fun tags(messages: List<ChatMessage>) = messages.map { it.content.take(2) }

    @Test fun aConversationThatFitsIsLeftAlone() {
        val messages = listOf(ChatMessage.system("S"), ChatMessage.user("hello"))
        assertTrue(ContextGuard(4096).trimmed(messages) === messages)
    }

    @Test fun theOldestWholeTurnsGoAndTheQuestionStays() {
        val messages = listOf(turn("SY", 10, Role.SYSTEM), turn("U1", 100), turn("A1", 100, Role.ASSISTANT), turn("U2", 50), turn("A2", 50, Role.ASSISTANT), turn("QQ", 20))
        val guard = ContextGuard(256, reserved = 64)
        val kept = guard.trimmed(messages)
        assertEquals(listOf("SY", "U2", "A2", "QQ"), tags(kept))
        assertTrue(guard.fits(kept))
    }

    @Test fun aTurnThatDoesNotFitLeavesNoHoleBehindIt() {
        val messages = listOf(turn("OL", 5), turn("BI", 300), turn("NE", 5), turn("QQ", 5))
        assertEquals(listOf("NE", "QQ"), tags(ContextGuard(128, reserved = 32).trimmed(messages)))
    }

    @Test fun aQuestionTooLongToReadSaysSo() {
        assertThrows(InferenceException.ContextExhausted::class.java) { ContextGuard(128).trimmed(listOf(turn("QQ", 500))) }
        assertThrows(InferenceException.ContextExhausted::class.java) { ContextGuard(128).check(listOf(turn("QQ", 500))) }
    }

    @Test fun aJapaneseCharacterCountsAsAWholeToken() { assertEquals(4, ContextGuard.estimate("買牛奶。")); assertEquals(0, ContextGuard.estimate("")) }

    @Test fun roomForTheReplyIsWhatWasAskedUpToAQuarter() {
        assertEquals(160, ContextGuard.replyReserve(4096, 160)); assertEquals(1024, ContextGuard.replyReserve(4096, 4096)); assertEquals(512, ContextGuard.replyReserve(4096, null)); assertEquals(64, ContextGuard.replyReserve(4096, 8)); assertEquals(32, ContextGuard.replyReserve(128, null))
    }
}

class FilterTest {
    private fun stop(stops: List<String>, vararg chunks: String): Pair<String, Boolean> { val screen = StopScreen(stops); val text = chunks.joinToString("") { screen.feed(it) } + screen.finish(); return text to screen.stopped }

    @Test fun anAnswerEndsAtAStopSequenceHoweverItIsCutUp() {
        assertEquals("one two " to true, stop(listOf("END"), "one ", "two E", "N", "D three"))
        assertEquals("one two EN" to false, stop(listOf("END"), "one ", "two E", "N"))
        assertEquals("a" to true, stop(listOf("yy", "x"), "ax", "yy"))
        assertEquals("plain" to false, stop(listOf(""), "pla", "in"))
    }

    @Test fun workingBetweenTagsIsNeverShown() {
        assertEquals("Paris.", ReasoningFilter.strip("<think>\nFrance… capital…\n</think>\n\nParis."))
        val filter = ReasoningFilter()
        assertEquals("Yes.", listOf("<thi", "nk>hm", "m</th", "ink>\n", "Ye", "s.").joinToString("") { filter.feed(it) } + filter.finish())
        assertEquals("an answer that ran out while thinking has no answer in it", "", ReasoningFilter.strip("<think>still going"))
        assertEquals("a < b and b > c", ReasoningFilter.strip("a < b and b > c"))
        assertFalse("<channel|>" in ReasoningFilter.strip("<|channel>thought<channel|>Hello"))
    }
}
