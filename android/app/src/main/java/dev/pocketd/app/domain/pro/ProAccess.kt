package dev.pocketd.app.domain.pro

import dev.pocketd.app.domain.day.ReminderFilter
import dev.pocketd.app.domain.routine.Work

/** The three things Pocketd Pro opens, in the order the sheet lists them. */
enum class ProFeature(val wire: String) { LAPTOP("laptop"), ROUTINES("routines"), BRAINS("brains") }

/** Each Play query supersedes its predecessor. A cached entitlement may allow offline use, but has
 * no bearing on whether we can show an unsolicited offer or describe a plan in analytics. */
class OwnershipCheck {
    private var revision = 0L

    @Synchronized fun begin(): Long = ++revision

    /** A late result cannot revoke a more recent purchase. A pending or unknown purchase is not proof
     * that the account is free. Android has no additional acquisition-date entitlement. */
    @Synchronized fun accept(ticket: Long, complete: Boolean, ownsPro: Boolean, unresolved: Boolean, publish: (Boolean) -> Unit): Boolean {
        if (ticket != revision || !complete || (!ownsPro && unresolved)) return false
        revision++
        publish(ownsPro)
        return true
    }
}

/**
 * What needs Pocketd Pro, decided once so three screens can't give three answers. It is one purchase, for good.
 *
 * Always free: Today and its pages, the conversation, the widgets, the Morning brief, the Overdue nudge, privacy, the
 * recommended brain, and any brain already on the phone.
 */
object ProAccess {
    /** The same identifier the App Store sells. */
    const val PRODUCT_ID = "dev.pocketd.app.pro"

    fun offerOnOpen(replay: Boolean, seen: Boolean, pro: Boolean, verified: Boolean?, busy: Boolean, hasDestination: Boolean) =
        !replay && !seen && !pro && verified == false && !busy && !hasDestination

    /** Asked only about a download that hasn't happened. Using or removing what is here is never gated. */
    fun brainNeedsPro(id: String, recommendedId: String?, onPhone: Set<String>) = id !in onPhone && id != recommendedId

    private enum class Shape { BRIEF, OVERDUE_NUDGE, OTHER_CHECK, QUESTION }
    private fun shape(work: Work) = when (work) { Work.Brief -> Shape.BRIEF; is Work.Reminders -> if (work.filter == ReminderFilter.OVERDUE) Shape.OVERDUE_NUDGE else Shape.OTHER_CHECK; is Work.Events -> Shape.OTHER_CHECK; is Work.Question -> Shape.QUESTION }

    /**
     * A new routine from the editor is Custom, which is Pro. Changing the time, days or name of one somebody has is
     * always theirs to do. Turning a free one into something else is Custom by the long way round.
     */
    fun routineNeedsPro(saving: Work, replacing: Work?): Boolean {
        val before = shape(replacing ?: return true)
        return (before == Shape.BRIEF || before == Shape.OVERDUE_NUDGE) && shape(saving) != before
    }
}
