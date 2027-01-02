package dev.pocketd.app

import android.content.Intent
import dev.pocketd.app.data.CalendarSource
import dev.pocketd.app.data.HealthSource
import dev.pocketd.app.domain.brain.ModelCatalog
import dev.pocketd.app.domain.day.DayEvent
import dev.pocketd.app.domain.day.HealthFocus
import dev.pocketd.app.domain.day.Repeat
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId

/**
 * Extras for trying the app from a shell, in debug builds only:
 *   intro=false          skip the first run            open=you/brain   go straight to a page
 *   demo=true            an invented day               pro=true|false   Pocketd Pro, whatever Google Play says
 *   adopt=gemma-4-e2b    list a model file already copied into no_backup/models
 *   serve=true|false     the other-devices switch      hub=http://…     fetch brains from somewhere else
 *   name=Sam             what the brief calls you
 */
object DebugLaunch {
    fun apply(graph: AppGraph, intent: Intent): String? {
        val extras = intent.extras ?: return null
        fun flag(name: String) = if (extras.containsKey(name)) extras.getBoolean(name) else null
        extras.getString("hub")?.let { graph.hub = it }
        extras.getString("name")?.let { graph.prefs.name.value = it }
        flag("intro")?.let { graph.prefs.introDone.value = !it }
        flag("pro")?.let { graph.pro.force(it) }
        extras.getString("adopt")?.split(',')?.forEach { id -> ModelCatalog.find(id)?.let { graph.store.adopt(it, graph.store.file(it)) } }
        extras.getString("adopt")?.substringBefore(',')?.let { graph.device.brain.value = it }
        if (flag("demo") == true) demo(graph)
        flag("serve")?.let { if (it) graph.serving.turnOn() else graph.serving.turnOff() }
        return extras.getString("open")
    }

    private fun demo(graph: AppGraph) {
        val code = graph.words.language?.code
        val day = code?.let { language -> javaClass.getResourceAsStream("/sample-days.txt")?.bufferedReader()?.useLines { lines -> lines.firstOrNull { it.startsWith("$language|") }?.split('|')?.drop(1) } }
        if (day != null && graph.prefs.name.value.isEmpty()) graph.prefs.name.value = day[0]
        graph.calendar = DemoCalendar(graph, day)
        graph.health = DemoHealth(graph)
        graph.prefs.calendarOn.value = true
        graph.prefs.healthOn.value = true
        runBlocking {
            if (graph.dayDb.dao().reminderCount() == 0) {
                val clock = graph.clock()
                fun at(days: Long, hour: Int) = clock.millis(clock.today.plusDays(days).atTime(hour, 0))
                graph.reminders.add(day?.get(7) ?: "Submit expenses", at(-1, 0), false, null)
                graph.reminders.add(day?.get(6) ?: "Water the plants", at(0, 18), true, Repeat.WEEKLY)
                if (day == null) {
                    graph.reminders.add("Book the vet", at(0, 0), false, null)
                    graph.reminders.add("Call Mum", at(2, 19), true, null)
                    graph.reminders.add("Renew the passport", null, false, null)
                }
            }
        }
        graph.scope.launch { graph.today.refresh() }
    }
}

private class DemoCalendar(private val graph: AppGraph, private val sample: List<String>?) : CalendarSource(graph.app) {
    private val added = mutableListOf<DayEvent>()
    override val isGranted get() = true
    override suspend fun hasCalendar() = true

    override suspend fun events(from: Long, to: Long): List<DayEvent> {
        val clock = graph.clock()
        fun event(id: Long, title: String, day: Long, hour: Int, minute: Int, minutes: Int, place: String? = null) = clock.millis(clock.today.plusDays(day).atTime(LocalTime.of(hour, minute))).let { DayEvent(id, title, it, it + minutes * 60_000L, false, place) }
        val allDay = clock.startOf(clock.today.plusDays(1))
        val examples = if (sample != null) listOf(
            event(1, sample[1], 0, 9, 0, 30), event(2, sample[2], 0, 13, 0, 60), event(3, sample[3], 0, 16, 30, 45),
            event(4, sample[4], 1, 10, 0, 60), event(5, sample[5], 1, 18, 30, 90),
        ) else listOf(
            event(1, "Lunch with Priya", 0, 13, 0, 60, "The Arches"), event(2, "Dentist", 0, 16, 30, 45, "Park Street"), event(3, "Dinner at Nani’s", 0, 20, 30, 120),
            event(4, "Design review", 1, 10, 0, 60, "Room B"), event(5, "Yoga", 1, 18, 30, 90), DayEvent(6, "Rahul’s birthday", allDay, clock.startOf(clock.today.plusDays(2)), true), event(7, "Train to Pune", 3, 7, 15, 190, "Platform 4"),
        )
        return (examples + added).filter { it.end > from && it.start < to }.sortedBy { it.start }
    }

    override suspend fun add(title: String, start: Long, minutes: Int, repeat: Repeat?): Long { val id = 100L + added.size; added += DayEvent(id, title, start, start + minutes * 60_000L); return id }
    override suspend fun remove(id: Long) = added.removeAll { it.id == id }
}

private class DemoHealth(graph: AppGraph) : HealthSource(graph.app) {
    override val availability get() = Availability.READY
    override suspend fun granted() = HealthFocus.entries.map(::permission).toSet()
    override suspend fun samples(focus: HealthFocus, clock: dev.pocketd.app.domain.day.Clock): List<dev.pocketd.app.domain.day.AnswerCard.Sample> {
        val value = when (focus) {
            HealthFocus.WEIGHT -> 69.5; HealthFocus.RESTING_HEART -> 62.0; HealthFocus.VARIABILITY -> 45.0
            HealthFocus.WORKOUTS -> 46.0; HealthFocus.DISTANCE -> 3.7; HealthFocus.ENERGY -> 240.0
            HealthFocus.OXYGEN -> 98.0; HealthFocus.BREATHS -> 16.0; else -> return emptyList()
        }
        return listOf(dev.pocketd.app.domain.day.AnswerCard.Sample(clock.now, value))
    }
    override suspend fun nights(today: LocalDate, days: Int, zone: ZoneId) = listOf(396, 442, 418, 431, 387, 455, 425, 410, 436, 428, 402, 447, 419, 433).mapIndexed { i, minutes -> today.minusDays(i.toLong()) to minutes }.toMap().toSortedMap()
    override suspend fun steps(today: LocalDate, days: Int, zone: ZoneId): Map<LocalDate, IntArray> {
        val shape = intArrayOf(0, 0, 0, 0, 0, 0, 120, 640, 980, 410, 260, 330, 720, 540, 280, 300, 410, 860, 1140, 620, 240, 130, 40, 0)
        val hour = LocalTime.now(zone).hour
        return (0..13).associate { back -> today.minusDays(back.toLong()) to IntArray(24) { if (back == 0 && it > hour) 0 else shape[it] * (if (back == 0) 118 else 88 + back * 13 % 31) / 100 } }.toSortedMap()
    }
}
