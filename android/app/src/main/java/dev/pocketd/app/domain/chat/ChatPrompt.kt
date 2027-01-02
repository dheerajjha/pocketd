package dev.pocketd.app.domain.chat

import dev.pocketd.app.domain.inference.ChatMessage
import dev.pocketd.app.domain.inference.Role

/** What the brain is given for a conversation on this phone. */
object ChatPrompt {
    /**
     * The date and not the time: this text opens every request, and one that changed each minute would make the brain
     * read the whole conversation again for every question.
     */
    fun system(instructions: String, date: String, language: String? = null): String = listOfNotNull(
        instructions.trim().ifEmpty { null },
        "Today is $date.",
        // How to use facts is said beside the facts. Said here as well, it made a brain refuse to tell a story it had no facts for.
        "You can't set reminders, change a calendar or look anything up, so never say you have. Typing \"Remind me to\", then what and when, sets a reminder.",
        language?.let { "Reply in $it. If the phone didn't provide personal data, say that you don't know it." },
    ).joinToString("\n")

    /** Drawn answers go back as the sentence that was shown. A stopped or empty reply isn't an example to follow. */
    fun messages(system: String, turns: List<Turn>, spoken: (Turn) -> String, pictures: (List<String>) -> List<ByteArray>): List<ChatMessage> =
        listOf(ChatMessage.system(system)) + turns.mapNotNull { turn ->
            if (turn.fromUser) ChatMessage(Role.USER, turn.sentAs ?: turn.text, pictures(turn.images))
            else spoken(turn).takeIf { !turn.stopped && it.isNotBlank() }?.let { ChatMessage.assistant(it) }
        }
}
