package dev.pocketd.app.domain.chat

import dev.pocketd.app.domain.brain.BrainStatus

/** The parts of somebody's day Pocketd can be let into. */
enum class Source(val wire: String) { CALENDAR("calendar"), REMINDERS("reminders"), HEALTH("health") }

/** Why the last answer failed, and so what to do about it. */
enum class ReplyFailure(val reason: EndReason, /** The number usage data knows it by. The iPhone app's -1 is nothing to ask, or nothing said. */ val code: Int) {
    TOO_LONG(EndReason.TOO_LONG, 1), BRAIN_GONE(EndReason.NO_BRAIN, -1), NO_WORDS(EndReason.NO_WORDS, -1), OUT_OF_MEMORY(EndReason.OTHER, 2), OTHER(EndReason.OTHER, 3);

    /** A new chat is the way out of exactly one of these. Offered for the rest it throws away a conversation that was fine. */
    val needsNewChat get() = this == TOO_LONG
}

/** The one thing the conversation has to say above the box, or nothing. */
sealed interface AskNotice {
    data class Failed(val failure: ReplyFailure) : AskNotice
    /** The last question needed a source that is off. */
    data class Offer(val source: Source) : AskNotice
    /** A question about the day, asked of a brain that would have to make the answer up. */
    data class CannotRead(val source: Source) : AskNotice
    data class GettingReady(val minutesLeft: Int?, val questionWaiting: Boolean) : AskNotice
    data class ChooseBrain(val questionWaiting: Boolean) : AskNotice
    data class BrainFailed(val questionWaiting: Boolean) : AskNotice
    /** A reminder was just set, and nothing on this phone may ring for it. */
    data object Notifications : AskNotice
    /** True, and worth saying once. */
    data object ChatOnly : AskNotice

    companion object {
        const val CHAT_ONLY_KEY = "chat_only"

        /** The newest thing first, then what this turn needs, then whether anything can answer at all. */
        fun decide(brain: BrainStatus, failure: ReplyFailure?, offer: Source?, cannotRead: Source?, questionWaiting: Boolean, dismissed: Set<String>, cannotRing: Boolean = false): AskNotice? = when {
            failure != null -> Failed(failure)
            cannotRead != null -> CannotRead(cannotRead)
            offer != null -> Offer(offer)
            cannotRing -> Notifications
            else -> when (brain) {
                is BrainStatus.Arriving -> GettingReady(brain.minutesLeft, questionWaiting)
                // A brain in the phone's storage loads itself, so it is only worth a word while a question waits on it.
                BrainStatus.Loading -> if (questionWaiting) GettingReady(null, true) else null
                is BrainStatus.None -> if (!brain.hasDownloaded) ChooseBrain(questionWaiting) else if (questionWaiting) GettingReady(null, true) else null
                is BrainStatus.Failed -> BrainFailed(questionWaiting)
                BrainStatus.CannotReadYourDay -> ChatOnly.takeIf { CHAT_ONLY_KEY !in dismissed }
                BrainStatus.Ready -> null
            }
        }
    }
}
