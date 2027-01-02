package dev.pocketd.app.domain.brain

import kotlin.math.ceil

enum class LoadFailure(val wire: String) { OUT_OF_MEMORY("out_of_memory"), FILE_MISSING("file_missing"), UNSUPPORTED("unsupported_format"), OTHER("other") }

/**
 * Where the brain stands, as the one answer every screen reads. No case carries a brain's name: names belong on the
 * Brain page, and everywhere else says what Pocketd can do.
 */
sealed interface BrainStatus {
    /** Nothing can answer and nothing is coming. One that is on the phone loads by itself when it is needed. */
    data class None(val hasDownloaded: Boolean) : BrainStatus
    data class Arriving(val fraction: Double?, val minutesLeft: Int?) : BrainStatus
    data object Loading : BrainStatus
    data object Ready : BrainStatus
    /** It talks, and anything it says about your day would be a guess. */
    data object CannotReadYourDay : BrainStatus
    data class Failed(val reason: LoadFailure) : BrainStatus

    val canAnswer get() = this == Ready || this == CannotReadYourDay
    /** The template is always true, so only a brain that reads the day may write over it. */
    val canWriteBrief get() = this == Ready

    companion object {
        /**
         * A load outranks a brain already in memory, because a question waits either way. A brain in memory outranks a
         * download, which doesn't stop it answering. A download outranks an old failure, because it is the way out.
         */
        fun derive(resident: ModelRecord?, isLoading: Boolean, arriving: ModelTransfer?, hasDownloaded: Boolean, failure: LoadFailure?): BrainStatus = when {
            isLoading -> Loading
            resident != null -> if (resident.dayAccess.readsYourDay) Ready else CannotReadYourDay
            arriving != null -> Arriving(arriving.progress?.fraction, arriving.progress?.secondsLeft?.let(::minutes))
            failure != null -> Failed(failure)
            else -> None(hasDownloaded)
        }

        /** Rounded up and never zero, and nothing at all for a rate that hasn't settled. */
        fun minutes(seconds: Double): Int? = if (seconds.isFinite() && seconds > 0 && seconds < 86_400) maxOf(1, ceil(seconds / 60).toInt()) else null

        /** Whether a brain that has just arrived should be used without anybody tapping. Never over one that already reads the day. */
        fun shouldUseArrival(current: BrainStatus, arrived: ModelRecord): Boolean = when (current) {
            is None, is Arriving, is Failed -> true
            CannotReadYourDay -> arrived.dayAccess.readsYourDay
            Ready, Loading -> false
        }
    }
}
