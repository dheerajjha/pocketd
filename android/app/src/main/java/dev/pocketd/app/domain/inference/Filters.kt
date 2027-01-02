package dev.pocketd.app.domain.inference

/**
 * Ends an answer at a stop sequence. The engine has no notion of one, and a sequence can arrive split across chunks, so
 * the tail that could still become one is held until the next chunk says what it was.
 */
class StopScreen(stops: List<String>) {
    private val stops = stops.filter { it.isNotEmpty() }
    private var held = ""
    var stopped = false
        private set

    fun feed(chunk: String): String {
        if (stopped) return ""
        if (stops.isEmpty()) return chunk
        val text = held + chunk
        val cut = stops.mapNotNull { stop -> text.indexOf(stop).takeIf { it >= 0 } }.minOrNull()
        if (cut != null) { stopped = true; held = ""; return text.substring(0, cut) }
        val keep = (minOf(text.length, stops.maxOf { it.length } - 1) downTo 1).firstOrNull { n -> stops.any { it.startsWith(text.takeLast(n)) } } ?: 0
        held = text.takeLast(keep)
        return text.dropLast(keep)
    }

    fun finish(): String = if (stopped) "" else held.also { held = "" }
}

/**
 * Takes a model's working out of its text, for a brain that writes it inline between tags. A block that never closes is
 * dropped too: an answer that ran out of room while thinking has no answer in it.
 */
class ReasoningFilter {
    private var pending = ""
    private var closing: String? = null
    private var started = false

    fun feed(chunk: String): String {
        pending += chunk
        val shown = StringBuilder()
        while (true) {
            val close = closing
            if (close != null) {
                val end = pending.indexOf(close)
                if (end < 0) { pending = pending.takeLast(close.length - 1); return shown.toString() }
                pending = pending.substring(end + close.length)
                closing = null
                started = false
                continue
            }
            val opening = BLOCKS.mapNotNull { (open, end) -> pending.indexOf(open).takeIf { it >= 0 }?.let { Triple(it, open, end) } }.minByOrNull { it.first }
            if (opening != null) {
                shown.append(visible(pending.substring(0, opening.first)))
                pending = pending.substring(opening.first + opening.second.length)
                closing = opening.third
                continue
            }
            for ((_, end) in BLOCKS) pending = pending.replace(end, "")
            val tags = BLOCKS.flatMap { listOf(it.first, it.second) }
            val keep = (minOf(pending.length, tags.maxOf { it.length } - 1) downTo 1).firstOrNull { n -> tags.any { it.startsWith(pending.takeLast(n)) } } ?: 0
            shown.append(visible(pending.dropLast(keep)))
            pending = pending.takeLast(keep)
            return shown.toString()
        }
    }

    fun finish(): String = if (closing != null) "" else visible(pending).also { pending = "" }

    /** The blank lines a dropped block leaves behind don't open the answer. */
    private fun visible(text: String): String {
        val out = if (started) text else text.trimStart()
        if (out.isNotEmpty()) started = true
        return out
    }

    companion object {
        private val BLOCKS = listOf("<think>" to "</think>", "<|channel>" to "<channel|>")
        fun strip(text: String): String = ReasoningFilter().run { feed(text) + finish() }
    }
}
