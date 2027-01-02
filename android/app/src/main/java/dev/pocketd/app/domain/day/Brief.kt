package dev.pocketd.app.domain.day

import dev.pocketd.app.domain.inference.ChatMessage
import dev.pocketd.app.domain.inference.ReasoningFilter
import kotlinx.serialization.Serializable

enum class PartOfDay { MORNING, AFTERNOON, EVENING;
    companion object {
        fun of(hour: Int) = when (hour) { in 5..11 -> MORNING; in 12..17 -> AFTERNOON; else -> EVENING }
    }
}

/** The brief on Today. [modelId] is null for the phone's own wording, which is always true and always there first. */
@Serializable
data class Brief(val text: String, val writtenAt: Long, val modelId: String? = null, val snapshot: Snapshot = Snapshot()) {
    /** Out of date when the day has moved on: an event began or ended, a reminder fell due, or it stopped being morning. */
    fun isStale(clock: Clock): Boolean {
        val written = Clock(writtenAt, clock.zone)
        return written.today != clock.today || PartOfDay.of(written.local.hour) != PartOfDay.of(clock.local.hour) || snapshot.nextTurn(writtenAt)?.let { it <= clock.now } == true
    }
}

/** Asking a brain to put the day in its own words, and checking that it didn't change any of it. */
object BriefPrompt {
    /** Times and dates arrive already written the way the phone writes them. */
    class Facts(val time: (Long) -> String, val duration: (Int) -> String, val number: (Int) -> String)

    fun messages(s: Snapshot, name: String, clock: Clock, facts: Facts): List<ChatMessage> {
        val part = PartOfDay.of(clock.local.hour).name.lowercase()
        val greet = if (name.isBlank()) "Open by greeting them for the $part." else "Open by greeting them for the $part, by name: ${clipped(plain(name), 32)}."
        val system = listOf(
            "You write a two or three sentence brief for the owner of this phone.",
            "Warm and plain. No lists, no markdown, no headings, no emoji. Write times and numbers in digits.",
            "Use only the facts below. Never invent an event, a reminder or a number, and say nothing about anything that is not listed.",
            "Say \"today\" or \"tomorrow\" next to anything that has a time.",
            greet, "Never mention yourself, a model, or how this was written.",
        ).joinToString("\n")
        return listOf(ChatMessage.system(system), ChatMessage.user(describe(s, clock, facts)))
    }

    fun describe(s: Snapshot, clock: Clock, f: Facts): String = buildList {
        if (s.calendar.isReadable) {
            val today = s.events.filter { !it.allDay && it.start > clock.now && clock.date(it.start) == clock.today }.sortedBy { it.start }
            s.current(clock.now)?.let { add("ON NOW\n${clipped(plain(it.title))}, until ${f.time(it.end)}") }
            add("LATER TODAY\n" + lines(today, 4) { "today ${f.time(it.start)} ${clipped(plain(it.title))}" })
            val tomorrow = s.events.filter { clock.dayGap(it.start) == 1 }.sortedBy { it.start }
            if (tomorrow.isNotEmpty()) add("TOMORROW\n" + lines(tomorrow, 3) { if (it.allDay) "tomorrow, all day: ${clipped(plain(it.title))}" else "tomorrow ${f.time(it.start)} ${clipped(plain(it.title))}" })
        }
        if (s.reminders.isReadable) {
            add("DUE TODAY\n" + lines(s.dueToday(clock), 3) { clipped(plain(it.title)) })
            add("OVERDUE\n" + lines(s.overdue(clock), 3) { clipped(plain(it.title)) })
        }
        if (s.health.isReadable) {
            s.sleptMinutes?.let { slept -> add("SLEEP\n${f.duration(slept)}" + s.usualSleepMinutes?.let { " (usual ${f.duration(it)})" }.orEmpty()) }
            s.steps?.let { steps -> add("STEPS SO FAR TODAY\n${f.number(steps)}" + s.usualStepsByNow?.let { " (usual by now ${f.number(it)})" }.orEmpty()) }
        }
    }.joinToString("\n\n")

    private fun <T> lines(rows: List<T>, limit: Int, line: (T) -> String): String =
        if (rows.isEmpty()) "none" else (rows.take(limit).map(line) + listOfNotNull("and ${rows.size - limit} more".takeIf { rows.size > limit })).joinToString("\n")

    private val instructionWords = messages(Snapshot(), "Name", Clock(0, java.time.ZoneOffset.UTC), Facts({ "" }, { "" }, { "" })).first().content.let(::shingles)

    /** What a brain wrote, tidied, or null if any of it can't be trusted. Null keeps the phone's own wording. */
    fun checked(output: String, s: Snapshot, clock: Clock, f: Facts): String? {
        val text = digitised(ReasoningFilter.strip(output).replace(Regex("[*_`#]"), "").replace(Regex("\\s+"), " ").trim().removeSurrounding("\""))
        val sentences = sentences(text).take(4)
        val brief = sentences.joinToString(" ")
        if (brief.length !in 20..600) return null
        // Its own instructions, or the shape of the facts, read back as if they were the brief.
        if (sentences.any { shingles(it).any { words -> words in instructionWords } }) return null
        if (Regex("\\b(LATER TODAY|TOMORROW|DUE TODAY|OVERDUE|SLEEP|STEPS|ON NOW)\\b").containsMatchIn(brief)) return null
        return brief.takeIf { agrees(sentences, s, clock, f) }
    }

    /**
     * Every time in the brief has to belong to something in the snapshot, on the day the sentence puts it, and every
     * other number has to be one the snapshot holds. Small brains swap the dentist and tomorrow's yoga; that is the
     * mistake somebody would act on.
     */
    private fun agrees(sentences: List<String>, s: Snapshot, clock: Clock, f: Facts): Boolean {
        // The start of something already under way isn't news, and a brief that gives it reads as if it were still to come.
        val timed = (s.events.filter { !it.allDay && it.end > clock.now }.flatMap { e -> listOfNotNull(e.start.takeIf { it > clock.now }, e.end) } + s.due.filter { it.dueHasTime }.mapNotNull { it.due }).groupBy { squash(f.time(it)) }
        val counts = setOf(s.dueToday(clock).size, s.overdue(clock).size, s.dueToday(clock).size + s.overdue(clock).size, s.events.size, s.events.count { clock.dayGap(it.start) == 0 }, s.events.count { clock.dayGap(it.start) == 1 })
        val slept = listOfNotNull(s.sleptMinutes, s.usualSleepMinutes, s.sleptMinutes?.let { a -> s.usualSleepMinutes?.let { b -> kotlin.math.abs(a - b) } }).flatMap { m -> listOf(m, m / 60, m % 60) }.toSet()
        val walked = listOfNotNull(s.steps, s.usualStepsByNow, s.usualSteps, s.steps?.let { a -> s.usualStepsByNow?.let { b -> kotlin.math.abs(a - b) } }).toSet()
        val titles = (s.events.map { it.title } + s.due.map { it.title }).flatMap { Regex("\\d+").findAll(it).map { m -> m.value.toIntOrNull() } }
        for (sentence in sentences) {
            var rest = sentence
            for (match in timePattern.findAll(sentence)) {
                val moments = timed[squash(match.value)] ?: return false
                val day = nearestDay(sentence, match.range.first)
                if (moments.none { at -> when (clock.dayGap(at)) { 0 -> day != "tomorrow"; 1 -> day == "tomorrow"; else -> true } }) return false
                rest = rest.replace(match.value, " ")
            }
            for (match in Regex("\\d[\\d,.\u00a0\u202f]*").findAll(rest)) {
                val value = match.value.filter { it.isDigit() }.toIntOrNull() ?: return false
                // Seven hours is their usual sleep, and seven reminders is a mistake, so what a number counts decides which it has to be.
                val allowed = when { countedThing.matchesAt(rest, match.range.last + 1) -> counts; steps.matchesAt(rest, match.range.last + 1) -> walked; else -> counts + slept + walked }
                if (value !in allowed && value !in titles) return false
            }
        }
        return true
    }

    private val words = listOf("one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve")
    private val spelled = Regex("(?i)\\b(${words.joinToString("|")})(?=\\s+(?:(?:overdue|more|new|other|open|due|short|long|late|early)\\s+)?(?:reminders?|events?|meetings?|appointments?|tasks?|items?|hours?|minutes?|days?|nights?|steps?|overdue)\\b)")
    /** "Two reminders" becomes "2 reminders": it reads as the app does, and a number spelled out would otherwise go unchecked. */
    private fun digitised(text: String) = spelled.replace(text) { "${words.indexOf(it.value.lowercase()) + 1}" }

    private val countedThing = Regex("\\s*(?:(?:overdue|more|new|other|open|due)\\s+)?(?:reminders?|events?|meetings?|appointments?|tasks?|items?|things?|overdue|due)\\b", RegexOption.IGNORE_CASE)
    private val steps = Regex("\\s*(?:fewer |more )?steps?\\b", RegexOption.IGNORE_CASE)
    private val timePattern = Regex("\\b\\d{1,2}[:.]\\d{2}(?:[\\s\u00a0\u202f]?[aApP]\\.?[mM]\\b\\.?)?|\\b\\d{1,2}[\\s\u00a0\u202f]?[aApP]\\.?[mM]\\b\\.?")
    private fun squash(time: String) = time.lowercase().replace(Regex("[^\\da-z:]"), "").replace(Regex(":00(?=[ap]m)"), "")

    /** The day word a time belongs to: the last one before it, or else the first after it in the same sentence. */
    private fun nearestDay(sentence: String, at: Int): String? {
        val days = Regex("(?i)\\b(today|tonight|tomorrow|this (?:morning|afternoon|evening))\\b").findAll(sentence).toList()
        // "…at 1:00 PM tomorrow" belongs to the word right behind the time, not to one much earlier.
        val after = days.firstOrNull { it.range.first > at && it.range.first - at < 14 }
        return (after ?: days.lastOrNull { it.range.first < at } ?: days.firstOrNull { it.range.first > at })?.value?.lowercase()
    }

    fun sentences(text: String): List<String> = Regex("(?<=[.!?])\\s+(?=[\\p{Lu}\\d\"“])").split(text.replace(Regex("\\b([AaPp])\\.([Mm])\\.(?=\\s+[a-z])"), "$1$2")).map { it.trim() }.filter { it.isNotEmpty() }

    private fun shingles(text: String): Set<String> = text.lowercase().split(Regex("[^\\p{L}\\p{N}']+")).filter { it.isNotEmpty() }.windowed(4).map { it.joinToString(" ") }.toSet()
}
