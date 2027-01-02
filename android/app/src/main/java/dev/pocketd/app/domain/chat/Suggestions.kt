package dev.pocketd.app.domain.chat

import dev.pocketd.app.domain.day.AnswerCard
import dev.pocketd.app.domain.day.CalendarRange
import dev.pocketd.app.domain.day.Clock
import dev.pocketd.app.domain.day.PartOfDay
import dev.pocketd.app.domain.day.ReminderFilter
import dev.pocketd.app.domain.day.Snapshot

/** Questions Pocketd offers, as names. The words are in the app's strings, and each one is a question the phone can answer itself. */
enum class Suggestion {
    TODAY, TOMORROW, THIS_WEEK, NEXT_WEEK, OVERDUE, DUE_TODAY, DUE_TOMORROW, DUE_THIS_WEEK, SLEPT, STEPS,
    /** The start of a sentence, for somebody to finish. */
    REMIND_ME;

    val sends get() = this != REMIND_ME
    val prompt: String get() = when (this) {
        TODAY -> "What's on today?"; TOMORROW -> "What's on tomorrow?"; THIS_WEEK -> "What's on this week?"; NEXT_WEEK -> "What's on next week?"
        OVERDUE -> "Anything overdue?"; DUE_TODAY -> "What's due today?"; DUE_TOMORROW -> "What's due tomorrow?"; DUE_THIS_WEEK -> "What's due this week?"
        SLEPT -> "How did I sleep last night?"; STEPS -> "How active have I been?"; REMIND_ME -> "Remind me to "
    }
    val source get() = when (this) { TODAY, TOMORROW, THIS_WEEK, NEXT_WEEK -> Source.CALENDAR; SLEPT, STEPS -> Source.HEALTH; else -> Source.REMINDERS }
    val topic get() = when (this) { SLEPT -> Topic.SLEEP; STEPS -> Topic.ACTIVITY; TODAY, TOMORROW, THIS_WEEK, NEXT_WEEK -> Topic.DAY; else -> Topic.REMINDERS }

    companion object {
        /** The three an empty conversation shows. */
        val examples = listOf(TODAY, OVERDUE, REMIND_ME)

        /** The one question worth offering under the brief, by the time of day and what can be read. */
        fun forToday(s: Snapshot, clock: Clock): Suggestion? {
            val time = PartOfDay.of(clock.local.hour)
            return when {
                time == PartOfDay.EVENING && s.calendar.isReadable -> TOMORROW
                s.reminders.isReadable && s.overdue(clock).isNotEmpty() -> OVERDUE
                time == PartOfDay.MORNING && s.calendar.isReadable -> TODAY
                else -> REMIND_ME
            }
        }

        /** What to ask next after an answer drawn from the phone, never the question just asked. */
        fun after(cards: List<AnswerCard>, justAsked: Suggestion?, now: Clock): Suggestion? {
            val candidates = when (val card = cards.lastOrNull() ?: return null) {
                is AnswerCard.Events -> when (card.range) { CalendarRange.TODAY -> listOf(TOMORROW, THIS_WEEK); CalendarRange.TOMORROW -> listOf(THIS_WEEK, TODAY); CalendarRange.THIS_WEEK -> listOf(NEXT_WEEK, TOMORROW); CalendarRange.NEXT_WEEK -> listOf(THIS_WEEK, TOMORROW) }
                is AnswerCard.Reminders -> when (card.filter) { ReminderFilter.OVERDUE -> listOf(DUE_TODAY, DUE_TOMORROW); ReminderFilter.TODAY -> listOf(DUE_TOMORROW, OVERDUE); ReminderFilter.TOMORROW -> listOf(DUE_THIS_WEEK, OVERDUE); else -> listOf(OVERDUE, DUE_TODAY) }
                is AnswerCard.Sleep -> listOf(STEPS)
                is AnswerCard.Steps -> listOf(SLEPT)
                is AnswerCard.Measurement -> listOf(STEPS, SLEPT)
                is AnswerCard.Change -> {
                    val day = card.at?.let { now.dayGap(it) }
                    if (card.kind == AnswerCard.Kind.EVENT_ADDED) when (day) { 0 -> listOf(TODAY, TOMORROW); 1 -> listOf(TOMORROW, TODAY); else -> listOf(THIS_WEEK, TODAY) }
                    else when (day) { 0 -> listOf(DUE_TODAY, OVERDUE); 1 -> listOf(DUE_TOMORROW, DUE_TODAY); else -> listOf(DUE_THIS_WEEK, OVERDUE) }
                }
            }
            return candidates.firstOrNull { it != justAsked }
        }
    }
}
