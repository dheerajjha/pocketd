package dev.pocketd.app.domain.chat

/** One recognizer request. Android's partial results replace the hypothesis for that request. Audio from
 * an interrupted request may remain in the draft as text, but can no longer authorize Send. */
class VoiceTurn(private val original: Conversation, private val destination: Destination) {
    data class Destination(val selected: String?, val resident: String?, val revision: Long)
    data class Edit(val text: String, val send: Boolean)
    private var finished = false

    fun hear(words: String, confirmed: Boolean, current: Conversation, now: Destination, busy: Boolean): Edit? {
        if (finished || current.id != original.id) return null
        finished = confirmed
        if (words.isBlank()) return null
        val text = listOf(original.draft.trimEnd(), words.trim()).filter(String::isNotBlank).joinToString(" ")
        val ready = destination.resident != null && destination.resident == destination.selected && destination == now
        return Edit(text, confirmed && !busy && ready && !original.hasDraft && current.draftImages.isEmpty())
    }
}
