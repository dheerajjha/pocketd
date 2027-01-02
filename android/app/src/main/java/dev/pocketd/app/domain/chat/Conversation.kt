package dev.pocketd.app.domain.chat

import dev.pocketd.app.domain.day.AnswerCard
import kotlinx.serialization.Serializable
import java.util.UUID

/** One turn as the phone keeps it. The engine gets its own copy without cards, times or the "Stopped." marker. */
@Serializable
data class Turn(
    val fromUser: Boolean,
    val text: String,
    /** Names of picture files kept beside the conversation. */
    val images: List<String> = emptyList(),
    /** What was read from the phone for this answer, drawn rather than retold. */
    val cards: List<AnswerCard> = emptyList(),
    val at: Long = 0,
    val stopped: Boolean = false,
    /** The reader's thumb, once they have given one. */
    val liked: Boolean? = null,
    /** What the brain was really given, when facts from the phone went in front of the question. Sent again word for word, so what it has already read can be reused. */
    val sentAs: String? = null,
    /** The stable identity of an offered question; user text stays as submitted. */
    val suggestion: String? = null,
    val language: String? = null,
) {
    val isEmpty get() = text.isBlank() && cards.isEmpty()
}

/** What a conversation is about, when it was opened from a page or a routine. Ordinary chats have none. */
object Topic {
    const val DAY = "day"
    const val REMINDERS = "reminders"
    const val SLEEP = "sleep"
    const val ACTIVITY = "activity"
    const val SHORTCUT = "shortcut"
    fun routine(id: String) = "routine:$id"
}

data class Conversation(
    val id: String = UUID.randomUUID().toString(),
    val title: String = "",
    val createdAt: Long = System.currentTimeMillis(),
    val updatedAt: Long = createdAt,
    /** The brain that wrote it, because an answer's quality means nothing without knowing what gave it. */
    val modelId: String? = null,
    val topic: String? = null,
    val turns: List<Turn> = emptyList(),
    /** Unsent words and pictures stay with their own conversation. */
    val draft: String = "",
    val draftImages: List<String> = emptyList(),
) {
    val hasDraft get() = draft.isNotEmpty() || draftImages.isNotEmpty()
    val isEmpty get() = turns.isEmpty() && !hasDraft

    /** Its own title, else the first thing said, because an untitled row looks like every other untitled row. */
    val listTitle: String?
        get() = title.ifBlank { null } ?: (turns.firstOrNull { it.text.isNotBlank() }?.text ?: draft).replace('\n', ' ').trim().ifEmpty { null }
            ?.let { if (it.length <= TITLE_LIMIT) it else it.take(TITLE_LIMIT) + "…" }

    companion object { private const val TITLE_LIMIT = 48 }
}

/** Which conversation a tap opens. Each door means something different, and none of them may take over somebody's draft. */
sealed interface Entry {
    /** The one the person last chose. */
    data object Main : Entry
    /** A page's own discussion, picked up again within half an hour. */
    data class Page(val topic: String) : Entry
    data class Shortcut(val id: String) : Entry

    fun leadsTo(open: Conversation, main: String? = null) = when (this) {
        Main -> if (main == null) open.topic == null else main == open.id
        is Page -> topic == open.topic
        is Shortcut -> false
    }

    fun destination(current: Conversation, saved: List<Conversation>, main: String?, needsEmptyDraft: Boolean, now: Long): Conversation {
        val others = saved.filter { it.id != current.id }
        fun fresh(topic: String?) = Conversation(topic = topic, createdAt = now)
        return when (this) {
            Main -> {
                val chosen = when {
                    main != null -> if (current.id == main) current else others.firstOrNull { it.id == main } ?: fresh(null)
                    else -> if (current.topic == null) current else others.firstOrNull { it.topic == null } ?: fresh(null)
                }
                if (needsEmptyDraft && chosen.hasDraft) fresh(null) else chosen
            }
            is Page -> {
                val latest = if (current.topic == topic) current else others.firstOrNull { it.topic == topic }
                val usable = latest != null && !(needsEmptyDraft && latest.hasDraft) && (latest.turns.isEmpty() || latest.hasDraft || now - latest.updatedAt <= RESUME_MILLIS)
                if (usable) latest else fresh(topic)
            }
            is Shortcut -> when {
                current.id == id -> current
                else -> others.firstOrNull { it.id == id } ?: Conversation(id = id, topic = Topic.SHORTCUT, createdAt = now)
            }
        }
    }

    companion object { const val RESUME_MILLIS = 30 * 60 * 1000L }
}
