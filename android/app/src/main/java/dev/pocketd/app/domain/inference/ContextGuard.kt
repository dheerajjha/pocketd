package dev.pocketd.app.domain.inference

/**
 * Decides whether a prompt is small enough to send. The estimate is cautious and counted in bytes, because a Japanese
 * character is one character, three bytes and usually a token of its own. Refusing a prompt that might just have fitted
 * is better than reading four thousand tokens of it on a phone and then failing.
 */
class ContextGuard(private val contextTokens: Int, reserved: Int? = null) {
    /** Held back for the answer. A share rather than a flat number, which would swallow a small window whole. */
    private val reserve = reserved ?: minOf(64, maxOf(1, contextTokens / 4))
    val promptBudget get() = maxOf(1, contextTokens - reserve)

    fun fits(messages: List<ChatMessage>) = estimate(messages) <= promptBudget
    fun check(messages: List<ChatMessage>) { if (!fits(messages)) throw InferenceException.ContextExhausted() }

    /**
     * The newest part of a conversation that fits, so a long one loses its oldest turns instead of never answering
     * again. System turns and the latest question always stay, and whole turns go, because an answer with no question
     * reads to a small model as an example of how to behave. Clients aren't trimmed: they get a 413 and decide.
     */
    fun trimmed(messages: List<ChatMessage>): List<ChatMessage> {
        if (fits(messages)) return messages
        val head = messages.takeWhile { it.role == Role.SYSTEM }
        val turns = turns(messages.drop(head.size))
        val latest = turns.lastOrNull() ?: throw InferenceException.ContextExhausted()
        var room = promptBudget - estimate(head) - estimate(latest)
        if (room < 0) throw InferenceException.ContextExhausted()
        val kept = turns.dropLast(1).asReversed().takeWhile { turn -> estimate(turn).let { cost -> (cost <= room).also { if (it) room -= cost } } }
        return head + kept.asReversed().flatten() + latest
    }

    companion object {
        const val BYTES_PER_TOKEN = 3
        /** The role markers and separators every chat template adds. */
        const val PER_MESSAGE = 4

        fun estimate(text: String) = (text.toByteArray().size + BYTES_PER_TOKEN - 1) / BYTES_PER_TOKEN
        fun estimate(messages: List<ChatMessage>) = messages.sumOf { estimate(it.content) + PER_MESSAGE }

        /** Room to leave for the reply when a conversation is being fitted: what was asked for, up to a quarter. */
        fun replyReserve(contextTokens: Int, requested: Int?) =
            maxOf(minOf(64, maxOf(1, contextTokens / 4)), minOf(requested ?: 512, contextTokens / 4))

        private fun turns(messages: List<ChatMessage>): List<List<ChatMessage>> {
            val turns = mutableListOf<MutableList<ChatMessage>>()
            for (message in messages) {
                if (message.role == Role.USER || turns.isEmpty()) turns += mutableListOf(message) else turns.last() += message
            }
            return turns
        }
    }
}
