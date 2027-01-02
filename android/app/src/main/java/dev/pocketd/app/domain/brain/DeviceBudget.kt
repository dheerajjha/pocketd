package dev.pocketd.app.domain.brain

/** Ordered worst to best, so a caller can ask for "at least tight". */
enum class Fit {
    WILL_NOT_FIT, TIGHT, COMFORTABLE;
    val isDownloadable get() = this != WILL_NOT_FIT
    /** The word the HTTP API uses. */
    val wire get() = when (this) { WILL_NOT_FIT -> "willNotFit"; TIGHT -> "tight"; COMFORTABLE -> "comfortable" }
}

/**
 * Whether a brain fits this phone: arithmetic on the memory it was built with, so the answer doesn't move while the app
 * is used. How much is free this second is a different question and never reaches a badge; a verdict computed from it
 * once labelled the brain that was running too big to run.
 */
data class DeviceBudget(
    val physicalBytes: Long,
    /** The most a brain has actually held on this phone. It can widen the budget and never narrow it. */
    val provenBytes: Long = 0,
) {
    val usableBytes: Long get() = maxOf((physicalBytes * SHARE).toLong(), minOf(provenBytes, physicalBytes))
    val isProven get() = provenBytes > 0

    fun fit(neededBytes: Long): Fit = when {
        neededBytes <= (usableBytes * COMFORTABLE).toLong() -> Fit.COMFORTABLE
        neededBytes <= usableBytes -> Fit.TIGHT
        else -> Fit.WILL_NOT_FIT
    }

    fun fit(model: ModelRecord): Fit = fit(model.estimatedResidentBytes)

    /** Portion of Pocketd's memory budget required by the model. */
    fun fill(model: ModelRecord): Float = (model.estimatedResidentBytes.toDouble() / usableBytes.coerceAtLeast(1)).coerceIn(0.0, 1.0).toFloat()

    companion object {
        /** Android and everything else on the phone need the other half. */
        const val SHARE = 0.5
        /** Room for a conversation and the rest of the app on top of the brain. */
        const val COMFORTABLE = 0.7
    }
}
