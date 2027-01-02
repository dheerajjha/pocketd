package dev.pocketd.app.domain.day

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable enum class CalendarRange { TODAY, TOMORROW, THIS_WEEK, NEXT_WEEK }
@Serializable enum class ReminderFilter { OVERDUE, TODAY, TOMORROW, THIS_WEEK, ALL_OPEN }
@Serializable enum class HealthFocus { SLEEP, STEPS, RESTING_HEART, VARIABILITY, WEIGHT, WORKOUTS, DISTANCE, ENERGY, OXYGEN, BREATHS }

/** What the phone found, drawn under the answer. It is built from the reading itself, so a brain can narrate it and can't change it. */
@Serializable
sealed interface AnswerCard {
    @Serializable @SerialName("events")
    data class Events(val range: CalendarRange, val events: List<DayEvent>, val total: Int = events.size) : AnswerCard

    @Serializable @SerialName("reminders")
    data class Reminders(val filter: ReminderFilter, val reminders: List<DayReminder>, val total: Int = reminders.size) : AnswerCard

    @Serializable @SerialName("sleep")
    data class Sleep(val lastNight: Int?, val usual: Int?, val nights: List<Day>) : AnswerCard

    @Serializable @SerialName("steps")
    data class Steps(val today: Int?, val usual: Int?, val days: List<Day>) : AnswerCard

    /** Values in Health Connect's base units; formatting and units belong to the locale viewing the card. */
    @Serializable @SerialName("measurement")
    data class Measurement(val focus: HealthFocus, val samples: List<Sample>) : AnswerCard
    @Serializable data class Sample(val at: Long, val value: Double, val title: String? = null)

    /** A change that was saved, and whether it has since been taken back. */
    @Serializable @SerialName("change")
    data class Change(val kind: Kind, val id: String, val title: String, val at: Long? = null, val hasTime: Boolean = false, val minutes: Int? = null, val repeat: Repeat? = null, val madeAt: Long, val undone: Boolean = false, val moved: Boolean = false) : AnswerCard {
        fun canUndo(now: Long) = !undone && now >= madeAt && now - madeAt < UNDO_MILLIS
    }

    @Serializable enum class Kind { REMINDER_ADDED, EVENT_ADDED, TICKED_OFF }
    /** [day] is an epoch day, and a night belongs to the morning it ends on. */
    @Serializable data class Day(val day: Long, val value: Int?)

    val reportsSomething: Boolean
        get() = when (this) { is Events -> events.isNotEmpty(); is Reminders -> reminders.isNotEmpty(); is Sleep -> lastNight != null || nights.any { it.value != null }; is Steps -> today != null; is Measurement -> samples.isNotEmpty(); is Change -> true }

    companion object {
        const val UNDO_MILLIS = 5 * 60 * 1000L
        const val ROW_LIMIT = 20
    }
}
