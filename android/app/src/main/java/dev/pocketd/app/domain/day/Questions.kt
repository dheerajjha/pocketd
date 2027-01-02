package dev.pocketd.app.domain.day

import dev.pocketd.app.domain.chat.Source

/** One look at the phone, asked for by a question. */
sealed interface Read {
    val source: Source
    data class Calendar(val range: CalendarRange) : Read { override val source get() = Source.CALENDAR }
    data class Reminders(val filter: ReminderFilter) : Read { override val source get() = Source.REMINDERS }
    data class Health(val focus: HealthFocus) : Read { override val source get() = Source.HEALTH }
}

/** What a question needs from the phone. */
sealed interface QuestionPlan {
    /** The whole question is a list, so the phone answers it itself and no brain gets the chance to misread it. */
    data class Direct(val read: Read) : QuestionPlan
    /** A brain answers, with these looked up first and put in front of it. */
    data class Grounded(val reads: List<Read>) : QuestionPlan
    data object Chat : QuestionPlan
}

/**
 * Decides what to look up from the words alone. Asking a brain which parts of somebody's day to open would cost seconds
 * and put a sentence anybody could have written in charge of it. The words here are English; AskLanguage routes
 * supported languages through the same grammar without changing the question shown to a person or brain.
 */
object Questions {
    private val calendarStems = listOf("calendar", "meeting", "appointment", "schedul", "agenda", "diary", "booked", "booking")
    private val reminderStems = listOf("remind", "todo", "errand", "grocer", "shopping", "deadline", "overdue")
    private val healthStems = listOf("sleep", "slept", "workout", "exercis", "fitness", "weigh", "calorie")
    // Each of these opens a word that means something else (list, listen; step, Stephen), so only the whole word counts.
    private val calendarWords = setOf("event", "events", "free", "meet", "plan", "plans", "planned", "busy", "invite", "invites", "invited", "invitation")
    private val reminderWords = setOf("list", "lists", "due", "task", "tasks", "chore", "chores")
    private val healthWords = setOf("active", "activity", "step", "steps", "walk", "walks", "walked", "walking", "rested", "tired", "heart", "hrv", "pulse", "respiratory", "oxygen", "distance")
    private val temporal = setOf("today", "tonight", "tomorrow", "yesterday", "week", "weeks", "weekend", "morning", "afternoon", "evening", "upcoming")
    private val possessives = setOf("my", "mine", "our", "ours")
    private val pronouns = setOf("i", "me", "we", "us", "myself", "ourselves")
    private val openers = setOf("what", "whats", "when", "where", "which", "who", "how", "do", "does", "did", "is", "are", "am", "was", "were", "can", "could", "should", "will", "have", "has", "any", "anything")
    private val dayMarkers = setOf("my", "today", "tonight", "tomorrow", "yesterday", "week", "weekend", "morning", "afternoon", "evening", "any", "anything", "overdue") + setOf("monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday")
    private val aboutMe = Regex("\\b(?:am i|was i|did i|have i|do i have|i have|i got|are we|do we have)\\b")

    fun tokens(text: String) = text.lowercase().split(Regex("[^\\p{L}\\p{N}]+")).filter { it.isNotEmpty() }

    /** Which sources the words name, most strongly first. A time word on its own names none. */
    fun named(text: String): List<Source> {
        val words = tokens(text)
        fun score(stems: List<String>, whole: Set<String>) = words.sumOf { word -> stems.count { word.startsWith(it) } + (if (word in whole) 1 else 0) }
        return listOf(Source.CALENDAR to score(calendarStems, calendarWords), Source.REMINDERS to score(reminderStems, reminderWords), Source.HEALTH to score(healthStems, healthWords))
            .filter { it.second > 0 }.sortedByDescending { it.second }.map { it.first }
    }

    /** Whether it is about the asker's own day. "Help me plan a party" names a plan and is a chat. */
    fun isAboutTheirDay(text: String) = tokens(text).let { words -> words.any { it in dayMarkers } || aboutMe.containsMatchIn(words.joinToString(" ")) }

    private fun isQuestion(text: String, words: List<String>) = text.trim().endsWith("?") || words.firstOrNull() in openers

    fun plan(text: String): QuestionPlan {
        direct(text)?.let { return QuestionPlan.Direct(it) }
        val words = tokens(text)
        if (words.isEmpty()) return QuestionPlan.Chat
        val sources = named(text)
        if (sources.isNotEmpty()) return if (isAboutTheirDay(text) && (isQuestion(text, words) || words.any { it in possessives })) QuestionPlan.Grounded(sources.flatMap { reads(it, words) }) else QuestionPlan.Chat
        // Nothing was named, so it has to sound like a question about them: "do I have anything on", "sort my day out".
        val personal = "day" in words && words.any { it in possessives } || isQuestion(text, words) && words.any { it in pronouns || it in possessives } && words.any { it in temporal || it == "on" || it == "next" || it == "now" }
        return if (personal) QuestionPlan.Grounded(listOf(Source.CALENDAR, Source.REMINDERS).flatMap { reads(it, words) }) else QuestionPlan.Chat
    }

    private fun reads(source: Source, words: List<String>): List<Read> {
        val nextWeek = words.zipWithNext().any { it == ("next" to "week") }
        return when (source) {
            Source.CALENDAR -> listOf(Read.Calendar(when {
                nextWeek -> CalendarRange.NEXT_WEEK
                words.any { it in weekWords } -> CalendarRange.THIS_WEEK
                "tomorrow" in words -> CalendarRange.TOMORROW
                else -> CalendarRange.TODAY
            }))
            Source.REMINDERS -> listOf(Read.Reminders(when {
                "overdue" in words || "late" in words -> ReminderFilter.OVERDUE
                "tomorrow" in words -> ReminderFilter.TOMORROW
                words.any { it in weekWords } -> ReminderFilter.THIS_WEEK
                "today" in words || "tonight" in words -> ReminderFilter.TODAY
                else -> ReminderFilter.ALL_OPEN
            }))
            Source.HEALTH -> {
                val sleep = words.any { w -> w.startsWith("sleep") || w.startsWith("slept") || w == "rested" || w == "tired" }
                val metric = when {
                    "hrv" in words || "variability" in words -> HealthFocus.VARIABILITY
                    "heart" in words || "pulse" in words -> HealthFocus.RESTING_HEART
                    words.any { it.startsWith("weigh") } -> HealthFocus.WEIGHT
                    "oxygen" in words -> HealthFocus.OXYGEN
                    "respiratory" in words -> HealthFocus.BREATHS
                    "distance" in words || "far" in words -> HealthFocus.DISTANCE
                    words.any { it.startsWith("calorie") } -> HealthFocus.ENERGY
                    words.any { it.startsWith("workout") } -> HealthFocus.WORKOUTS
                    else -> null
                }
                if (metric != null) return listOfNotNull(Read.Health(HealthFocus.SLEEP).takeIf { sleep }, Read.Health(metric))
                val moving = words.any { w -> w in healthWords && w != "rested" && w != "tired" || w.startsWith("exercis") || w.startsWith("workout") || w.startsWith("fitness") }
                listOfNotNull(Read.Health(HealthFocus.SLEEP).takeIf { sleep }, Read.Health(HealthFocus.STEPS).takeIf { moving || !sleep })
            }
        }
    }

    private val weekWords = setOf("week", "weekend", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday")

    private val exact: Map<String, Read> = buildMap {
        val ranges = mapOf("today" to CalendarRange.TODAY, "tomorrow" to CalendarRange.TOMORROW, "this week" to CalendarRange.THIS_WEEK, "next week" to CalendarRange.NEXT_WEEK)
        for ((name, range) in ranges) for (opener in listOf("whats on", "whats on my calendar", "whats on my schedule", "show my calendar", "show me my calendar", "what do i have on my calendar", "what have i got on", "what do i have", "what do i have on"))
            put("$opener $name", Read.Calendar(range))
        val filters = mapOf("today" to ReminderFilter.TODAY, "tomorrow" to ReminderFilter.TOMORROW, "this week" to ReminderFilter.THIS_WEEK)
        for ((name, filter) in filters) for (opener in listOf("whats due", "anything due", "what reminders are due", "what reminders do i have due", "what is due")) put("$opener $name", Read.Reminders(filter))
        for (q in listOf("whats on my calendar", "what does my day look like", "whats next", "whats up next")) put(q, Read.Calendar(CalendarRange.TODAY))
        put("what does my week look like", Read.Calendar(CalendarRange.THIS_WEEK))
        for (q in listOf("anything overdue", "whats overdue", "any overdue reminders", "is anything overdue")) put(q, Read.Reminders(ReminderFilter.OVERDUE))
        for (q in listOf("show my reminders", "show me my reminders", "what are my reminders", "whats on my list")) put(q, Read.Reminders(ReminderFilter.ALL_OPEN))
        for (q in listOf("how did i sleep", "how did i sleep last night", "how long did i sleep", "how long did i sleep last night")) put(q, Read.Health(HealthFocus.SLEEP))
        for (q in listOf("how active have i been", "how active was i today", "how many steps today", "how many steps have i done", "how many steps have i done today", "how many steps have i walked today")) put(q, Read.Health(HealthFocus.STEPS))
        for ((focus, nouns) in mapOf(
            HealthFocus.RESTING_HEART to listOf("resting heart rate", "resting pulse"), HealthFocus.VARIABILITY to listOf("heart rate variability", "hrv"),
            HealthFocus.WEIGHT to listOf("weight"), HealthFocus.OXYGEN to listOf("blood oxygen", "oxygen saturation"), HealthFocus.BREATHS to listOf("respiratory rate"),
            HealthFocus.DISTANCE to listOf("distance today"), HealthFocus.ENERGY to listOf("active calories today"), HealthFocus.WORKOUTS to listOf("workouts", "recent workouts"),
        )) for (noun in nouns) for (lead in listOf("whats my", "show my", "my")) put("$lead $noun", Read.Health(focus))
        put("how much do i weigh", Read.Health(HealthFocus.WEIGHT))
        put("how far have i walked today", Read.Health(HealthFocus.DISTANCE))
    }

    /** Only the whole of a known question. One more word can change what is being asked, and then it belongs to the brain. */
    fun direct(text: String): Read? {
        val words = text.lowercase().replace(Regex("['’]"), "").split(Regex("[^\\p{L}\\p{N}]+")).filter { it.isNotEmpty() }
        val joined = (if (words.take(2) == listOf("what", "is")) listOf("whats") + words.drop(2) else words).joinToString(" ")
        return exact[joined]
    }
}
