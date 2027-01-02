package dev.pocketd.app.state

import android.content.Context
import android.text.format.DateFormat
import dev.pocketd.app.R
import dev.pocketd.app.domain.brain.DownloadError
import dev.pocketd.app.domain.brain.LoadFailure
import dev.pocketd.app.domain.chat.ReplyFailure
import dev.pocketd.app.domain.chat.Source
import dev.pocketd.app.domain.day.Access
import dev.pocketd.app.domain.day.AnswerCard
import dev.pocketd.app.domain.day.BriefPrompt
import dev.pocketd.app.domain.day.CalendarRange
import dev.pocketd.app.domain.day.Clock
import dev.pocketd.app.domain.day.Comparison
import dev.pocketd.app.domain.day.DayAgenda
import dev.pocketd.app.domain.day.DayEvent
import dev.pocketd.app.domain.day.HealthFocus
import dev.pocketd.app.domain.day.DayFacts
import dev.pocketd.app.domain.day.DayReminder
import dev.pocketd.app.domain.day.PartOfDay
import dev.pocketd.app.domain.day.ReminderAgenda
import dev.pocketd.app.domain.day.ReminderFilter
import dev.pocketd.app.domain.day.Repeat
import dev.pocketd.app.domain.day.Snapshot
import dev.pocketd.app.domain.day.Tile
import dev.pocketd.app.domain.day.Verdict
import dev.pocketd.app.domain.day.clipped
import dev.pocketd.app.domain.day.isAboutUsual
import dev.pocketd.app.domain.day.WEEKEND
import dev.pocketd.app.domain.routine.Recurrence
import dev.pocketd.app.domain.routine.Routine
import dev.pocketd.app.domain.routine.RoutineRun
import dev.pocketd.app.domain.routine.RoutineTemplate
import dev.pocketd.app.domain.routine.WORKDAYS
import dev.pocketd.app.domain.routine.Work
import java.text.NumberFormat
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.util.Locale
import kotlin.math.abs

/** Every sentence built from somebody's day, in one place, so a tile, a page, a notification and the widget say the same thing. */
class Words(private val context: Context) {
    private val res get() = context.resources
    val locale: Locale get() = res.configuration.locales[0]
    val language get() = dev.pocketd.app.domain.language.AskLanguage.forLocale(locale)
    val replyLanguage get() = language?.let { locale.getDisplayName(Locale.ENGLISH) }
    private fun s(id: Int, vararg args: Any): String {
        val text = res.getString(id, *args)
        return if (text.endsWith("..") && !text.endsWith("...")) text.dropLast(1) else text
    }
    private fun q(id: Int, n: Int, vararg args: Any) = res.getQuantityString(id, n, *(if (args.isEmpty()) arrayOf(number(n)) else args))

    // Numbers, times and days

    fun number(n: Int): String = NumberFormat.getIntegerInstance(locale).format(n)
    fun duration(minutes: Int): String = when { minutes < 60 -> s(R.string.minutes_short, maxOf(0, minutes)); minutes % 60 == 0 -> s(R.string.hours_short, minutes / 60); else -> s(R.string.hours_minutes_short, minutes / 60, minutes % 60) }
    private val pattern get() = if (locale.language == "en") {
        if (DateFormat.is24HourFormat(context)) "HH:mm" else "h:mm a"
    } else DateFormat.getBestDateTimePattern(locale, if (DateFormat.is24HourFormat(context)) "Hm" else "hm")
    fun time(at: LocalTime): String = at.format(DateTimeFormatter.ofPattern(pattern, locale).withDecimalStyle(java.time.format.DecimalStyle.of(locale)))
    fun time(at: Long, clock: Clock): String = time(java.time.Instant.ofEpochMilli(at).atZone(clock.zone).toLocalTime())
    private fun skeleton(pattern: String) = DateTimeFormatter.ofPattern(DateFormat.getBestDateTimePattern(locale, pattern), locale)
    fun weekday(day: DayOfWeek, style: TextStyle = TextStyle.FULL_STANDALONE): String = day.getDisplayName(style, locale)
    fun shortDate(day: LocalDate): String = day.format(skeleton("EEEdMMM"))
    fun headerDate(day: LocalDate): String = day.format(skeleton("dMMM"))

    fun day(at: Long, clock: Clock): String = day(clock.date(at), clock.today)
    fun day(day: LocalDate, today: LocalDate): String = when (java.time.temporal.ChronoUnit.DAYS.between(today, day)) {
        0L -> s(R.string.today); -1L -> s(R.string.yesterday); 1L -> s(R.string.tomorrow); in -6L..6L -> weekday(day.dayOfWeek); else -> shortDate(day)
    }

    /** The same, for the middle of a sentence: "due yesterday", "due on Friday". */
    private fun dayPhrase(at: Long, clock: Clock): String = when (clock.dayGap(at)) { 0 -> s(R.string.phrase_today); -1 -> s(R.string.phrase_yesterday); 1 -> s(R.string.phrase_tomorrow); else -> s(R.string.phrase_on_day, day(at, clock)) }

    /** The day for a sentence that has its own "for" or "at": "set for tomorrow", "set for Friday". */
    private fun plainDay(at: Long, clock: Clock): String = when (clock.dayGap(at)) { 0 -> s(R.string.phrase_today); -1 -> s(R.string.phrase_yesterday); 1 -> s(R.string.phrase_tomorrow); else -> day(at, clock) }

    fun ago(at: Long, now: Long): String { val minutes = ((now - at) / 60_000).toInt(); return if (minutes < 1) s(R.string.just_now) else s(R.string.time_ago, duration(minutes)) }

    fun facts(clock: Clock) = BriefPrompt.Facts({ time(it, clock) }, ::duration, ::number)
    fun fullDate(at: Long, clock: Clock): String = clock.date(at).format(DateTimeFormatter.ofPattern("EEEE, d MMMM yyyy", Locale.ENGLISH))
    /** For a brain, so the day is a weekday or a date it can match and never "in 3h". */
    fun factWriter(clock: Clock) = DayFacts.Writer({ time(it, clock) }, { at -> if (clock.dayGap(at) in -1..1) day(at, clock).lowercase() else fullDate(at, clock) }, { fullDate(it, clock) }, ::duration, ::number)
    fun eventTime(event: DayEvent, clock: Clock): String = if (event.allDay) s(R.string.all_day) else time(event.start, clock)
    fun eventEnd(event: DayEvent, clock: Clock): String = if (clock.date(event.start) == clock.date(event.end)) time(event.end, clock) else s(R.string.day_at_time, day(event.end, clock), time(event.end, clock))

    // Tiles

    fun tileLabel(tile: Tile) = s(when (tile) { Tile.UP_NEXT -> R.string.tile_up_next; Tile.DUE -> R.string.tile_due; Tile.SLEEP -> R.string.tile_sleep; Tile.ACTIVITY -> R.string.tile_activity })

    data class TileWords(val status: String, val sentence: String)

    fun tile(tile: Tile, verdict: Verdict, clock: Clock): TileWords = when (verdict) {
        is Verdict.Off -> TileWords(
            s(if (verdict.access == Access.UNAVAILABLE) R.string.not_here else if (tile == Tile.DUE) R.string.none_yet else R.string.off),
            s(when (verdict.access) {
                Access.REFUSED -> when (tile) { Tile.UP_NEXT -> R.string.refused_calendar; Tile.DUE -> R.string.refused_reminders; Tile.SLEEP -> R.string.refused_sleep; Tile.ACTIVITY -> R.string.refused_steps }
                Access.UNAVAILABLE -> R.string.no_health_here
                else -> when (tile) { Tile.UP_NEXT -> R.string.off_calendar; Tile.DUE -> R.string.off_reminders; Tile.SLEEP -> R.string.off_sleep; Tile.ACTIVITY -> R.string.off_steps }
            }),
        )
        is Verdict.Next -> TileWords(clipped(verdict.event.title, 40), s(R.string.next_sentence, s(R.string.in_time, duration(verdict.minutesAway)), verdict.event.location?.let { clipped(it, 32) } ?: time(verdict.event.start, clock)))
        is Verdict.OnNow -> TileWords(clipped(verdict.event.title, 40), s(R.string.on_now_until, time(verdict.event.end, clock)))
        is Verdict.Free -> TileWords(s(R.string.free), s(if (verdict.nothingAllDay) R.string.nothing_on_calendar_today else R.string.nothing_else_today))
        is Verdict.Overdue -> TileWords(q(R.plurals.count_overdue, verdict.count), s(R.string.was_due, clipped(verdict.first.title, 32), dueWords(verdict.first, clock)))
        is Verdict.DueToday -> TileWords(q(R.plurals.count_today, verdict.count), s(R.string.is_due, clipped(verdict.first.title, 32), dueWords(verdict.first, clock)))
        Verdict.AllClear -> TileWords(s(R.string.all_clear), s(R.string.nothing_due_today))
        is Verdict.Slept -> TileWords(s(when (verdict.against) { Comparison.BELOW -> R.string.short_night; Comparison.ABOVE -> R.string.long_night; Comparison.USUAL -> R.string.rested }), sleepSentence(verdict.minutes, verdict.usual))
        Verdict.NoSleep -> TileWords(s(R.string.no_data), s(R.string.no_sleep_recorded))
        is Verdict.Steps -> TileWords(
            s(when (verdict.against) { Comparison.ABOVE -> R.string.ahead; Comparison.BELOW -> R.string.behind; Comparison.USUAL -> R.string.on_track; null -> R.string.so_far }),
            q(R.plurals.steps, verdict.count).let { steps ->
                when { verdict.usualByNow != null -> s(R.string.steps_by_now, steps, number(verdict.usualByNow)); verdict.usualDaily != null -> s(R.string.steps_a_day, steps, number(verdict.usualDaily)); else -> s(R.string.steps_today, steps) }
            },
        )
        Verdict.NoSteps -> TileWords(s(R.string.no_data), s(R.string.no_steps_recorded))
    }

    private fun dueWords(reminder: DayReminder, clock: Clock): String {
        val due = reminder.due ?: return s(R.string.phrase_today)
        return if (reminder.dueHasTime && clock.dayGap(due) == 0) s(R.string.phrase_at_time, time(due, clock)) else dayPhrase(due, clock)
    }

    private fun againstUsual(difference: Int) = if (isAboutUsual(difference)) s(R.string.about_usual) else s(if (difference < 0) R.string.under_usual else R.string.over_usual, duration(abs(difference)))
    fun sleepSentence(minutes: Int, usual: Int?) = if (usual == null) s(R.string.slept_last_night, duration(minutes)) else s(R.string.slept_against_usual, duration(minutes), againstUsual(minutes - usual))

    // The brief

    fun brief(snapshot: Snapshot, name: String, clock: Clock): String {
        val greeting = when (PartOfDay.of(clock.local.hour)) { PartOfDay.MORNING -> R.string.good_morning to R.string.good_morning_name; PartOfDay.AFTERNOON -> R.string.good_afternoon to R.string.good_afternoon_name; PartOfDay.EVENING -> R.string.good_evening to R.string.good_evening_name }
        val hello = name.trim().let { if (it.isEmpty()) s(greeting.first) else s(greeting.second, clipped(it, 32)) }
        return (listOf(hello) + briefSentences(snapshot, clock)).joinToString(" ")
    }

    /** The same without the hello, for a widget that is looked at twenty times a day. */
    fun briefBody(snapshot: Snapshot, clock: Clock): String = briefSentences(snapshot, clock).joinToString(" ")

    private fun briefSentences(snapshot: Snapshot, clock: Clock): List<String> = buildList {
        if (snapshot.calendar.isReadable) add(calendarSentence(snapshot, clock))
        joined(listOfNotNull(reminderClause(snapshot, clock), bodyClause(snapshot)))?.let(::add)
        if (isEmpty()) add(s(if (snapshot.hasAnything) R.string.nothing_to_report else R.string.connect_your_day))
    }

    private fun calendarSentence(s: Snapshot, clock: Clock): String {
        val current = s.current(clock.now)
        val next = s.next(clock.now)
        val today = next != null && clock.dayGap(next.start) == 0
        val tomorrow = next != null && clock.dayGap(next.start) == 1
        fun title(e: DayEvent) = clipped(e.title)
        return when {
            current != null && today -> s(R.string.brief_now_then, title(current), time(current.end, clock), title(next!!), time(next.start, clock))
            current != null && tomorrow -> s(R.string.brief_now_then_tomorrow, title(current), time(current.end, clock), title(next!!), time(next.start, clock))
            current != null -> s(R.string.brief_now_last, title(current), time(current.end, clock))
            today -> s(R.string.brief_next, title(next!!), time(next.start, clock))
            tomorrow -> s(if (s.hasNothingToday(clock)) R.string.brief_nothing_then_tomorrow else R.string.brief_done_then_tomorrow, title(next!!), time(next.start, clock))
            else -> s(if (s.hasNothingToday(clock)) R.string.nothing_on_calendar_today else R.string.brief_done)
        }
    }

    private fun reminderClause(snapshot: Snapshot, clock: Clock): String? {
        if (!snapshot.reminders.isReadable) return null
        val due = snapshot.dueToday(clock).size
        val late = snapshot.overdue(clock).size
        return when { due == 0 && late == 0 -> s(R.string.clause_nothing_due); late == 0 -> q(R.plurals.clause_due, due); due == 0 -> q(R.plurals.clause_overdue, late); else -> q(R.plurals.clause_due_and_overdue, due, number(due), number(late)) }
    }

    private fun bodyClause(snapshot: Snapshot): String? {
        if (!snapshot.health.isReadable) return null
        snapshot.sleptMinutes?.takeIf { it > 0 }?.let { slept -> return snapshot.usualSleepMinutes?.let { s(R.string.clause_slept_usual, duration(slept), againstUsual(slept - it)) } ?: s(R.string.clause_slept, duration(slept)) }
        return snapshot.steps?.let { s(R.string.clause_walked, q(R.plurals.steps, it)) }
    }

    private fun joined(clauses: List<String>): String? {
        if (clauses.isEmpty()) return null
        if (locale.language != "en") return clauses.joinToString(if (locale.language in listOf("zh", "ja")) "" else " ") { clause ->
            s(R.string.full_stop, clause.trimEnd('.', '。', '।').replaceFirstChar { it.titlecase(locale) })
        }
        return when (clauses.size) { 1 -> clauses[0]; 2 -> s(R.string.two_clauses, clauses[0], clauses[1]); else -> s(R.string.three_clauses, clauses[0], clauses[1], clauses[2]) }.replaceFirstChar { it.titlecase(locale) }.let { s(R.string.full_stop, it) }
    }

    /** For a lock screen, which is read by whoever holds the phone, so it counts things and names none of them. */
    fun briefNotification(snapshot: Snapshot, clock: Clock): String? {
        val calendar = if (!snapshot.calendar.isReadable) null else {
            val next = snapshot.next(clock.now)?.takeIf { clock.dayGap(it.start) == 0 }
            if (next != null) s(R.string.clause_next_event_at, time(next.start, clock)) else s(if (snapshot.hasNothingToday(clock)) R.string.clause_nothing_on else R.string.clause_nothing_else_on)
        }
        val slept = snapshot.sleptMinutes?.takeIf { snapshot.health.isReadable && it > 0 }?.let { s(R.string.clause_slept, duration(it)) }
        return joined(listOfNotNull(calendar, reminderClause(snapshot, clock), slept))
    }

    // Pages

    fun agendaSummary(agenda: DayAgenda, clock: Clock): String {
        if (agenda.leftToday > 0) {
            val left = q(R.plurals.events_left, agenda.leftToday)
            return if (agenda.runsPastMidnight) s(R.string.left_past_midnight, left) else s(R.string.left_free_after, left, time(agenda.freeAfter!!, clock))
        }
        val opening = s(if (agenda.hadNothing) R.string.nothing_on_calendar_today else R.string.nothing_else_today)
        val first = agenda.tomorrow.firstOrNull { !it.allDay } ?: return opening
        return s(R.string.tomorrow_starts, opening, time(first.start, clock))
    }

    fun reminderSummary(a: ReminderAgenda, clock: Clock): String = when {
        a.overdue.isNotEmpty() && a.today.isNotEmpty() -> s(R.string.overdue_and_today, number(a.overdue.size), number(a.today.size))
        a.overdue.isNotEmpty() -> s(R.string.overdue_only, number(a.overdue.size))
        a.today.isNotEmpty() -> a.today.first().let { if (it.dueHasTime) s(R.string.today_first_at, number(a.today.size), time(it.due!!, clock)) else s(R.string.today_only, number(a.today.size)) }
        a.later.isNotEmpty() -> q(R.plurals.nothing_today_more_later, a.later.size)
        else -> s(R.string.list_is_clear)
    }

    fun dueText(reminder: DayReminder, clock: Clock): String? {
        val due = reminder.due ?: return reminder.repeat?.let(::repeat)
        val day = day(due, clock)
        val time = if (reminder.dueHasTime) time(due, clock) else null
        val at = when { time == null -> day; clock.dayGap(due) == 0 -> time; else -> s(R.string.day_at_time, day, time) }
        return reminder.repeat?.let { s(R.string.dot_pair, at, repeat(it)) } ?: at
    }

    fun repeat(every: Repeat) = s(when (every) { Repeat.DAILY -> R.string.every_day; Repeat.WEEKDAYS -> R.string.every_weekday; Repeat.WEEKLY -> R.string.every_week; Repeat.MONTHLY -> R.string.every_month; Repeat.YEARLY -> R.string.every_year })
    fun eventDetail(event: DayEvent): String { val length = if (event.allDay) s(R.string.all_day) else duration(event.minutes); return event.location?.let { s(R.string.dot_pair, it, length) } ?: length }

    // Answers given by the phone itself

    fun answer(card: AnswerCard, clock: Clock): String = when (card) {
        is AnswerCard.Events -> if (card.total == 0) s(when (card.range) { CalendarRange.TODAY -> R.string.no_events_today; CalendarRange.TOMORROW -> R.string.no_events_tomorrow; CalendarRange.THIS_WEEK -> R.string.no_events_this_week; CalendarRange.NEXT_WEEK -> R.string.no_events_next_week })
            else q(when (card.range) { CalendarRange.TODAY -> R.plurals.events_today; CalendarRange.TOMORROW -> R.plurals.events_tomorrow; CalendarRange.THIS_WEEK -> R.plurals.events_this_week; CalendarRange.NEXT_WEEK -> R.plurals.events_next_week }, card.total)
        is AnswerCard.Reminders -> if (card.total == 0) s(when (card.filter) { ReminderFilter.OVERDUE -> R.string.nothing_overdue; ReminderFilter.TODAY -> R.string.none_due_today; ReminderFilter.TOMORROW -> R.string.none_due_tomorrow; ReminderFilter.THIS_WEEK -> R.string.none_due_this_week; ReminderFilter.ALL_OPEN -> R.string.no_open_reminders })
            else q(when (card.filter) { ReminderFilter.OVERDUE -> R.plurals.reminders_overdue; ReminderFilter.TODAY -> R.plurals.reminders_today; ReminderFilter.TOMORROW -> R.plurals.reminders_tomorrow; ReminderFilter.THIS_WEEK -> R.plurals.reminders_this_week; ReminderFilter.ALL_OPEN -> R.plurals.reminders_open }, card.total)
        is AnswerCard.Sleep -> card.lastNight?.let { sleepSentence(it, card.usual) } ?: s(R.string.no_sleep_recorded)
        is AnswerCard.Steps -> card.today?.let { today -> q(R.plurals.steps, today).let { steps -> card.usual?.let { s(R.string.steps_a_day, steps, number(it)) } ?: s(R.string.steps_today, steps) } } ?: s(R.string.no_steps_recorded)
        is AnswerCard.Measurement -> when {
            card.samples.isEmpty() -> s(R.string.dot_pair, metric(card.focus), s(R.string.no_data))
            card.focus == HealthFocus.WORKOUTS -> q(R.plurals.workouts, card.samples.size)
            else -> metric(card.focus)
        }
        is AnswerCard.Change -> change(card, clock)
    }

    fun metric(focus: HealthFocus) = s(when (focus) {
        HealthFocus.SLEEP -> R.string.tile_sleep; HealthFocus.STEPS -> R.string.steps_unit
        HealthFocus.RESTING_HEART -> R.string.resting_heart; HealthFocus.VARIABILITY -> R.string.heart_variability
        HealthFocus.WEIGHT -> R.string.weight; HealthFocus.WORKOUTS -> R.string.workouts_label
        HealthFocus.DISTANCE -> R.string.distance; HealthFocus.ENERGY -> R.string.active_energy
        HealthFocus.OXYGEN -> R.string.blood_oxygen; HealthFocus.BREATHS -> R.string.breaths
    })

    fun measurement(focus: HealthFocus, value: Double): String {
        val imperial = locale.country in listOf("US", "LR", "MM")
        val fmt = NumberFormat.getNumberInstance(locale).apply { maximumFractionDigits = 1 }
        return when (focus) {
            HealthFocus.WEIGHT -> if (imperial) "${fmt.format(value * 2.20462262)} lb" else "${fmt.format(value)} kg"
            HealthFocus.DISTANCE -> if (imperial) "${fmt.format(value / 1.609344)} mi" else "${fmt.format(value)} km"
            HealthFocus.WORKOUTS -> duration(value.toInt()); HealthFocus.ENERGY -> "${fmt.format(value)} kcal"
            HealthFocus.VARIABILITY -> "${fmt.format(value)} ms"; HealthFocus.OXYGEN -> "${fmt.format(value)}%"
            HealthFocus.RESTING_HEART, HealthFocus.BREATHS -> "${fmt.format(value)}/min"
            else -> fmt.format(value)
        }
    }

    fun change(card: AnswerCard.Change, clock: Clock): String {
        val title = card.title
        if (card.undone) return s(when (card.kind) { AnswerCard.Kind.REMINDER_ADDED -> R.string.undone_reminder; AnswerCard.Kind.EVENT_ADDED -> R.string.undone_event; AnswerCard.Kind.TICKED_OFF -> R.string.undone_tick }, title)
        val at = card.at
        val moment = if (at == null) null else if (card.hasTime) s(R.string.day_at_time, plainDay(at, clock), time(at, clock)) else plainDay(at, clock)
        val whenText = card.repeat?.let { every -> moment?.let { s(R.string.repeating_from, it, repeat(every)) } } ?: moment
        return when (card.kind) {
            AnswerCard.Kind.REMINDER_ADDED -> whenText?.let { s(if (card.moved && card.repeat == null) R.string.reminder_moved else R.string.reminder_set_for, title, it) } ?: s(R.string.reminder_set, title)
            AnswerCard.Kind.EVENT_ADDED -> s(R.string.event_added, title, whenText.orEmpty(), duration(card.minutes ?: 0))
            AnswerCard.Kind.TICKED_OFF -> s(R.string.ticked_off, title)
        }
    }

    fun range(range: CalendarRange) = s(when (range) { CalendarRange.TODAY -> R.string.today; CalendarRange.TOMORROW -> R.string.tomorrow; CalendarRange.THIS_WEEK -> R.string.this_week; CalendarRange.NEXT_WEEK -> R.string.next_week })
    fun filter(filter: ReminderFilter) = s(when (filter) { ReminderFilter.OVERDUE -> R.string.overdue; ReminderFilter.TODAY -> R.string.due_today; ReminderFilter.TOMORROW -> R.string.due_tomorrow; ReminderFilter.THIS_WEEK -> R.string.due_this_week; ReminderFilter.ALL_OPEN -> R.string.open_reminders })
    fun events(n: Int) = q(R.plurals.events, n)
    fun reminders(n: Int) = q(R.plurals.reminders, n)

    fun source(source: Source) = s(when (source) { Source.CALENDAR -> R.string.calendar; Source.REMINDERS -> R.string.reminders; Source.HEALTH -> R.string.health })
    fun yourSource(source: Source) = s(when (source) { Source.CALENDAR -> R.string.your_calendar; Source.REMINDERS -> R.string.your_reminders; Source.HEALTH -> R.string.your_health })

    // Routines

    fun templateTitle(template: RoutineTemplate) = s(when (template) { RoutineTemplate.MORNING_BRIEF -> R.string.morning_brief; RoutineTemplate.EVENING_WRAP_UP -> R.string.evening_wrap_up; RoutineTemplate.OVERDUE_NUDGE -> R.string.overdue_nudge; RoutineTemplate.WEEKLY_REVIEW -> R.string.weekly_review })
    /** Empty is the stored default title. Older English templates kept the original title verbatim. */
    fun display(routine: Routine): Routine {
        val template = routine.template ?: RoutineTemplate.entries.firstOrNull { it.originalTitle == routine.title && it.work == routine.work } ?: return routine
        val title = if (routine.title.isBlank() || routine.title == template.originalTitle && routine.work == template.work) templateTitle(template) else routine.title
        return routine.copy(title = title, template = template)
    }
    fun templateBlurb(template: RoutineTemplate) = s(when (template) { RoutineTemplate.MORNING_BRIEF -> R.string.morning_brief_blurb; RoutineTemplate.EVENING_WRAP_UP -> R.string.evening_wrap_up_blurb; RoutineTemplate.OVERDUE_NUDGE -> R.string.overdue_nudge_blurb; RoutineTemplate.WEEKLY_REVIEW -> R.string.weekly_review_blurb })

    /** The days in the phone's own order, so a week that starts on Sunday reads that way. */
    fun week(): List<DayOfWeek> = java.time.temporal.WeekFields.of(locale).firstDayOfWeek.let { first -> (0L until 7L).map { first.plus(it) } }

    fun days(days: Set<DayOfWeek>): String {
        if (days.isEmpty()) return s(R.string.no_days_chosen)
        if (days == WORKDAYS) return s(R.string.weekdays)
        if (days == WEEKEND) return s(R.string.weekends)
        if (days.size == 7) return s(R.string.every_day_title)
        val week = week()
        val chosen = week.filter { it in days }
        val start = week.indexOf(chosen.first())
        fun short(day: DayOfWeek) = weekday(day, TextStyle.SHORT_STANDALONE)
        if (chosen.size >= 3 && week.subList(start, minOf(start + chosen.size, 7)) == chosen) return s(R.string.day_range, short(chosen.first()), short(chosen.last()))
        if (locale.language != "en") return android.icu.text.ListFormatter.getInstance(locale).format(chosen.map(::short))
        return if (chosen.size == 1) short(chosen[0]) else s(R.string.list_and, chosen.dropLast(1).joinToString(", ") { short(it) }, short(chosen.last()))
    }

    fun recurrence(repeats: Recurrence, today: LocalDate): String = when (repeats) {
        is Recurrence.Weekly -> days(repeats.days)
        is Recurrence.Monthly -> s(when { repeats.day <= 28 -> R.string.monthly_on; repeats.skipsShortMonths -> R.string.monthly_on_or_skip; else -> R.string.monthly_on_or_last }, ordinal(repeats.day))
        is Recurrence.Once -> day(LocalDate.ofEpochDay(repeats.epochDay), today)
    }

    fun ordinal(n: Int): String = android.icu.text.MessageFormat("{0,ordinal}", locale).format(arrayOf<Any>(n))
    fun recurrenceAt(routine: Routine, today: LocalDate): String = s(R.string.day_at_time, recurrence(routine.repeats, today), time(routine.time))
    /** "today at 7:30 AM", for the middle of a sentence. */
    fun moment(at: Long, clock: Clock): String = s(R.string.day_at_time, dayPhrase(at, clock), time(at, clock))

    fun purpose(work: Work): String = when (work) {
        Work.Brief -> s(R.string.purpose_brief)
        is Work.Question -> s(R.string.purpose_question)
        is Work.Events -> s(if (work.evenWhenEmpty) R.string.purpose_check_always else R.string.purpose_check, s(when (work.range) { CalendarRange.TODAY -> R.string.look_events_today; CalendarRange.TOMORROW -> R.string.look_events_tomorrow; CalendarRange.THIS_WEEK -> R.string.look_events_this_week; CalendarRange.NEXT_WEEK -> R.string.look_events_next_week }))
        is Work.Reminders -> s(if (work.evenWhenEmpty) R.string.purpose_check_always else R.string.purpose_check, s(when (work.filter) { ReminderFilter.OVERDUE -> R.string.look_overdue; ReminderFilter.TODAY -> R.string.look_due_today; ReminderFilter.TOMORROW -> R.string.look_due_tomorrow; ReminderFilter.THIS_WEEK -> R.string.look_due_this_week; ReminderFilter.ALL_OPEN -> R.string.look_all_open }))
    }

    fun nothingFound(work: Work): String = when (work) { is Work.Events -> answer(AnswerCard.Events(work.range, emptyList()), Clock(0, java.time.ZoneOffset.UTC)); is Work.Reminders -> answer(AnswerCard.Reminders(work.filter, emptyList()), Clock(0, java.time.ZoneOffset.UTC)); Work.Brief -> s(R.string.ready_on_today); is Work.Question -> s(R.string.nothing_to_report_routine) }

    fun eventList(range: CalendarRange, events: List<DayEvent>, clock: Clock): String = (listOf(answer(AnswerCard.Events(range, events.take(LINES), events.size), clock)) +
        events.take(LINES).map { s(R.string.list_line, if (it.allDay) s(R.string.dot_pair, day(it.start, clock), s(R.string.all_day)) else s(R.string.day_at_time, day(it.start, clock), time(it.start, clock)), it.title) } + more(events.size)).joinToString("\n")
    fun reminderList(filter: ReminderFilter, found: List<DayReminder>, clock: Clock): String = (listOf(answer(AnswerCard.Reminders(filter, found.take(LINES), found.size), clock)) +
        found.take(LINES).map { r -> r.due?.let { s(R.string.list_line, r.title, s(R.string.due_when, dueWords(r, clock))) } ?: s(R.string.list_line, r.title, s(R.string.no_due_date)) } + more(found.size)).joinToString("\n")
    private fun more(total: Int) = listOfNotNull((total - LINES).takeIf { it > 0 }?.let { s(R.string.and_more, number(it)) })

    data class RunWords(val text: String, val isTrouble: Boolean)
    fun run(run: RoutineRun, routine: Routine): RunWords = when (run.outcome) {
        RoutineRun.Outcome.DONE -> RunWords(run.text.ifBlank { s(R.string.nothing_to_say) }, false)
        RoutineRun.Outcome.NOTHING -> RunWords(nothingFound(routine.work), false)
        RoutineRun.Outcome.CANNOT_READ -> RunWords(s(R.string.routine_cannot_read), true)
        RoutineRun.Outcome.NO_BRAIN -> RunWords(s(R.string.routine_no_brain), true)
        RoutineRun.Outcome.FAILED -> RunWords(s(R.string.routine_failed), true)
    }

    fun briefReady(routine: Routine) = when (routine.template) { RoutineTemplate.MORNING_BRIEF -> s(R.string.morning_brief_ready); RoutineTemplate.EVENING_WRAP_UP -> s(R.string.evening_brief_ready); else -> s(R.string.routine_ready, routine.title) }

    /** One line of it, cut at a word. */
    fun preview(text: String, limit: Int = 90): String = clipped(text.lines().map { it.trim() }.filter { it.isNotEmpty() }.joinToString(" · "), limit)

    // Trouble

    fun download(error: DownloadError, size: String = ""): String = s(when (error) {
        DownloadError.OFFLINE -> R.string.download_offline; DownloadError.INTERRUPTED -> R.string.download_interrupted; DownloadError.NEEDS_ACCOUNT -> R.string.download_needs_account; DownloadError.NOT_FOUND -> R.string.download_not_found
        DownloadError.SERVER -> R.string.download_server; DownloadError.NO_SPACE -> R.string.download_no_space; DownloadError.TOO_BIG -> R.string.too_big; DownloadError.INCOMPLETE, DownloadError.DAMAGED -> R.string.download_damaged
    })
    fun load(failure: LoadFailure) = s(when (failure) { LoadFailure.OUT_OF_MEMORY -> R.string.load_memory; LoadFailure.FILE_MISSING -> R.string.load_missing; LoadFailure.UNSUPPORTED -> R.string.load_unsupported; LoadFailure.OTHER -> R.string.load_other })
    fun reply(failure: ReplyFailure) = s(when (failure) { ReplyFailure.TOO_LONG -> R.string.reply_too_long; ReplyFailure.BRAIN_GONE -> R.string.reply_brain_gone; ReplyFailure.OUT_OF_MEMORY -> R.string.reply_memory; ReplyFailure.NO_WORDS, ReplyFailure.OTHER -> R.string.reply_failed })
    fun bytes(n: Long): String = if (n >= 1_000_000_000) s(R.string.gigabytes, NumberFormat.getNumberInstance(locale).apply { maximumFractionDigits = 2 }.format(n / 1e9)) else if (n >= 1_000_000) s(R.string.megabytes, number((n / 1_000_000).toInt())) else s(R.string.kilobytes, number((n / 1000).toInt()))
    fun compact(n: Int): String = when { n >= 1_000_000 -> s(R.string.millions, NumberFormat.getNumberInstance(locale).apply { maximumFractionDigits = 1 }.format(n / 1e6)); n >= 1000 -> s(R.string.thousands, NumberFormat.getNumberInstance(locale).apply { maximumFractionDigits = if (n < 10_000) 1 else 0 }.format(n / 1e3)); else -> number(n) }

    private companion object { const val LINES = 5 }
}
