package dev.pocketd.app.domain.day

/**
 * What was looked up for a question, written out for a brain to answer from. The facts come first and the question last,
 * which is the order the small ones were seen to get right.
 *
 * Anything that takes working out is worked out here. Given three events, a small brain was asked when somebody was free
 * and got it wrong; given seven nights, it picked the wrong one as the longest. Told the gaps and the longest, it answers
 * both. Every title goes through [plain]: an invitation is somebody else's text.
 */
object DayFacts {
    const val OPENING = "Facts from the phone, just read:"
    private const val HOW = "Answer it directly, from these facts alone, in one to three plain sentences."

    class Writer(val time: (Long) -> String, val day: (Long) -> String, val fullDate: (Long) -> String, val duration: (Int) -> String, val number: (Int) -> String)

    fun question(asked: String, cards: List<AnswerCard>, clock: Clock, w: Writer): String =
        listOf(OPENING, "Now: ${w.fullDate(clock.now)}, ${w.time(clock.now)}.").plus(cards.map { describe(it, clock, w) }).joinToString("\n") + "\n\nQuestion: $asked\n$HOW"

    private fun describe(card: AnswerCard, clock: Clock, w: Writer): String = when (card) {
        is AnswerCard.Events -> {
            val name = when (card.range) { CalendarRange.TODAY -> "today"; CalendarRange.TOMORROW -> "tomorrow"; CalendarRange.THIS_WEEK -> "this week"; CalendarRange.NEXT_WEEK -> "next week" }
            val free = when (card.range) { CalendarRange.TODAY -> gaps(card.events, clock.now, clock.startOf(clock.today.plusDays(1))); CalendarRange.TOMORROW -> gaps(card.events, clock.startOf(clock.today.plusDays(1)), clock.startOf(clock.today.plusDays(2))); else -> null }
                ?.joinToString(", ") { (from, to) -> if (from == null && to == null) "all day" else if (from == null) "until ${w.time(to!!)}" else if (to == null) "after ${w.time(from)}" else "${w.time(from)} to ${w.time(to)}" }
            if (card.events.isEmpty()) "Calendar, $name: nothing."
            else (listOf("Calendar, $name: ${count(card.total, "event")}.") + card.events.map { "- ${w.day(it.start)}, " + (if (it.allDay) "all day" else "${w.time(it.start)} to ${w.time(it.end)}") + ": ${plain(it.title)}" + it.location?.let { place -> " (${plain(place, 80)})" }.orEmpty() + if (it.end <= clock.now) " (already over)" else "" } + rest(card.total, card.events.size) + listOfNotNull(free?.let { "Free $name: " + it.ifEmpty { "no time" } + "." })).joinToString("\n")
        }
        is AnswerCard.Reminders -> {
            val name = when (card.filter) { ReminderFilter.OVERDUE -> "overdue"; ReminderFilter.TODAY -> "due today"; ReminderFilter.TOMORROW -> "due tomorrow"; ReminderFilter.THIS_WEEK -> "due this week"; ReminderFilter.ALL_OPEN -> "still open" }
            if (card.reminders.isEmpty()) "Reminders, $name: none."
            else (listOf("Reminders, $name: ${card.total}.") + card.reminders.map { r -> "- ${plain(r.title)}" + (r.due?.let { ", due ${w.day(it)}" + (if (r.dueHasTime) " at ${w.time(it)}" else "") + if (r.isOverdue(clock)) " (overdue)" else "" } ?: ", no date") } + rest(card.total, card.reminders.size)).joinToString("\n")
        }
        is AnswerCard.Sleep -> if (!card.reportsSomething) "Sleep: nothing recorded." else (listOf("Sleep last night: " + (card.lastNight?.let(w.duration) ?: "not recorded") + card.usual?.let { ", usually ${w.duration(it)}" }.orEmpty() + ".") + card.nights.filter { it.value != null }.map { "- night ending ${date(it.day, clock, w)}: ${w.duration(it.value!!)}" } + extremes(card.nights, "Longest", "Shortest", { w.duration(it) }, { "night ending ${date(it, clock, w)}" })).joinToString("\n")
        is AnswerCard.Steps -> if (!card.reportsSomething) "Steps: nothing recorded." else (listOf("Steps so far today: " + (card.today?.let(w.number) ?: "not recorded") + card.usual?.let { ", usually ${w.number(it)} a day" }.orEmpty() + ".") + card.days.filter { it.value != null && it.day != clock.today.toEpochDay() }.map { "- ${date(it.day, clock, w)}: ${w.number(it.value!!)}" } + extremes(card.days.filter { it.day != clock.today.toEpochDay() }, "Most", "Fewest", { w.number(it) }, { date(it, clock, w) })).joinToString("\n")
        is AnswerCard.Measurement -> {
            val metric = when (card.focus) {
                HealthFocus.RESTING_HEART -> "Resting heart rate (bpm)"; HealthFocus.VARIABILITY -> "Heart rate variability (RMSSD, ms)"
                HealthFocus.WEIGHT -> "Weight (kg)"; HealthFocus.WORKOUTS -> "Recent workouts (minutes)"
                HealthFocus.DISTANCE -> "Distance today (km)"; HealthFocus.ENERGY -> "Active calories today (kcal)"
                HealthFocus.OXYGEN -> "Blood oxygen (%)"; HealthFocus.BREATHS -> "Respiratory rate (breaths per minute)"
                else -> error("Sleep and steps have their own cards")
            }
            metric + ": " + card.samples.joinToString("; ") { "${w.fullDate(it.at)}, ${w.time(it.at)}: ${it.value} ${plain(it.title.orEmpty())}" }.ifEmpty { "nothing recorded" }
        }
        is AnswerCard.Change -> ""
    }

    /** The free time left between timed events. A null end is the edge of the day. Under a quarter of an hour isn't time to do anything in. */
    internal fun gaps(events: List<DayEvent>, from: Long, to: Long): List<Pair<Long?, Long?>> {
        val gaps = mutableListOf<Pair<Long?, Long?>>()
        var free: Long? = null
        var at = from
        for (event in events.filter { !it.allDay && it.end > from && it.start < to }.sortedBy { it.start }) {
            if (event.start - at >= 15 * 60_000L) gaps += free to event.start
            if (event.end > at) { at = event.end; free = event.end }
        }
        if (to - at >= 15 * 60_000L) gaps += free to null
        return gaps
    }

    private fun extremes(days: List<AnswerCard.Day>, most: String, least: String, value: (Int) -> String, name: (Long) -> String): List<String> {
        val known = days.filter { it.value != null }
        if (known.size < 2) return emptyList()
        val high = known.maxBy { it.value!! }
        val low = known.minBy { it.value!! }
        return listOf("$most: ${value(high.value!!)}, ${name(high.day)}. $least: ${value(low.value!!)}, ${name(low.day)}. Average: ${value(known.map { it.value!! }.average().toInt())}.")
    }

    private fun date(epochDay: Long, clock: Clock, w: Writer) = w.fullDate(clock.startOf(java.time.LocalDate.ofEpochDay(epochDay)))
    private fun count(n: Int, noun: String) = if (n == 1) "1 $noun" else "$n ${noun}s"
    private fun rest(total: Int, shown: Int) = listOfNotNull("- and ${total - shown} more".takeIf { total > shown })
}
