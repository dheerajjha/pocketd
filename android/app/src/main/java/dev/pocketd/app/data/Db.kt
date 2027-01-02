package dev.pocketd.app.data

import android.content.Context
import androidx.room.Dao
import androidx.room.AutoMigration
import androidx.room.Database
import androidx.room.Embedded
import androidx.room.Entity
import androidx.room.Insert
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.Relation
import androidx.room.Transaction
import androidx.room.Room
import androidx.room.RoomDatabase
import androidx.room.Upsert
import dev.pocketd.app.domain.chat.Conversation
import dev.pocketd.app.domain.chat.Turn
import dev.pocketd.app.domain.day.DayReminder
import dev.pocketd.app.domain.day.Repeat
import dev.pocketd.app.domain.routine.Recurrence
import dev.pocketd.app.domain.routine.Routine
import dev.pocketd.app.domain.routine.RoutineRun
import dev.pocketd.app.domain.routine.RoutineTemplate
import dev.pocketd.app.domain.routine.Work
import dev.pocketd.app.domain.server.WireJson
import kotlinx.coroutines.flow.Flow
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import java.time.Instant
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId

@Entity(tableName = "reminder")
data class ReminderRow(
    @PrimaryKey val id: String, val title: String,
    /** As the clock on the wall says it and not an instant: "Friday at 9" is still Friday at 9 after a flight, and a day on its own is still that day. */
    val due: String?, val dueHasTime: Boolean, val repeat: String?, val createdAt: Long,
    /** The day of the month somebody chose. One for the 31st comes on the 28th of February, and has to find its way back. */
    val monthDay: Int? = null,
    val completedAt: Long? = null,
    /** What ticking a repeating one moved it from, so that can be taken back. */
    val movedFrom: String? = null,
    /** "In an hour" rings again and leaves the date alone, or a daily one would drift. This one is an instant. */
    val snoozedUntil: Long? = null,
) {
    val every get() = repeat?.let { name -> Repeat.entries.firstOrNull { it.name == name } }
    val dueAt: LocalDateTime? get() = due?.let(LocalDateTime::parse)
    fun reminder(zone: ZoneId) = DayReminder(id, title, dueAt?.atZone(zone)?.toInstant()?.toEpochMilli(), dueHasTime, every)

    companion object {
        fun of(r: DayReminder, zone: ZoneId, createdAt: Long): ReminderRow {
            val due = r.due?.let { Instant.ofEpochMilli(it).atZone(zone).toLocalDateTime() }
            return ReminderRow(r.id, r.title, due?.toString(), r.dueHasTime, r.repeat?.name, createdAt, due?.dayOfMonth)
        }
    }
}

@Entity(tableName = "routine")
data class RoutineRow(
    @PrimaryKey val id: String, val title: String, val work: String, val repeats: String, val minuteOfDay: Int, val enabled: Boolean, val template: String?, val createdAt: Long, val settledThrough: Long,
) {
    fun routine() = Routine(
        id, title, WireJson.decodeFromString<Work>(work), WireJson.decodeFromString<Recurrence>(repeats), LocalTime.of(minuteOfDay / 60, minuteOfDay % 60), enabled,
        template?.let { name -> RoutineTemplate.entries.firstOrNull { it.name == name } }, createdAt, settledThrough,
    )

    companion object {
        fun of(r: Routine) = RoutineRow(r.id, r.title, WireJson.encodeToString(r.work), WireJson.encodeToString(r.repeats), r.time.hour * 60 + r.time.minute, r.enabled, r.template?.name, r.createdAt, r.settledThrough)
    }
}

@Entity(tableName = "run")
data class RunRow(@PrimaryKey(autoGenerate = true) val id: Long = 0, val routineId: String, val firedAt: Long, val ranAt: Long, val outcome: String, val text: String) {
    fun run() = RoutineRun(id, routineId, firedAt, ranAt, RoutineRun.Outcome.entries.firstOrNull { it.name == outcome } ?: RoutineRun.Outcome.FAILED, text)
    companion object { fun of(r: RoutineRun) = RunRow(r.id, r.routineId, r.firedAt, r.ranAt, r.outcome.name, r.text) }
}

@Dao
interface DayDao {
    @Query("SELECT * FROM reminder WHERE completedAt IS NULL ORDER BY due IS NULL, due, title") fun openReminders(): Flow<List<ReminderRow>>
    @Query("SELECT * FROM reminder WHERE completedAt IS NULL") suspend fun openNow(): List<ReminderRow>
    @Query("SELECT * FROM reminder WHERE id = :id") suspend fun reminder(id: String): ReminderRow?
    @Upsert suspend fun save(reminder: ReminderRow)
    @Query("DELETE FROM reminder WHERE id = :id") suspend fun deleteReminder(id: String)
    @Query("DELETE FROM reminder WHERE completedAt IS NOT NULL AND completedAt < :before") suspend fun forgetDone(before: Long)
    @Query("SELECT COUNT(*) FROM reminder") suspend fun reminderCount(): Int

    @Query("SELECT * FROM routine ORDER BY minuteOfDay, createdAt") fun routines(): Flow<List<RoutineRow>>
    @Query("SELECT * FROM routine") suspend fun routinesNow(): List<RoutineRow>
    @Query("SELECT * FROM routine WHERE id = :id") suspend fun routine(id: String): RoutineRow?
    @Upsert suspend fun save(routine: RoutineRow)
    @Query("DELETE FROM routine WHERE id = :id") suspend fun deleteRoutine(id: String)
    @Query("SELECT * FROM run ORDER BY firedAt DESC, id DESC") fun runs(): Flow<List<RunRow>>
    @Insert suspend fun add(run: RunRow)
    @Query("DELETE FROM run WHERE routineId = :id") suspend fun deleteRuns(id: String)
    @Query("DELETE FROM run WHERE routineId = :id AND id NOT IN (SELECT id FROM run WHERE routineId = :id ORDER BY firedAt DESC, id DESC LIMIT :keep)") suspend fun trimRuns(id: String, keep: Int)

    /** Settle an occurrence together with its receipt. A worker may outlive an edit, a deletion or a retry. */
    @Transaction suspend fun settle(expected: Routine, run: RoutineRun): Boolean {
        val row = routine(expected.id) ?: return false
        val current = row.routine()
        if (!current.enabled || current.settledThrough >= run.firedAt || current.work != expected.work || current.time != expected.time || current.repeats != expected.repeats) return false
        save(row.copy(settledThrough = run.firedAt))
        add(RunRow.of(run))
        trimRuns(expected.id, Routine.HISTORY)
        return true
    }

    @Transaction suspend fun removeRoutine(id: String) { deleteRoutine(id); deleteRuns(id) }
}

/** Reminders and routines, which only exist here, so this file is backed up. */
@Database(entities = [ReminderRow::class, RoutineRow::class, RunRow::class], version = 1)
abstract class DayDb : RoomDatabase() {
    abstract fun dao(): DayDao
    companion object { fun open(context: Context): DayDb = Room.databaseBuilder(context, DayDb::class.java, "day.db").build() }
}

@Entity(tableName = "conversation")
data class ConversationRow(
    @PrimaryKey val id: String, val title: String, val createdAt: Long, val updatedAt: Long, val modelId: String?, val topic: String?, val turns: String, val draft: String, val draftImages: String,
) {
    /** One unreadable card would otherwise take the whole conversation with it, and the words are the part nobody can recreate. */
    fun conversation() = Conversation(
        id, title, createdAt, updatedAt, modelId, topic, readTurns(), draft,
        draftImages.split('\n').filter { it.isNotEmpty() },
    )

    private fun readTurns(): List<Turn> = runCatching { WireJson.decodeFromString<List<Turn>>(turns) }.getOrElse {
        WireJson.parseToJsonElement(turns).jsonArray.map { item ->
            runCatching { WireJson.decodeFromJsonElement(Turn.serializer(), item) }.getOrElse {
                WireJson.decodeFromJsonElement(Turn.serializer(), JsonObject(item.jsonObject - "cards"))
            }
        }
    }

    companion object {
        fun of(c: Conversation) = ConversationRow(c.id, c.title, c.createdAt, c.updatedAt, c.modelId, c.topic, WireJson.encodeToString(c.turns), c.draft, c.draftImages.joinToString("\n"))
        const val MAX_BYTES = 1_200_000
    }
}

/** Android reads a row through a two-megabyte CursorWindow. Keep small chats in the original format, and
 * store longer ones in byte ranges so even a split through a multi-byte character is lossless. */
@Entity(tableName = "transcript", primaryKeys = ["chatId", "position"])
data class TranscriptPiece(val chatId: String, val position: Int, val bytes: ByteArray)

data class SavedChat(
    @Embedded val row: ConversationRow,
    @Relation(parentColumn = "id", entityColumn = "chatId") val pieces: List<TranscriptPiece>,
) {
    fun conversation(): Conversation {
        if (pieces.isEmpty()) return row.conversation()
        val buffer = java.io.ByteArrayOutputStream(pieces.sumOf { it.bytes.size })
        pieces.sortedBy { it.position }.forEach { buffer.write(it.bytes) }
        return row.copy(turns = buffer.toString("UTF-8")).conversation()
    }
}

@Dao
interface ChatDao {
    @Transaction @Query("SELECT * FROM conversation ORDER BY updatedAt DESC") fun all(): Flow<List<SavedChat>>
    @Transaction @Query("SELECT * FROM conversation WHERE id = :id") suspend fun one(id: String): SavedChat?
    @Transaction @Query("SELECT * FROM conversation WHERE topic IS :topic AND id != :except ORDER BY updatedAt DESC LIMIT 1") suspend fun latest(topic: String?, except: String): SavedChat?
    @Upsert suspend fun upsert(conversation: ConversationRow)
    @Insert suspend fun insert(piece: TranscriptPiece)
    @Query("UPDATE conversation SET title = :title WHERE id = :id") suspend fun rename(id: String, title: String)
    @Query("DELETE FROM transcript WHERE chatId = :id") suspend fun clearPieces(id: String)
    @Query("DELETE FROM transcript") suspend fun clearAllPieces()
    @Query("DELETE FROM conversation WHERE id = :id") suspend fun clearRow(id: String)
    @Query("DELETE FROM conversation") suspend fun clearAllRows()
    @Transaction suspend fun delete(id: String) { clearPieces(id); clearRow(id) }
    @Transaction suspend fun deleteAll() { clearAllPieces(); clearAllRows() }
    @Transaction suspend fun save(conversation: ConversationRow) {
        clearPieces(conversation.id)
        val size = ConversationRow.MAX_BYTES
        val bytes = conversation.turns.toByteArray()
        if (bytes.size <= size) return upsert(conversation)
        upsert(conversation.copy(turns = "[]"))
        for (i in bytes.indices step size) insert(TranscriptPiece(conversation.id, i, bytes.copyOfRange(i, minOf(i + size, bytes.size))))
    }
}

/** Conversations can hold what somebody's calendar and health said, so this file stays on the phone and out of the cloud. */
@Database(entities = [ConversationRow::class, TranscriptPiece::class], version = 2, autoMigrations = [AutoMigration(from = 1, to = 2)])
abstract class ChatDb : RoomDatabase() {
    abstract fun dao(): ChatDao
    companion object { fun open(context: Context): ChatDb = Room.databaseBuilder(context, ChatDb::class.java, "chats.db").build() }
}
