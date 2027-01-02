package dev.pocketd.app.domain.chat

/** How one reply went, in closed sets. An engine's own error text can quote the question it failed on. */
data class AnswerReport(val modelId: String, val outcome: String, val reason: String, val tool: String, val firstWordMillis: Long?, val totalMillis: Long, val length: String) {
    val properties: Map<String, Any>
        get() = buildMap {
            put("model_id", modelId); put("outcome", outcome); put("reason", reason); put("tool", tool); put("total_ms", totalMillis); put("length", length)
            // Left out when no word came: a zero would read as the fastest reply there is.
            firstWordMillis?.let { put("first_word_ms", it) }
        }
}

/** Why a reply ended, in the iPhone app's words. The ones only Apple's brains can give are left out. */
enum class EndReason(val wire: String) {
    NONE("none"), LENGTH_LIMIT("length_limit"), STOP_BUTTON("stop_button"), CONVERSATION_CLOSED("conversation_closed"), BRAIN_CHANGED("brain_changed"), INTERRUPTED("interrupted"),
    NO_WORDS("no_words"), TOO_LONG("too_long"), NO_BRAIN("no_brain"), OTHER("other"),
}

/** Follows one reply from Send to its end. It keeps times, a count of characters and which kind of source was read. Never the words. */
class AnswerTracker(private val modelId: String, private val now: () -> Long = { System.nanoTime() / 1_000_000 }) {
    private val started = now()
    private var firstWord: Long? = null
    private var characters = 0
    private val sources = mutableSetOf<Source>()

    fun read(source: Source) { sources += source }
    fun words(text: String) {
        characters += text.length
        // A model can open with a blank line. The wait ends at a word.
        if (firstWord == null && text.any { !it.isWhitespace() }) firstWord = now()
    }

    fun succeeded(hitLimit: Boolean = false) = report("succeeded", if (hitLimit) EndReason.LENGTH_LIMIT else EndReason.NONE)
    fun failed(reason: EndReason) = report("failed", reason)
    fun stopped(reason: EndReason) = report("stopped", reason)

    private fun report(outcome: String, reason: EndReason): AnswerReport {
        val end = now()
        return AnswerReport(
            modelId, outcome, reason.wire, if (sources.size > 1) "several" else sources.firstOrNull()?.wire ?: "none", firstWord?.let { it - started }, end - started,
            when { firstWord == null -> "none"; characters < 100 -> "chars_1_99"; characters < 500 -> "chars_100_499"; characters < 2000 -> "chars_500_1999"; else -> "chars_2000_plus" },
        )
    }
}
