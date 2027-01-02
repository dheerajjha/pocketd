package dev.pocketd.app.data

import android.content.Context
import androidx.room.Room
import androidx.room.RoomDatabase
import androidx.test.core.app.ApplicationProvider
import dev.pocketd.app.domain.chat.Conversation
import dev.pocketd.app.domain.chat.Turn
import dev.pocketd.app.domain.routine.Routine
import dev.pocketd.app.domain.routine.RoutineRun
import dev.pocketd.app.domain.routine.RoutineTemplate
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import java.io.File

@RunWith(RobolectricTestRunner::class)
class PersistenceTest {
    private val context: Context = ApplicationProvider.getApplicationContext()

    private inline fun <T : RoomDatabase> T.withDb(block: (T) -> Unit) = try { block(this) } finally { close() }

    @Test fun versionOneKeepsSavedMessagesAndUnsentPhotos() = runBlocking {
        val name = "previous.db"
        val schema = org.json.JSONObject(File("schemas/dev.pocketd.app.data.ChatDb/1.json").readText()).getJSONObject("database")
        val old = context.openOrCreateDatabase(name, Context.MODE_PRIVATE, null)
        try {
            old.execSQL(schema.getJSONArray("entities").getJSONObject(0).getString("createSql").replace("\${TABLE_NAME}", "conversation"))
            old.execSQL("INSERT INTO conversation VALUES(?, ?, 1, 2, NULL, NULL, ?, ?, ?)", arrayOf("home", "Travel", """[{"fromUser":true,"text":"Where?"}]""", "What about…", "beach.jpg"))
            old.version = 1
        } finally { old.close() }
        Room.databaseBuilder(context, ChatDb::class.java, name).build().withDb { db ->
            val saved = db.dao().one("home")!!.conversation()
            assertEquals("Travel", saved.title)
            assertEquals("Where?", saved.turns.single().text)
            assertEquals("What about…", saved.draft)
            assertEquals(listOf("beach.jpg"), saved.draftImages)
        }
    }

    @Test fun longMultilingualChatsSurviveReopeningAndDeleting() = runBlocking {
        val chat = Conversation(draft = "not sent", draftImages = listOf("a.jpg"), turns = List(20) { Turn(it % 2 == 0, "問🌗".repeat(23_000) + it) })
        fun open() = Room.databaseBuilder(context, ChatDb::class.java, "large-chat.db").build()
        open().withDb { db -> db.dao().save(ConversationRow.of(chat)) }
        open().withDb { db ->
            val dao = db.dao()
            assertEquals(chat, dao.one(chat.id)!!.conversation())
            assertEquals(chat, dao.all().first().single().conversation())
            dao.rename(chat.id, "Trip")
            assertEquals(chat.copy(title = "Trip"), dao.one(chat.id)!!.conversation())
            dao.delete(chat.id)
            assertNull(dao.one(chat.id))
            assertTrue(dao.all().first().isEmpty())
        }
    }

    @Test fun unknownCardsDoNotEraseOtherWords() {
        val row = ConversationRow.of(Conversation()).copy(turns = """[{"fromUser":true,"text":"my question"},{"fromUser":false,"text":"my answer","cards":[{"type":"future"}]}]""")
        assertEquals(listOf("my question", "my answer"), row.conversation().turns.map { it.text })
    }

    @Test fun onlyOneReceiptSettlesAFiringAndADeletedRoutineCanNeverReturn() = runBlocking {
        Room.inMemoryDatabaseBuilder(context, DayDb::class.java).build().withDb { db ->
            val dao = db.dao()
            val routine = Routine.of(RoutineTemplate.WEEKLY_REVIEW, "Weekly", 0)
            val row = RoutineRow.of(routine)
            dao.save(row)
            val receipt = RoutineRun(routineId = routine.id, firedAt = 10, outcome = RoutineRun.Outcome.DONE, text = "Here is the week.")
            assertTrue(dao.settle(routine, receipt)); assertFalse(dao.settle(routine, receipt))
            assertEquals(1, dao.runs().first().size); assertEquals(10L, dao.routine(routine.id)?.settledThrough)
            dao.save(row.copy(enabled = false))
            assertFalse(dao.settle(routine, receipt.copy(firedAt = 20)))
            dao.removeRoutine(routine.id)
            assertFalse(dao.settle(routine, receipt.copy(firedAt = 20)))
            assertTrue(dao.runs().first().isEmpty())
        }
    }
}
