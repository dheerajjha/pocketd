package dev.pocketd.app.data

import android.Manifest
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.provider.CalendarContract.Calendars
import android.provider.CalendarContract.Events
import android.provider.CalendarContract.Instances
import dev.pocketd.app.domain.day.DayEvent
import dev.pocketd.app.domain.day.Repeat
import dev.pocketd.app.domain.day.plain
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset

/** The phone's own calendars, through the provider every calendar app writes to. */
open class CalendarSource(private val context: Context) {
    val permissions = arrayOf(Manifest.permission.READ_CALENDAR, Manifest.permission.WRITE_CALENDAR)
    open val isGranted get() = context.checkSelfPermission(Manifest.permission.READ_CALENDAR) == PackageManager.PERMISSION_GRANTED
    private val mayWrite get() = context.checkSelfPermission(Manifest.permission.WRITE_CALENDAR) == PackageManager.PERMISSION_GRANTED

    open suspend fun events(from: Long, to: Long): List<DayEvent> = withContext(Dispatchers.IO) {
        if (!isGranted) return@withContext emptyList()
        // Reaches a day either side, because an all-day event is stored in UTC and starts yesterday for half the world.
        val uri = Instances.CONTENT_URI.buildUpon().let { ContentUris.appendId(it, from - DAY); ContentUris.appendId(it, to + DAY); it.build() }
        val columns = arrayOf(Instances.EVENT_ID, Instances.TITLE, Instances.BEGIN, Instances.END, Instances.ALL_DAY, Instances.EVENT_LOCATION, Instances.STATUS, Instances.SELF_ATTENDEE_STATUS)
        val found = mutableListOf<DayEvent>()
        context.contentResolver.query(uri, columns, "${Instances.VISIBLE} = 1", null, "${Instances.BEGIN} ASC")?.use { row ->
            while (row.moveToNext()) {
                if (row.getInt(6) == Events.STATUS_CANCELED || row.getInt(7) == android.provider.CalendarContract.Attendees.ATTENDEE_STATUS_DECLINED) continue
                val allDay = row.getInt(4) == 1
                val start = if (allDay) localMidnight(row.getLong(2)) else row.getLong(2)
                val end = if (allDay) localMidnight(row.getLong(3)) else row.getLong(3)
                if (start >= to || end <= from && start < from) continue
                found += DayEvent(row.getLong(0), plain(row.getString(1).orEmpty()), start, maxOf(start, end), allDay, row.getString(5)?.let { plain(it, 80) }?.ifEmpty { null })
            }
        }
        // The same event kept in two calendars is one thing to do.
        found.distinctBy { listOf(it.title, it.start, it.end) }
    }

    private fun localMidnight(utc: Long) = Instant.ofEpochMilli(utc).atZone(ZoneOffset.UTC).toLocalDate().atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()

    /** The calendar a new event belongs in: the main one the person may write to. Null when they have none. */
    private fun target(): Long? {
        val columns = arrayOf(Calendars._ID, Calendars.IS_PRIMARY)
        context.contentResolver.query(Calendars.CONTENT_URI, columns, "${Calendars.CALENDAR_ACCESS_LEVEL} >= ${Calendars.CAL_ACCESS_CONTRIBUTOR} AND ${Calendars.VISIBLE} = 1", null, "${Calendars.IS_PRIMARY} DESC, ${Calendars._ID} ASC")
            ?.use { if (it.moveToFirst()) return it.getLong(0) }
        return null
    }

    open suspend fun hasCalendar() = withContext(Dispatchers.IO) { isGranted && target() != null }

    /** Returns the new event's id only once it can be read back. */
    open suspend fun add(title: String, start: Long, minutes: Int, repeat: Repeat?): Long? = withContext(Dispatchers.IO) {
        if (!mayWrite) return@withContext null
        val calendar = target() ?: return@withContext null
        val values = ContentValues().apply {
            put(Events.CALENDAR_ID, calendar); put(Events.TITLE, title); put(Events.DTSTART, start); put(Events.EVENT_TIMEZONE, ZoneId.systemDefault().id)
            if (repeat == null) put(Events.DTEND, start + minutes * 60_000L) else {
                put(Events.DURATION, "P${minutes * 60}S")
                put(Events.RRULE, when (repeat) { Repeat.DAILY -> "FREQ=DAILY"; Repeat.WEEKDAYS -> "FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR"; Repeat.WEEKLY -> "FREQ=WEEKLY"; Repeat.MONTHLY -> "FREQ=MONTHLY"; Repeat.YEARLY -> "FREQ=YEARLY" })
            }
        }
        val id = runCatching { context.contentResolver.insert(Events.CONTENT_URI, values) }.getOrNull()?.let(ContentUris::parseId) ?: return@withContext null
        id.takeIf { exists(it) }
    }

    private fun exists(id: Long) = context.contentResolver.query(ContentUris.withAppendedId(Events.CONTENT_URI, id), arrayOf(Events._ID), "${Events.DELETED} = 0", null, null)?.use { it.moveToFirst() } == true

    open suspend fun remove(id: Long): Boolean = withContext(Dispatchers.IO) { mayWrite && runCatching { context.contentResolver.delete(ContentUris.withAppendedId(Events.CONTENT_URI, id), null, null) }.getOrDefault(0) > 0 }

    private companion object { const val DAY = 86_400_000L }
}
