package dev.pocketd.app.domain.day

import dev.pocketd.app.domain.brain.BrainStatus
import dev.pocketd.app.domain.chat.Source

/** The cards between the brief and the tiles. Two at most: a page of notices is a page nobody reads. */
object TodayFeed {
    sealed interface Card {
        data object ChooseBrain : Card
        data object BrainFailed : Card
        data class RoutineResult(val routineId: String, val title: String, val text: String, val isTrouble: Boolean) : Card
        data class Refused(val sources: List<Source>) : Card
        data object MorningBrief : Card
    }

    const val LIMIT = 2

    fun cards(brain: BrainStatus, result: Card.RoutineResult?, snapshot: Snapshot, hasMorningBrief: Boolean?, dismissedMorningBrief: Boolean, dismissedRefusals: Set<Source>): List<Card> = buildList {
        if (brain is BrainStatus.None && !brain.hasDownloaded) add(Card.ChooseBrain)
        if (brain is BrainStatus.Failed) add(Card.BrainFailed)
        result?.let(::add)
        refused(snapshot).filter { it !in dismissedRefusals }.let { if (it.isNotEmpty()) add(Card.Refused(it)) }
        if (hasMorningBrief == false && !dismissedMorningBrief && snapshot.hasAnything) add(Card.MorningBrief)
    }.take(LIMIT)

    private fun refused(s: Snapshot) = listOfNotNull(Source.CALENDAR.takeIf { s.calendar == Access.REFUSED }, Source.HEALTH.takeIf { s.health == Access.REFUSED })
}
