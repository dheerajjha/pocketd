package dev.pocketd.app.state

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Intent
import android.os.Build
import dev.pocketd.app.AppGraph
import dev.pocketd.app.data.Diagnostics.What
import dev.pocketd.app.data.ReminderRow
import dev.pocketd.app.domain.day.DayReminder
import dev.pocketd.app.domain.day.Repeat
import dev.pocketd.app.domain.day.WriteCommand
import dev.pocketd.app.domain.day.plain
import dev.pocketd.app.notify.AlarmReceiver
import dev.pocketd.app.notify.Notifications
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId
import java.util.UUID

/** Pocketd's own list. Android has no shared one to read or write, so what is asked for here lives here and rings from here. */
class Reminders(private val graph: AppGraph) {
    private val dao by lazy { graph.dayDb.dao() }
    private val alarms = graph.app.getSystemService(AlarmManager::class.java)
    private val ringing = Mutex()

    /** Where the phone is, looked at again whenever it could have moved. */
    private val zone = MutableStateFlow(ZoneId.systemDefault())

    /** Null until the list has been read once. */
    val open: StateFlow<List<DayReminder>?> = combine(flow { emitAll(dao.openReminders()) }, zone) { rows, zone -> rows.map { it.reminder(zone) } }.stateIn(graph.scope, SharingStarted.Eagerly, null)

    suspend fun openNow(): List<DayReminder> = graph.clock().zone.let { zone -> dao.openNow().map { it.reminder(zone) } }

    /** Returned only once it can be read back, because the reply says it was saved. */
    suspend fun add(title: String, due: Long?, hasTime: Boolean, repeat: Repeat?): DayReminder? {
        val clock = graph.clock()
        val row = ReminderRow.of(DayReminder(UUID.randomUUID().toString(), plain(title, LONGEST_TITLE), due, hasTime, repeat), clock.zone, clock.now)
        if (runCatching { dao.save(row) }.isFailure) return null
        graph.prefs.remindersUsed.value = true
        changed()
        return dao.reminder(row.id)?.reminder(clock.zone)
    }

    suspend fun change(id: String, title: String, due: Long?, hasTime: Boolean, repeat: Repeat?): Boolean {
        val row = dao.reminder(id)?.takeIf { it.completedAt == null } ?: return false
        val clock = graph.clock()
        // The day it is really meant for survives a change to its words, while it is still sitting on a short month's last one.
        val edited = ReminderRow.of(DayReminder(id, plain(title, LONGEST_TITLE), due, hasTime, repeat), clock.zone, row.createdAt)
        dao.save(if (edited.due == row.due && edited.repeat == row.repeat) edited.copy(monthDay = row.monthDay) else edited)
        Notifications.cancelReminder(graph.app, id)
        changed()
        return true
    }

    /** A repeating one moves on to its next date instead of leaving the list. */
    suspend fun tick(id: String): DayReminder? {
        val row = dao.reminder(id)?.takeIf { it.completedAt == null } ?: return null
        val clock = graph.clock()
        val due = row.dueAt
        val every = row.every
        dao.save(
            if (due != null && every != null) row.copy(due = every.next(due, row.monthDay ?: due.dayOfMonth, clock.local).toString(), movedFrom = row.due, snoozedUntil = null)
            else row.copy(completedAt = clock.now, snoozedUntil = null),
        )
        Notifications.cancelReminder(graph.app, id)
        changed()
        return row.reminder(clock.zone)
    }

    suspend fun untick(id: String): Boolean {
        val row = dao.reminder(id) ?: return false
        dao.save(if (row.movedFrom != null && row.completedAt == null) row.copy(due = row.movedFrom, movedFrom = null) else if (row.completedAt != null) row.copy(completedAt = null) else return false)
        changed()
        return true
    }

    suspend fun delete(id: String): DayReminder? {
        val row = dao.reminder(id) ?: return null
        dao.deleteReminder(id)
        Notifications.cancelReminder(graph.app, id)
        changed()
        return row.reminder(graph.clock().zone)
    }

    suspend fun restore(reminder: DayReminder) {
        val clock = graph.clock()
        dao.save(ReminderRow.of(reminder, clock.zone, clock.now))
        changed()
    }

    suspend fun snooze(id: String) {
        val row = dao.reminder(id)?.takeIf { it.completedAt == null } ?: return
        dao.save(row.copy(snoozedUntil = System.currentTimeMillis() + SNOOZE_MILLIS))
        Notifications.cancelReminder(graph.app, id)
        changed()
    }

    /** Only a whole title can select a reminder. The user can pick among duplicate titles on the card. */
    suspend fun matching(words: String): List<DayReminder> {
        val want = WriteCommand.titleKey(words)
        return openNow().filter { want.isNotEmpty() && WriteCommand.titleKey(it.title) == want }.sortedBy { it.due ?: Long.MAX_VALUE }
    }

    private suspend fun changed() {
        ring()
        graph.today.reminderChanged()
    }

    // Ringing

    /** Whether Android will ring on the minute. Without it a reminder can arrive a few minutes late, and still arrives. */
    val ringsOnTime get() = Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()

    /**
     * Tells of everything that has come due since the last look, then sets one alarm for whatever is next. Being the same
     * step for an alarm, a restart, an update and a changed clock, none of them can leave a reminder silent.
     */
    suspend fun ring() = ringing.withLock {
        val clock = graph.clock()
        val wall = clock.local
        zone.value = clock.zone
        // Dates are compared as the wall clock says them. After a flight east it has jumped over some, and those ring now rather than never.
        val last = graph.device.lastRing
        val lastAt = last?.first?.takeIf { it <= clock.now } ?: clock.now
        val lastWall = last?.second?.takeIf { it <= wall } ?: wall
        val rows = dao.openNow()
        rows.filter { row -> row.snoozedUntil?.let { it > lastAt && it <= clock.now } ?: ringsAt(row)?.let { it > lastWall && it <= wall } ?: false }
            .map { it.reminder(clock.zone) }.forEach { Notifications.reminder(graph.app, it, graph.words.dueText(it, clock)) }
        graph.device.lastRing = clock.now to wall
        dao.forgetDone(clock.now - KEEP_DONE_MILLIS)
        set(rows.mapNotNull { row -> row.snoozedUntil ?: ringsAt(row)?.let(clock::millis) }.filter { it > clock.now }.minOrNull())
    }

    /** A day with no time rings at nine: early enough to do something about it, and not at midnight. */
    private fun ringsAt(row: ReminderRow): LocalDateTime? = row.dueAt?.let { if (row.dueHasTime) it else it.toLocalDate().atTime(ALL_DAY_TIME) }

    private fun set(next: Long?) {
        val intent = PendingIntent.getBroadcast(graph.app, 1, Intent(graph.app, AlarmReceiver::class.java).setAction(AlarmReceiver.REMINDERS), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        if (next == null) return alarms.cancel(intent)
        if (ringsOnTime) runCatching { alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, intent) }.onSuccess { graph.diagnostics.note(What.ALARM, "reminder exact"); return }
        alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, intent)
        graph.diagnostics.note(What.ALARM, "reminder")
    }

    private companion object {
        val ALL_DAY_TIME: LocalTime = LocalTime.of(9, 0)
        const val SNOOZE_MILLIS = 60 * 60_000L
        const val KEEP_DONE_MILLIS = 30 * 86_400_000L
        const val LONGEST_TITLE = 1_000
    }
}
