package dev.pocketd.app.domain.language

import dev.pocketd.app.domain.day.MomentPhrase
import dev.pocketd.app.domain.day.WriteCommand
import dev.pocketd.app.domain.day.WriteCommand.Kind
import dev.pocketd.app.domain.language.AskLanguage.Companion.DAY_NAMES
import dev.pocketd.app.domain.language.AskLanguage.Companion.WEEKDAYS
import dev.pocketd.app.domain.language.AskLanguage.Word
import java.time.DayOfWeek
import java.time.LocalDateTime

/** Only an instruction read in full can authorize a change. An unrecognized time, a conditional or a
 * second instruction never becomes part of the title. The time is resolved by the same clock as English. */
data class AskCommand(val kind: Kind, val title: String, val moment: String? = null) {
    fun resolve(now: LocalDateTime, weekStart: DayOfWeek): WriteCommand {
        val read = moment?.let { MomentPhrase.resolve(it, now, weekStart) }
        if (read == null && kind == Kind.TICK) return WriteCommand.TickOff(title)
        if (read == null && kind == Kind.REMINDER) return WriteCommand.AddReminder(title, null, false, null)
        val first = when (read) {
            is MomentPhrase.Reading.Moment -> read
            is MomentPhrase.Reading.Repeating -> MomentPhrase.Reading.Moment(read.first, read.hasTime)
            else -> return WriteCommand.Unclear(kind, if (moment == null) WriteCommand.Why.NO_TIME else WriteCommand.Why.UNREADABLE_TIME)
        }
        val every = (read as? MomentPhrase.Reading.Repeating)?.every
        return when {
            kind == Kind.REMINDER -> WriteCommand.AddReminder(title, first.at, first.hasTime, every)
            kind == Kind.EVENT && first.hasTime -> WriteCommand.AddEvent(title, first.at, WriteCommand.DEFAULT_MINUTES, every)
            else -> WriteCommand.Unclear(kind, WriteCommand.Why.NO_TIME)
        }
    }
}

sealed interface CommandReading {
    data class Understood(val change: AskCommand) : CommandReading
    data class Unclear(val kind: Kind) : CommandReading
    data object None : CommandReading
}

fun AskLanguage.command(text: String): CommandReading = if (text.length > 1024) CommandReading.None else Reader(this, text).read()

private class Reader(val lex: AskLanguage, val text: String) {
    private val words = lex.units(text)
    private val names = words.indices.flatMap { i -> i until (i + len("name", i)) }.toSet()
    private fun len(kind: String, at: Int, end: Int = words.size): Int = lex.length(kind, words, at).takeIf { it + at <= end } ?: 0
    private fun longest(kinds: Collection<String>, at: Int, end: Int): AskLanguage.Entry? = kinds.mapNotNull { lex.find(it, words, at) }.filter { it.pieces.size + at <= end }.maxByOrNull { it.pieces.size }

    private data class Match(val holes: List<IntRange>, val flag: Char, val lead: Phrase?)
    private data class Phrase(val end: Int, val english: String?)
    private data class Time(val end: Int, val hour: Int, val minute: Int?, val marked: Boolean)

    fun read(): CommandReading {
        if (words.isEmpty()) return CommandReading.None
        val plain = !lex.has("no", words) && words.zipWithNext().all { (a, b) ->
            val gap = text.substring(a.end, b.start)
            gap.none { it in "\n\r!?;。！？；؟؛।" } && !(a.number == null && a.text.length > 4 && gap.startsWith(". "))
        }
        for ((name, kind) in COMMANDS) {
            val found = matches(name)
            for (match in found) {
                val holes = match.holes.flatten()
                val first = holes.firstOrNull() ?: return CommandReading.Unclear(kind)
                val asks = if (lex.code in listOf("hi", "tr", "ko")) holes else listOf(first)
                if (asks.any { len("ask", it) > 0 }) return CommandReading.None
                if (!plain) return CommandReading.Unclear(kind)
                val change = extract(kind, match)
                if (match.flag == '@' && (found.size == 1 || change != null) && change?.moment == null && len("recall", first) > 0) return CommandReading.None
                if (match.flag == '~' && change?.moment == null) return CommandReading.Unclear(kind)
                if (change != null) return CommandReading.Understood(change)
            }
        }
        if (len("ask", 0) != 0 && len("please", 0) == 0) return CommandReading.None
        val (kind, range) = CUES.mapNotNull { (k, v) -> lex.longest(k, words)?.let { v to it } }.maxByOrNull { it.second.count() } ?: return CommandReading.None
        if (len("ask", range.last + 1) > 0 || lex.has("make", words.take(range.first))) return CommandReading.None
        if (kind == Kind.EVENT && !lex.has("cal", words) && words.indices.none { phrase(it, words.size) != null }) return CommandReading.None
        return CommandReading.Unclear(kind)
    }

    private fun matches(name: String): List<Match> = buildList {
        var lo = 0
        var hi = words.size
        while (lo < hi) lo += len("please", lo).takeIf { it > 0 } ?: break
        while (hi > lo) hi -= (1..3).firstOrNull { hi - it > lo && len("please", hi - it) == it } ?: break
        val starts = mutableListOf<Pair<Int, Phrase?>>(lo to null)
        phrase(lo, hi)?.takeIf { it.end < hi }?.let { starts += it.end to it }
        for (template in lex.templates[name].orEmpty()) for ((start, lead) in starts) {
            val parts = template.parts
            val open = start + parts.first().size
            val close = hi - parts.last().size
            if (open > close || !lex.matches(parts.first(), words, start) || !lex.matches(parts.last(), words, close)) continue
            val holes = if (parts.size > 2) {
                val middle = parts[1]
                val pos = (open + 1 until close).firstOrNull { it + middle.size <= close && lex.matches(middle, words, it) && time(it, words.size, false, false) == null } ?: continue
                listOf(open until pos, pos + middle.size until close)
            } else {
                if (template.ending != null && (close == open || !words[close - 1].text.endsWith(template.ending))) continue
                listOf(open until close)
            }
            if (template.flag == '?' && holes.any { indices -> indices.any { len("make", it) > 0 } }) continue
            add(Match(holes, template.flag, lead))
        }
    }

    private fun extract(kind: Kind, match: Match): AskCommand? {
        var whenSaid = match.lead
        val titles = mutableListOf<List<Int>>()
        for ((n, hole) in match.holes.withIndex()) {
            if (hole.isEmpty()) continue
            val quoted = text.getOrNull(words[hole.first].start - 1)?.let { it in "\"“”„‘‚«»「『" } == true && text.getOrNull(words[hole.last].end)?.let { it in "\"“”‘’»«」』" } == true
            if (kind == Kind.TICK || quoted) { titles += hole.toList(); continue }
            val end = hole.last + 1
            var i = hole.first
            var hit: Phrase? = null
            val left = mutableListOf<Int>()
            val right = mutableListOf<Int>()
            while (i < end) {
                val found = if (i in names) null else phrase(i, end) ?: if (i == hole.first && i > 0 && len("in", i - 1) == 1) offset(i - 1, end) else null
                if (found == null) {
                    (if (hit == null) left else right).add(i++)
                } else {
                    if (hit != null || whenSaid != null || found.english == null) return null
                    hit = found; whenSaid = found; i = found.end
                }
            }
            for (at in left + right) {
                if (at in names) continue
                val unit = words[at]
                if (unit.minute != null || unit.text.length > 2 && unit.text in lex.months || TIME_WORDS.any { len(it, at) != 0 }) return null
                if (len("in", at) > 0 && (at + 1..at + 3).any { next -> listOf("min", "hr", "wk", "pair").any { len(it, next, end) > 0 } }) return null
            }
            if (hit != null) {
                if ((1..3).any { left.size >= it && len("coming", left[left.size - it]) == it } || right.firstOrNull()?.let { len("coming", it) > 0 } == true) return null
                if (left.isNotEmpty() && len("pre", left.last()) == 1) left.removeAt(left.lastIndex)
            }
            if (n == 0 && match.holes.size > 1 && kind == Kind.REMINDER && (hit == null || left.isNotEmpty() || right.isNotEmpty())) return null
            titles += listOf(left, right).filter { it.isNotEmpty() }
        }
        if (kind == Kind.TICK && whenSaid != null) return null
        val title = titles.joinToString(if (lex.unspaced) "" else " ") { piece ->
            var start = 0
            while (start < piece.size - 1) {
                val glue = len("glue", piece[start])
                if (glue == 0 || start + glue >= piece.size) break
                start += glue
            }
            val end = words[piece.last()].end
            text.substring(words[piece[start]].start, end) + text.substring(end).takeWhile { it in "+#)]}" }
        }.trim { it in " \t,:;-–—\"'“”„‘’«»「」『』" }
        if (!WriteCommand.usableTitle(title)) return null
        if (whenSaid != null && whenSaid.english == null) return null
        return AskCommand(kind, title, whenSaid?.english)
    }

    private fun offset(start: Int, end: Int): Phrase? {
        val half = len("half", start, end)
        if (half > 0) return Phrase(start + half, "in 30 minutes")
        val lead = len("in", start, end)
        var at = start + lead
        if (at >= end) return null
        val pair = lex.find("pair", words, at)
        val amount: Int
        val unit: String
        if (pair != null) {
            amount = 2; unit = AMOUNTS.values.elementAt(pair.value); at += pair.pieces.size
        } else {
            val n = words[at].number
            val one = len("one", at, end)
            val count = lex.find("count", words, at)
            when {
                n != null && n > 0 && words[at].minute == null -> { amount = n; at++ }
                one > 0 -> { amount = 1; at += one }
                count != null -> { amount = count.value; at += count.pieces.size }
                lead > 0 && listOf("hr", "dy", "wk").any { len(it, at, end) > 0 } -> amount = 1
                else -> return null
            }
            val match = longest(AMOUNTS.keys, at, end) ?: return null
            unit = AMOUNTS.getValue(match.kind); at += match.pieces.size
        }
        val before = at
        while (at < end) at += len("later", at, end).takeIf { it > 0 } ?: break
        if (at > end || lead == 0 && at == before) return null
        return Phrase(at, "in $amount $unit")
    }

    private fun time(start: Int, end: Int, afterDay: Boolean, hasPart: Boolean): Time? {
        val lead = len("at", start, end)
        var cursor = start + lead
        if (cursor >= end) return null
        val unit = words[cursor]
        val hour = unit.number ?: lex.find("hours", words, cursor)?.value ?: return null
        if (hour !in 0..23) return null
        var minute = unit.minute
        cursor += if (unit.number == null) len("hours", cursor, end).takeIf { it > 0 } ?: return null else 1
        val mark = longest(listOf("h24", "h12"), cursor, end)
        if (mark != null) {
            cursor += mark.pieces.size
            val half = len("thirty", cursor, end)
            if (minute == null && half > 0) { minute = 30; cursor += half }
            else if (minute == null && cursor < end && words[cursor].number in 0..59 && words[cursor].minute == null) {
                val minMark = len("min", cursor + 1, end)
                if (minMark > 0 || words[cursor].start == words[cursor - 1].end || cursor + 1 == end) { minute = words[cursor].number; cursor += 1 + minMark }
            }
        }
        val explicit = lead > 0 || mark != null || hasPart || longest(PARTS, cursor, end) != null
        if (!explicit && (minute == null || unit.dotted) && !(afterDay && cursor == end)) return null
        return Time(cursor, hour, minute, unit.minute != null || mark?.kind == "h24")
    }

    /** Read the parts in any order, including an hour on either side of the day or AM/PM. */
    private fun phrase(start: Int, end: Int): Phrase? {
        offset(start, end)?.let { return it }
        var i = start
        var day: String? = null
        var every: String? = null
        var part: String? = null
        var time: Time? = null
        while (i < end && i !in names) {
            val later = len("later", i, end)
            if (i > start && later > 0 && (day != null || every != null || time != null)) { i += later; continue }
            if (day == null && every == null) {
                val repeats = len("every", i, end)
                val weekday = if (repeats > 0) longest(WEEKDAYS, i + repeats, end) else null
                if (weekday != null) { every = "every"; day = weekday.kind; i += repeats + weekday.pieces.size; continue }
                val routine = longest(listOf("workday", "daily"), i, end)
                if (routine != null) { every = routine.kind; i += routine.pieces.size; continue }
                val skip = len("pre", i, end)
                val read = listOf(0, skip).firstNotNullOfOrNull { s -> longest(DAYS, i + s, end)?.let { s to it } }
                if (read != null) {
                    val (s, found) = read
                    if (maxOf(len("after", i + s, end), len("next", i + s, end)) >= found.pieces.size) return null
                    day = found.kind
                    if (found.own && day in WEEKDAYS) every = "every"
                    i += s + found.pieces.size; continue
                }
            }
            if (part == null) {
                val hit = longest(PARTS, i, end)
                if (hit != null) { part = hit.kind; i += hit.pieces.size; continue }
            }
            if (time != null) break
            time = time(i, end, day != null || every != null, part != null) ?: break
            i = time.end
        }
        if (day == null && every == null && time == null) return null
        val name = day?.let { DAY_NAMES[it] ?: it }
        val date = when (every) { "workday" -> "every weekday"; "daily" -> "every day"; "every" -> "every $name"; else -> name }
        if (time == null) return Phrase(i, when { part == null -> date; part == "am" && every == null && day != "tonight" -> "$date morning"; else -> null })
        val h = time.hour
        val minute = time.minute?.let { ":" + it.toString().padStart(2, '0') }.orEmpty()
        val half = when (part) {
            "midday" -> if (h in 9..11) "am" else "pm"
            "evening" -> if (h == 12) "am" else "pm"
            "night" -> if (h < 6 || h == 12) "am" else "pm"
            else -> part
        }
        if (day == "tonight" && (h < 6 || half == "am")) return Phrase(i, null)
        val clock = when {
            half == "am" && h <= 12 || half == "pm" && h in 1..12 -> "at ${if (h == 0) 12 else h}$minute${if (minute.isEmpty()) "" else " "}$half"
            time.marked || h > 12 || h == 0 || every != null && h > 6 -> "at $h${minute.ifEmpty { ":00" }}"
            else -> "at $h"
        }
        return Phrase(i, listOfNotNull(date, clock).joinToString(" "))
    }

    private companion object {
        val COMMANDS = mapOf("remind" to Kind.REMINDER, "event" to Kind.EVENT, "tick" to Kind.TICK)
        val CUES = mapOf("cueRemind" to Kind.REMINDER, "cueTick" to Kind.TICK, "cueEvent" to Kind.EVENT)
        val DAYS = listOf("tonight", "today", "tomorrow") + WEEKDAYS
        val PARTS = listOf("am", "midday", "pm", "evening", "night")
        val TIME_WORDS = DAYS + PARTS + listOf("after", "next", "every", "daily", "workday", "unsure")
        val AMOUNTS = mapOf("min" to "minutes", "hr" to "hours", "dy" to "days", "wk" to "weeks")
    }
}
