package dev.pocketd.app.domain.day

import kotlinx.serialization.Serializable
import java.time.DateTimeException
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.Month
import java.time.YearMonth
import java.time.format.DateTimeParseException
import java.time.temporal.TemporalAdjusters

@Serializable
enum class Repeat { DAILY, WEEKDAYS, WEEKLY, MONTHLY, YEARLY;
    /** The date after [at]. [monthDay] is the day somebody chose, which a short month can only get close to. */
    fun after(at: LocalDateTime, monthDay: Int = at.dayOfMonth): LocalDateTime = when (this) {
        DAILY -> at.plusDays(1)
        WEEKDAYS -> generateSequence(at.plusDays(1)) { it.plusDays(1) }.first { it.dayOfWeek !in WEEKEND }
        WEEKLY -> at.plusWeeks(1)
        MONTHLY -> on(monthDay, at.plusMonths(1))
        YEARLY -> on(monthDay, at.plusYears(1))
    }

    private fun on(day: Int, at: LocalDateTime) = at.withDayOfMonth(minOf(day, YearMonth.from(at).lengthOfMonth()))

    /** Where ticking one off takes it: past today, so one that is three weeks late doesn't come back twice more. */
    fun next(due: LocalDateTime, monthDay: Int, now: LocalDateTime): LocalDateTime =
        generateSequence(due) { after(it, monthDay) }.drop(1).first { it.toLocalDate() > now.toLocalDate() || it.toLocalDate() > due.toLocalDate() && it > now }
}

val WEEKEND = setOf(DayOfWeek.SATURDAY, DayOfWeek.SUNDAY)

/**
 * Reads "tomorrow at 9", "in 20 minutes", "every Tuesday at 6pm" and the like. Every word has to be accounted for: a
 * phrase it only half understands is [Reading.Unresolved], because a reminder at a time nobody said is worse than a
 * question back.
 */
object MomentPhrase {
    sealed interface Reading {
        /** [hasTime] is false when only a day was named. Midnight would be a deadline nobody gave. */
        data class Moment(val at: LocalDateTime, val hasTime: Boolean) : Reading
        data class Repeating(val every: Repeat, val first: LocalDateTime, val hasTime: Boolean) : Reading
        /** It repeats, and how or when can't be read. Never flattened into a single one. */
        data object Recurring : Reading
        data object Unresolved : Reading
    }

    private val weekdays = mapOf(
        "monday" to DayOfWeek.MONDAY, "mon" to DayOfWeek.MONDAY, "tuesday" to DayOfWeek.TUESDAY, "tue" to DayOfWeek.TUESDAY, "tues" to DayOfWeek.TUESDAY,
        "wednesday" to DayOfWeek.WEDNESDAY, "wed" to DayOfWeek.WEDNESDAY, "weds" to DayOfWeek.WEDNESDAY, "thursday" to DayOfWeek.THURSDAY, "thu" to DayOfWeek.THURSDAY,
        "thur" to DayOfWeek.THURSDAY, "thurs" to DayOfWeek.THURSDAY, "friday" to DayOfWeek.FRIDAY, "fri" to DayOfWeek.FRIDAY, "saturday" to DayOfWeek.SATURDAY,
        "sat" to DayOfWeek.SATURDAY, "sunday" to DayOfWeek.SUNDAY, "sun" to DayOfWeek.SUNDAY,
    )
    private val months = Month.entries.flatMap { m -> listOf(m.name.lowercase() to m, m.name.lowercase().take(3) to m) }.toMap() + ("sept" to Month.SEPTEMBER)
    private val hours = listOf("one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve").withIndex().associate { (i, w) -> w to i + 1 }
    private val dayParts = setOf("morning", "afternoon", "evening", "night")
    private val cues = setOf("every", "each", "daily", "weekly", "monthly", "yearly", "annually", "repeating", "repeat", "repeatedly", "recurring", "always", "weekdays", "weekends")
    private val periods = mapOf("day" to Repeat.DAILY, "weekday" to Repeat.WEEKDAYS, "week" to Repeat.WEEKLY, "month" to Repeat.MONTHLY, "year" to Repeat.YEARLY)
    private val standalone = mapOf("daily" to Repeat.DAILY, "weekly" to Repeat.WEEKLY, "monthly" to Repeat.MONTHLY, "yearly" to Repeat.YEARLY, "annually" to Repeat.YEARLY, "weekdays" to Repeat.WEEKDAYS)

    fun resolve(phrase: String, now: LocalDateTime, weekStart: DayOfWeek = DayOfWeek.MONDAY): Reading {
        iso(phrase.trim())?.let { return Reading.Moment(it, true) }
        val words = words(phrase)
        if (words.isEmpty()) return Reading.Unresolved
        return if (words.any { it in cues }) repeating(words, now, weekStart) else Reader(words, now, weekStart).read() ?: Reading.Unresolved
    }

    /** Lowercase words with "6pm" split into "6 pm", so one shape covers every way of typing it. */
    fun words(phrase: String): List<String> = phrase.lowercase().replace('\u2019', '\'')
        .replace(Regex("\\b([ap])\\.m\\.?"), "$1m").replace(Regex("(\\d)\\s*(am|pm)\\b"), "$1 $2")
        .replace(Regex("(\\d)\\.(\\d\\d)\\b"), "$1:$2")
        .split(Regex("[\\s,;]+")).map { it.trim('.', '!', '?', ':', '"', '“', '”') }.filter { it.isNotEmpty() }

    private fun iso(text: String): LocalDateTime? =
        if (!Regex("\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}.*").matches(text)) null else try { LocalDateTime.parse(text.take(19)) } catch (_: DateTimeParseException) { null }

    private fun repeating(words: List<String>, now: LocalDateTime, weekStart: DayOfWeek): Reading {
        var every: Repeat? = null
        val rest = mutableListOf<String>()
        var i = 0
        while (i < words.size) {
            val word = words[i]
            val next = words.getOrNull(i + 1).orEmpty()
            when {
                word == "every" || word == "each" -> when {
                    next in periods -> { every = periods[next]; i += 2 }
                    next in weekdays -> { every = Repeat.WEEKLY; i++ }
                    next in dayParts -> { every = Repeat.DAILY; i++ }
                    else -> return Reading.Recurring
                }
                word in standalone -> { every = standalone[word]; i++ }
                word in cues -> i++
                else -> { rest += word; i++ }
            }
        }
        val pattern = every ?: return Reading.Recurring
        // A part of the day isn't a time on its own, and neither is nothing at all.
        if (rest.isEmpty() || rest.all { it in dayParts }) return Reading.Recurring
        val first = Reader(rest, now, weekStart).read() ?: return Reading.Recurring
        val at = if (pattern == Repeat.WEEKDAYS && first.at.dayOfWeek in WEEKEND) Repeat.WEEKDAYS.after(first.at) else first.at
        return Reading.Repeating(pattern, at, first.hasTime)
    }

    /** Takes the words left to right, a day and a time in either order, and gives up on the first it can't place. */
    private class Reader(private val words: List<String>, private val now: LocalDateTime, private val weekStart: DayOfWeek) {
        private var i = 0
        private var day: LocalDate? = null
        private var hour: Int? = null
        private var minute = 0
        /** Whether the words settled morning or afternoon by themselves. */
        private var exact = false
        private var part: String? = null
        private val today = now.toLocalDate()

        private fun word(offset: Int = 0) = words.getOrNull(i + offset).orEmpty()

        fun read(): Reading.Moment? {
            relative()?.let { return it }
            while (i < words.size) if (!(time() || day() || dayPart())) return null
            val clock = hour
            if (clock == null) {
                if (part == null) return day?.let { Reading.Moment((if (sameDay) it.plusWeeks(1) else it).atStartOfDay(), false) }
                val usual = when (part) { "morning" -> 9; "afternoon" -> 15; "evening" -> 18; else -> 21 }
                val at = (day ?: today).atTime(usual, 0)
                return Reading.Moment(if (day == null && at <= now) at.plusDays(1) else at, true)
            }
            return Reading.Moment(place(clock), true)
        }

        private fun relative(): Reading.Moment? {
            if (word() != "in") return null
            var at = 1
            val half = word(at) == "half" && word(at + 1) in setOf("an", "a")
            val amount: Int
            if (half) { amount = 0; at += 2 } else {
                amount = word(at).toIntOrNull() ?: hours[word(at)] ?: (if (word(at) == "a" || word(at) == "an") 1 else return null)
                at++
            }
            if (!half && amount <= 0 || i + at != words.size - 1) return null
            val unit = word(at)
            if (half) return if (unit == "hour") Reading.Moment(now.plusMinutes(30), true) else null
            return when (unit) {
                "minute", "minutes", "min", "mins" -> Reading.Moment(now.plusMinutes(amount.toLong()), true)
                "hour", "hours", "hr", "hrs" -> Reading.Moment(now.plusHours(amount.toLong()), true)
                "day", "days" -> Reading.Moment(today.plusDays(amount.toLong()).atStartOfDay(), false)
                "week", "weeks" -> Reading.Moment(today.plusWeeks(amount.toLong()).atStartOfDay(), false)
                "month", "months" -> Reading.Moment(today.plusMonths(amount.toLong()).atStartOfDay(), false)
                else -> null
            }
        }

        private fun number(text: String, range: IntRange) = (text.takeIf { it.length <= 2 && it.all { c -> c in '0'..'9' } }?.toIntOrNull() ?: hours[text])?.takeIf { it in range }

        private fun time(): Boolean {
            if (hour != null) return false
            val start = i
            if (word() in setOf("at", "by", "for", "around") && i + 1 < words.size) i++
            val said = i > start && words[start] == "at"
            when (word()) {
                "noon", "midday" -> { hour = 12; exact = true; i++; return true }
                "midnight" -> { hour = 0; exact = true; i++; return true }
            }
            val lead = if (word() == "half" && word(1) == "past") 30 else if (word() == "quarter") 15 else null
            if (lead != null && word(1) in setOf("past", "to")) {
                val h = number(word(2), 1..12) ?: return fail(start)
                val before = word(1) == "to"
                hour = if (before) (if (h == 1) 12 else h - 1) else h
                minute = if (before) 60 - lead else lead
                i += 3
                half()
                return true
            }
            val clock = Regex("(\\d{1,2}):(\\d{2})").matchEntire(word())
            if (clock != null) {
                val h = clock.groupValues[1].toInt(); val m = clock.groupValues[2].toInt()
                if (h > 23 || m > 59) return fail(start)
                hour = h; minute = m; exact = h > 12 || h == 0
                i++
                half()
                return true
            }
            val h = number(word(), 0..23) ?: return fail(start)
            val next = word(1)
            // A bare number is an hour only where nothing else could be meant: "tomorrow 9", "at 9", "9 pm".
            val month = next in months || next == "of"
            val clear = said || next in setOf("am", "pm", "o'clock", "oclock", "in", "tonight", "today", "tomorrow") || next in dayParts || next in weekdays || next.isEmpty()
            if (month || !clear) return fail(start)
            hour = h
            exact = h > 12 || h == 0
            i++
            if (word() == "o'clock" || word() == "oclock") i++
            half()
            return true
        }

        private fun fail(start: Int): Boolean { i = start; return false }

        private fun half() {
            val h = hour ?: return
            if (h > 12) return
            when (word()) {
                "am" -> { hour = h % 12; exact = true; i++ }
                "pm" -> { hour = h % 12 + 12; exact = true; i++ }
            }
        }

        private fun dayPart(): Boolean {
            if (part != null) return false
            val at = when { word() == "in" && word(1) == "the" -> 2; word() == "at" -> 1; else -> 0 }
            if (word(at) !in dayParts) return false
            part = word(at)
            i += at + 1
            return true
        }

        private fun day(): Boolean {
            if (day != null) return false
            val start = i
            if (word() in setOf("on", "by", "due", "at", "for") && i + 1 < words.size) i++
            when (word()) {
                "today" -> { day = today; i++; return true }
                "tonight" -> { day = today; part = part ?: "night"; i++; return true }
                "tomorrow" -> { day = today.plusDays(1); i++; return true }
            }
            if (word() == "the" && word(1) == "day" && word(2) == "after" && word(3) == "tomorrow") { day = today.plusDays(2); i += 4; return true }
            val lead = word().takeIf { it in setOf("this", "next", "the", "coming") }
            val named = if (lead != null) word(1) else word()
            val length = if (lead != null) 2 else 1
            if (named == "weekend" && lead != "next") {
                day = if (today.dayOfWeek in WEEKEND) today else today.with(TemporalAdjusters.next(DayOfWeek.SATURDAY)); i += length; return true
            }
            if (named == "week" && lead == "next") { day = today.with(TemporalAdjusters.next(weekStart)); i += 2; return true }
            weekdays[named]?.let { weekday ->
                // On a Monday, "Monday at ten" may still be today, which only the time can tell. "Next Monday" never is.
                sameDay = lead != "next" && weekday == today.dayOfWeek
                day = if (sameDay) today else today.with(TemporalAdjusters.next(weekday)); i += length; return true
            }
            // "5 March", "March 5th", "the 25th".
            val at = if (lead == "the") 1 else 0
            fun ordinal(text: String) = text.removeSuffix("st").removeSuffix("nd").removeSuffix("rd").removeSuffix("th").toIntOrNull()?.takeIf { it in 1..31 }
            val suffixed = Regex("\\d{1,2}(st|nd|rd|th)").matches(word(at))
            months[word(at)]?.let { month -> ordinal(word(at + 1))?.let { n -> return date(month, n, at + 2, start) } }
            ordinal(word(at))?.let { n ->
                val of = if (word(at + 1) == "of") 1 else 0
                months[word(at + 1 + of)]?.let { month -> return date(month, n, at + 2 + of, start) }
                if (suffixed || lead == "the") {
                    day = generateSequence(today.withDayOfMonth(1)) { it.plusMonths(1) }.take(13).firstNotNullOf { m -> (if (n <= m.lengthOfMonth()) m.withDayOfMonth(n) else null)?.takeIf { it >= today } }
                    i += at + 1
                    return true
                }
            }
            return fail(start)
        }

        private fun date(month: Month, number: Int, length: Int, start: Int): Boolean {
            val year = word(length).takeIf { Regex("20\\d\\d").matches(it) }?.toInt()
            val date = try { LocalDate.of(year ?: today.year, month, number) } catch (_: DateTimeException) { return fail(start) }
            day = if (year == null && date < today) date.plusYears(1) else date
            i += length + if (year != null) 1 else 0
            return true
        }

        private var sameDay = false

        private fun place(clock: Int): LocalDateTime {
            var h = clock
            if (!exact && part != null) {
                h = when (part) { "morning" -> clock % 12; "afternoon", "evening" -> clock % 12 + 12; else -> if (clock in 1..4) clock else clock % 12 + 12 }
                exact = true
                if (clock == 12 && part == "night") { h = 0 }
            }
            val named = day
            if (named != null && named != today) {
                // With a day and no half: one to six is the afternoon, seven to eleven the morning, twelve is noon.
                if (!exact && h in 1..6) h += 12
                val at = named.atTime(LocalTime.of(h, minute))
                return if (at <= now) at.plusWeeks(1) else at
            }
            val candidates = (if (exact || h > 12) listOf(h) else if (h in 1..6 && minute == 0) listOf(h + 12) else listOf(h % 12, h % 12 + 12)).map { today.atTime(it, minute) }
            val next = candidates.firstOrNull { it > now }
            if (named == null) return next ?: candidates.first().plusDays(1)
            // Somebody who said today is owed today, even when it has gone. A weekday that is today and past means next week's.
            return next ?: if (sameDay) candidates.first().plusWeeks(1) else candidates.last()
        }
    }
}
