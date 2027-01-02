package dev.pocketd.app.domain.chat

/** The Markdown a small brain really writes: paragraphs, headings, lists, code and a little emphasis. Anything else is shown as it came. */
object Markdown {
    sealed interface Block {
        data class Paragraph(val text: List<Span>) : Block
        data class Heading(val text: List<Span>) : Block
        /** [marker] is the bullet or the number, already as it should be drawn. */
        data class Item(val marker: String, val depth: Int, val text: List<Span>) : Block
        data class Code(val text: String) : Block
        data class Quote(val text: List<Span>) : Block
    }

    data class Span(val text: String, val bold: Boolean = false, val italic: Boolean = false, val code: Boolean = false)

    private val fence = Regex("^\\s*(?:```|~~~)")
    private val heading = Regex("^#{1,6}\\s+(.*?)\\s*#*$")
    private val bullet = Regex("^(\\s*)[-*+•]\\s+(.*)$")
    private val numbered = Regex("^(\\s*)(\\d{1,3})[.)]\\s+(.*)$")
    private val rule = Regex("^\\s*(?:-{3,}|\\*{3,}|_{3,})\\s*$")

    fun blocks(text: String): List<Block> {
        val found = mutableListOf<Block>()
        val paragraph = mutableListOf<String>()
        var code: StringBuilder? = null
        fun close() { if (paragraph.isNotEmpty()) { found += Block.Paragraph(spans(paragraph.joinToString("\n"))); paragraph.clear() } }
        for (line in text.lines()) {
            val open = code
            if (open != null) { if (fence.containsMatchIn(line)) { found += Block.Code(open.toString().trimEnd('\n')); code = null } else open.append(line).append('\n'); continue }
            val item = bullet.find(line)
            val number = numbered.find(line)
            when {
                fence.containsMatchIn(line) -> { close(); code = StringBuilder() }
                line.isBlank() || rule.matches(line) -> close()
                heading.matches(line) -> { close(); found += Block.Heading(spans(heading.find(line)!!.groupValues[1])) }
                item != null -> { close(); found += Block.Item("•", item.groupValues[1].length / 2, spans(item.groupValues[2])) }
                number != null -> { close(); found += Block.Item(number.groupValues[2] + ".", number.groupValues[1].length / 2, spans(number.groupValues[3])) }
                line.startsWith(">") -> { close(); found += Block.Quote(spans(line.drop(1).trim())) }
                else -> paragraph += line.trim()
            }
        }
        // An answer still being written has a fence it hasn't closed. What is in it is code all the same.
        code?.let { if (it.isNotEmpty()) found += Block.Code(it.toString().trimEnd('\n')) }
        close()
        return found
    }

    private val inline = Regex("(`+)(.+?)\\1|\\*\\*\\*(.+?)\\*\\*\\*|\\*\\*(.+?)\\*\\*|__(.+?)__|(?<![\\w*])\\*(?!\\s)([^*\\n]+?)(?<!\\s)\\*(?![\\w*])|(?<!\\w)_(?!\\s)([^_\\n]+?)(?<!\\s)_(?!\\w)|\\[([^\\]\\n]+)]\\((https?://[^)\\s]+)\\)")

    fun spans(text: String): List<Span> {
        val spans = mutableListOf<Span>()
        var from = 0
        for (m in inline.findAll(text)) {
            if (m.range.first > from) spans += Span(text.substring(from, m.range.first))
            val g = m.groupValues
            spans += when { g[2].isNotEmpty() -> Span(g[2], code = true); g[3].isNotEmpty() -> Span(g[3], bold = true, italic = true); g[4].isNotEmpty() -> Span(g[4], bold = true); g[5].isNotEmpty() -> Span(g[5], bold = true)
                g[6].isNotEmpty() -> Span(g[6], italic = true); g[7].isNotEmpty() -> Span(g[7], italic = true)
                // A brain's link is a guess at an address, so its words are shown and nobody is sent there.
                else -> Span(g[8]) }
            from = m.range.last + 1
        }
        if (from < text.length) spans += Span(text.substring(from))
        return spans
    }

    /** The same words with none of the marks, for a notification. */
    fun plain(text: String): String = blocks(text).joinToString("\n") { block -> when (block) { is Block.Paragraph -> say(block.text); is Block.Heading -> say(block.text); is Block.Item -> block.marker + " " + say(block.text); is Block.Code -> block.text; is Block.Quote -> say(block.text) } }
    private fun say(spans: List<Span>) = spans.joinToString("") { it.text }
}
