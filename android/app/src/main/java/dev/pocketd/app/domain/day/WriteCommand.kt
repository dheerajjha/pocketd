package dev.pocketd.app.domain.day

import java.time.DayOfWeek
import java.time.LocalDateTime

/**
 * A direct instruction to change something, read from the words the person typed and from nothing else. No brain is
 * asked: one that misheard could file a reminder nobody wanted. What isn't clearly an instruction is conversation.
 */
sealed interface WriteCommand {
    data class AddReminder(val title: String, val at: LocalDateTime?, val hasTime: Boolean, val repeat: Repeat?) : WriteCommand {
        /** A time that has passed today cannot ring, whereas an all-day reminder is still due today. */
        fun dueForSave(now: LocalDateTime): LocalDateTime? = if (at != null && hasTime && at < now && at.toLocalDate() == now.toLocalDate()) at.plusDays(1) else at
    }
    data class AddEvent(val title: String, val start: LocalDateTime, val minutes: Int, val repeat: Repeat?) : WriteCommand
    data class TickOff(val title: String) : WriteCommand
    /** It is an instruction, and part of it couldn't be read. Nothing is saved, and the reply says how to put it. */
    data class Unclear(val kind: Kind, val why: Why) : WriteCommand

    enum class Kind { REMINDER, EVENT, TICK }
    enum class Why { NO_TIME, UNREADABLE_TIME }

    companion object {
        /** What every calendar gives an event nobody gave a length. */
        const val DEFAULT_MINUTES = 60

        fun usableTitle(title: String): Boolean = title.length <= 1000 &&
            (title.codePointCount(0, title.length) >= 2 || title.isNotEmpty() && Character.isIdeographic(title.codePointAt(0))) &&
            title.lowercase() !in setOf("null", "none", "nil", "undefined", "n/a", "todo", "string")

        /** Dictated punctuation at the end is incidental; punctuation inside a name can distinguish C++ from C#. */
        fun titleKey(text: String): String {
            val name = java.text.Normalizer.normalize(text, java.text.Normalizer.Form.NFC).lowercase().replace('’', '\'').trim().replace(Regex("[\\s\\p{Z}]+"), " ")
            return name.trimEnd('.', '!', '?').trimEnd().ifBlank { name }
        }

        private fun rx(pattern: String) = Regex(pattern, RegexOption.IGNORE_CASE)
        private const val QUOTED = "\"[^\"\\n]+\"|“[^”\\n]+”|‘[^'’\\n]+[’']"
        // A condition, a second sentence, a question about how, or a "don't" is not one plain instruction.
        private val disqualified = rx("[;!?]|\\.(?:\\s|$)|\\b(?:if|unless|instead|pretend|hypothetically|but|actually|don't|not|never|no longer|rather than|only when|just kidding|(?:as|in) an example|for example|just explain|how (?:do|would|can|should) (?:i|we)|without (?:saving|creating|adding|setting|making|marking)|and then|and (?:create|schedule|remind|tick|mark))\\b")
        private val artifact = rx("^(?:app|application|system|template|example|handler|listener|script|api|function|schema|tutorial|bot)\\b")
        private val diaryNoun = rx("^(?:a |an |the )?(?:\\d+[ -](?:minute|hour)[ -])?(?:lunch|dinner|breakfast|brunch|meeting|call|workout|appointment|class|practice|session|standup|review|interview)\\b")
        private val timeLeftInTitle = rx("\\b(?:today|tomorrow|tonight|every|daily|weekly|monday|tuesday|wednesday|thursday|friday|saturday|sunday|next week|at \\d+|(?:before|after) (?:lunch|dinner|breakfast)|in (?:\\d+|an?|one|two) (?:minutes?|hours?|days?))\\b|\\b\\d{1,2}(?::\\d{2}|am|pm)\\b")

        fun parse(submitted: String, now: LocalDateTime, weekStart: DayOfWeek = DayOfWeek.MONDAY): WriteCommand? {
            var s = submitted.replace('\u2019', '\'').replace(Regex("\\b([aApP])\\.[mM]\\."), "$1m").replace(Regex("[\\t\\p{Zs}]+"), " ").trim().trimEnd('.', '!', '?').trim()
            if (s.isEmpty() || s.length > 1024 || '\n' in s) return null
            // A quoted name may hold any of those words, and "remind me not to call" is still an instruction.
            val directive = s.replace(Regex(QUOTED), "title").replace(rx("remind me not to "), "remind me to ")
            if (disqualified.containsMatchIn(directive)) return null

            fun strip(pattern: String): Boolean { val m = rx("^(?:$pattern)(?:\\s+|$)").find(s) ?: return false; s = s.substring(m.range.last + 1); return true }
            strip("please|kindly")
            strip("(?:can|could|would|will) you|i would like you to|i'd like you to|i want you to")
            strip("please|kindly")
            s = s.replace(rx(",?\\s+(?:please|thanks|thank you)$"), "")

            if (strip("remind me")) return reminder(task(s, now, weekStart) ?: return null, now, weekStart)
            if (strip("tick off|check off|mark off|complete (?:the |my )?(?:reminder|task)(?: called| named)?")) { strip("(?:the |my )?(?:reminder|task)(?: called| named)?"); return tick(s) }
            if (strip("mark")) {
                val done = rx("\\s+(?:as\\s+)?(?:done|complete|completed)$").find(s) ?: return null
                s = s.substring(0, done.range.first)
                strip("(?:the |my )?(?:reminder|task)(?: called| named)?")
                return tick(s)
            }
            val schedules = rx("^(?:schedule|book)\\s").containsMatchIn(s)
            if (!strip("add|create|put|set up|set|schedule|book")) return null
            if (strip("(?:me )?(?:(?:a|an|the|my|new) )*(?:reminder|to-do|todo|task)(?: called| named)?")) return if (artifact.containsMatchIn(s)) null else reminder(s, now, weekStart)
            rx("\\s+(?:to|on|in|into) (?:my |the )?(?:reminders(?: list)?|shopping list|grocery list|to-do list|task list)\\b").find(s)?.let { list -> return reminder(s.removeRange(list.range).trim(), now, weekStart) }
            if (strip("(?:(?:a|an|the|my|new) )*(?:calendar event|event|appointment)(?: called| named)?")) return if (artifact.containsMatchIn(s)) null else event(s, now, weekStart)
            rx("\\s+(?:to|on|in|into) (?:my |the )?calendar\\b").find(s)?.let { list -> return event(s.removeRange(list.range).trim(), now, weekStart) }
            // "Add two numbers" and "book a flight" are not diary entries.
            return if (diaryNoun.containsMatchIn(s) || schedules && s.startsWith("time for ", ignoreCase = true)) event(s, now, weekStart) else null
        }

        /** "Remind me" can also mean "tell me again", so it needs a task after it and not a question. */
        private fun task(rest: String, now: LocalDateTime, weekStart: DayOfWeek): String? {
            val text = rest.replace(rx("^again "), "")
            if (rx("^(?:not )?to\\s+(?!(?:whom|which|what|whose)\\b)\\S").containsMatchIn(text)) return text
            val link = rx("\\s+(?:to|about)\\s+\\S").find(text) ?: return null
            return text.takeIf { moment(text.substring(0, link.range.first), now, weekStart) != null }
        }

        private fun moment(phrase: String, now: LocalDateTime, weekStart: DayOfWeek): MomentPhrase.Reading? =
            MomentPhrase.resolve(phrase.replace(rx("^(?:for|due|starting)\\s+"), ""), now, weekStart).takeIf { it is MomentPhrase.Reading.Moment || it is MomentPhrase.Reading.Repeating }

        /** The title and the time in either order: "buy milk at 6pm" or "at 6pm to buy milk". */
        private fun split(text: String, now: LocalDateTime, weekStart: DayOfWeek): Pair<String, MomentPhrase.Reading?> {
            Regex(QUOTED).find(text)?.let { quote ->
                val rest = text.removeRange(quote.range).trim().replace(rx("^(?:to|for|about)\\s+|\\s+(?:to|for|about)$"), "")
                return quote.value.trim('"', '“', '”', '‘', '’', '\'') to (if (rest.isEmpty()) null else moment(rest, now, weekStart) ?: MomentPhrase.Reading.Unresolved)
            }
            for (link in rx("\\s+(?:to|about)\\s+").findAll(text)) moment(text.substring(0, link.range.first), now, weekStart)?.let { return text.substring(link.range.last + 1) to it }
            val body = text.replace(rx("^(?:for me to|to|for|about)\\s+"), "")
            // The longest ending that reads as a time, so "tomorrow at 9" isn't taken for "9".
            for (space in Regex(" ").findAll(body)) moment(body.substring(space.range.last + 1), now, weekStart)?.let { return body.substring(0, space.range.first).trim().trimEnd(',') to it }
            return body to null
        }

        private fun titled(text: String) = text.trim().let { if (it.firstOrNull() in setOf('"', '“', '‘', '\'')) it.trim('"', '“', '”', '‘', '’', '\'') else it }.trim().replaceFirstChar { it.uppercase() }

        private fun reminder(text: String, now: LocalDateTime, weekStart: DayOfWeek): WriteCommand? {
            val clean = text.replace(rx("\\s+(?:without a due date|with no due date)$"), "")
            val (title, reading) = split(clean, now, weekStart)
            if (!usableTitle(title)) return null
            if (reading == MomentPhrase.Reading.Unresolved || !quoted(clean, title) && timeLeftInTitle.containsMatchIn(title)) return Unclear(Kind.REMINDER, Why.UNREADABLE_TIME)
            return when (reading) {
                is MomentPhrase.Reading.Moment -> AddReminder(titled(title), reading.at, reading.hasTime, null)
                is MomentPhrase.Reading.Repeating -> AddReminder(titled(title), reading.first, reading.hasTime, reading.every)
                else -> AddReminder(titled(title), null, false, null)
            }
        }

        private fun event(text: String, now: LocalDateTime, weekStart: DayOfWeek): WriteCommand? {
            val (body, minutes) = length(text)
            val (title, reading) = split(body, now, weekStart)
            if (!usableTitle(title)) return null
            val unread = reading == MomentPhrase.Reading.Unresolved || !quoted(body, title) && timeLeftInTitle.containsMatchIn(title)
            if (unread) return Unclear(Kind.EVENT, Why.UNREADABLE_TIME)
            val name = titled(title.replace(rx("^(?:a|an)\\s+"), ""))
            return when {
                reading is MomentPhrase.Reading.Moment && reading.hasTime -> AddEvent(name, reading.at, minutes ?: DEFAULT_MINUTES, null)
                reading is MomentPhrase.Reading.Repeating && reading.hasTime -> AddEvent(name, reading.first, minutes ?: DEFAULT_MINUTES, reading.every)
                else -> Unclear(Kind.EVENT, Why.NO_TIME)
            }
        }

        private fun quoted(text: String, title: String) = Regex("[\"“‘]" + Regex.escape(title) + "[\"”’]").containsMatchIn(text)
        private fun tick(text: String) = titled(text).takeIf(::usableTitle)?.let { TickOff(it) }

        private val numbers = listOf("one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten").withIndex().associate { (i, w) -> w to i + 1 }
        private val lengthPhrase = rx("(?:^|\\s)(?:for\\s+)?(?:(half an hour)|(?:(an?|\\d{1,3}|${numbers.keys.joinToString("|")})[ -]?(minutes?|mins?|hours?|hrs?)))(?:\\s+long)?(?=\\s|$)")

        /** "for 90 minutes" and "a 90-minute workout" both. Not "in 20 minutes", which is a time. */
        private fun length(text: String): Pair<String, Int?> {
            val found = lengthPhrase.findAll(text).firstOrNull { !text.substring(0, it.range.first).endsWith(" in", true) && !text.substring(0, it.range.first).equals("in", true) && !it.value.trim().startsWith("in ", true) } ?: return text to null
            val count = found.groupValues[2].lowercase()
            val amount = when { found.groupValues[1].isNotEmpty() -> 30; count == "a" || count == "an" -> 1; else -> count.toIntOrNull() ?: numbers.getValue(count) }
            val minutes = if (found.groupValues[1].isEmpty() && found.groupValues[3].startsWith("h", true)) amount * 60 else amount
            if (minutes !in 1..7 * 24 * 60) return text to null
            return text.removeRange(found.range).replace(Regex(" {2,}"), " ").trim() to minutes
        }
    }
}
