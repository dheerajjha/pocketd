package dev.pocketd.app.domain.chat

import dev.pocketd.app.domain.language.AskLanguage

/**
 * Stops a brain saying it changed something. No brain here can: a reminder or an event is only ever made from the words
 * somebody typed, by the phone itself. A small one asked for a reminder in words the phone didn't recognise will still
 * say "Done, I've set it", and that is the sentence somebody relies on and misses a train by.
 *
 * A sentence that opens like such a claim is held until it ends. Everything else streams.
 */
class ClaimScreen(private val replacement: String, private val language: AskLanguage? = null, private val hasRead: Boolean = false) {
    private var held = ""
    private var state = State.START
    private var replaced = false

    private enum class State { START, ORDINARY, HOLDING }

    fun feed(text: String): String {
        val shown = StringBuilder()
        // In other languages the verb can come last. Keep incomplete sentences until they can be checked.
        if (language != null) {
            for (c in text) {
                held += c
                if (c in ENDS) shown.append(settle())
            }
            return shown.toString()
        }
        for (c in text) when (state) {
            State.ORDINARY -> { shown.append(c); if (c in ENDS) state = State.START }
            State.HOLDING -> { held += c; if (c in ENDS) { shown.append(settle()); state = State.START } }
            State.START -> {
                held += c
                val opening = opening(held)
                when {
                    opening.isEmpty() -> Unit
                    LEADS.any { opening.startsWith(it) } -> state = State.HOLDING
                    LEADS.any { it.startsWith(opening) } || ACKNOWLEDGMENTS.any { it.startsWith(opening) } -> Unit
                    else -> { shown.append(held); held = ""; state = if (c in ENDS) State.START else State.ORDINARY }
                }
            }
        }
        return shown.toString()
    }

    fun finish(): String = settle()

    private fun settle(): String {
        val text = held
        held = ""
        if (!claimsChange(text) && language?.claimsChange(text, hasRead) != true) return text
        val space = text.takeWhile { it.isWhitespace() }
        // Once is a correction. The same line after every sentence is a stuck record.
        return if (replaced) "" else { replaced = true; space + replacement + if (text.last() == '\n') "\n" else "" }
    }

    /** What the sentence says once "Sure!" and the like are out of the way. */
    private fun opening(text: String): String {
        var rest = fold(text).trimStart()
        while (true) {
            val ack = ACKNOWLEDGMENTS.firstOrNull { rest.startsWith(it) && rest.getOrNull(it.length)?.let { next -> next in ",.!: " } == true } ?: return rest
            rest = rest.drop(ack.length).trimStart(',', '.', '!', ':', ' ')
            if (rest.isEmpty()) return ""
        }
    }

    companion object {
        private const val ENDS = ".!?\n。！？؟।"
        private val ACKNOWLEDGMENTS = listOf("sure", "okay", "ok", "yes", "done", "all set", "of course", "certainly", "got it")
        private val VERBS = listOf("add", "set", "schedule", "book", "create", "save", "mark", "tick", "complete", "put", "remind")
        private val LEADS = listOf("i ", "i've ", "i have ", "i'm ", "i am ", "i'll ", "i will ", "i'm going to ", "i am going to ", "i've just ", "i have just ", "i just ").flatMap { lead -> VERBS.map { lead + it } } +
            listOf("reminder ", "event ", "calendar event ", "your reminder ", "your event ", "your appointment ", "the reminder ", "the event ") +
            listOf("added", "created", "scheduled", "booked", "saved", "marked", "ticked", "completed", "reminder set")

        private fun fold(text: String) = text.lowercase().replace('’', '\'')

        private const val FINISHED = "(?:added|created|scheduled|booked|saved|marked|completed|ticked off)"
        private const val PERSONAL = "i(?:'ve| have|'m| am|'ll| will)?\\s+(?:(?:going to|just)\\s+)?(?:add|create|set(?: up)?|schedule|book|save|mark|complete|tick off|put|creating|adding|setting|scheduling|booking|saving|completing|ticking off|$FINISHED)"
        private const val OBJECT = "(?:(?:a|an|your|the|that|this|new|you|up)\\s+)*(?:reminder|event|appointment|meeting)\\b(?![\\s-]+(?:app|example|template|handler|class|listener|type|system)\\b)"
        private val CLAIMS = listOf(
            "(?:i'll|i will)\\s+remind you\\b(?!\\s+(?:that|of|how|why|what)\\b)",
            "(?:(?:your |the )?(?:calendar event|reminder|event|appointment)\\s+(?:(?:is|was|has been|has just been)\\s+)?(?:set|created|added|scheduled|booked|saved|completed)\\b)",
            "(?:$PERSONAL|$FINISHED)\\s+$OBJECT",
            "(?:$PERSONAL|$FINISHED)\\s+[^.!?\\n]{1,180}\\s+(?:to|in|on) your (?:calendar|reminders(?: list)?)\\b",
        ).map { Regex("(?:^|[.!?\\n]\\s*)\\s*(?:(?:sure|okay|ok|yes|done|all set|of course|certainly|got it)[!,.:\\s]+)*$it") }

        fun claimsChange(answer: String): Boolean = fold(answer).let { text -> CLAIMS.any { it.containsMatchIn(text) } }
    }
}
