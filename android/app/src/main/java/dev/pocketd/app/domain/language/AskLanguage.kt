package dev.pocketd.app.domain.language

import dev.pocketd.app.domain.day.Questions
import java.text.Normalizer
import java.time.Month
import java.time.format.TextStyle
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap

/** PocketdKit's word tables. Only classification sees folded text. A title, chat transcript and prompt all
 * keep the spelling and script the person chose. See i18n/lexicons.py for the tables and test cases. */
class AskLanguage private constructor(val code: String, source: String) {
    internal data class Word(val text: String, val start: Int, val end: Int, val number: Int? = null, val minute: Int? = null, val dotted: Boolean = false)
    internal data class Entry(val kind: String, val pieces: List<String>, val own: Boolean = false, val value: Int = 0)
    internal data class Template(val parts: List<List<String>>, val flag: Char, val ending: String?)

    internal val unspaced = code in listOf("ja", "zh-Hans", "zh-Hant", "th")
    private val prefixes = when (code) {
        "ar" -> "و ف ب ك ل ال وال بال كال فال لل ول وب ولل".split(' ')
        "he" -> "ו ה ב ל מ ש כ וה ול וב ומ שה מה לכ".split(' ')
        else -> emptyList()
    }
    internal lateinit var templates: Map<String, List<Template>>
        private set
    private val words = buildList<Entry> {
        val commands = mutableMapOf<String, MutableList<Template>>()
        for (line in source.split(';', '\n')) {
            if ('=' !in line) continue
            val name = line.substringBefore('=').trim()
            val items = line.substringAfter('=').split('|').map(String::trim).filter(String::isNotEmpty)
            for ((i, item) in items.withIndex()) when (name) {
                "hours", "count" -> item.split('/').forEach { add(Entry(name, pieces(it), value = i + 1)) }
                "pair" -> add(Entry(name, pieces(item), value = i))
                "remind", "event", "tick" -> {
                    val ending = item.substringAfter('{', "").substringBefore('}').takeIf(String::isNotEmpty)?.let(::fold)
                    val parts = item.split(HOLE).map(::pieces)
                    commands.getOrPut(name) { mutableListOf() } += Template(parts, item.first(), ending)
                }
                else -> {
                    val tokens = pieces(item.removePrefix("!"))
                    if (tokens.isNotEmpty()) add(Entry(name, tokens, item.startsWith('!')))
                }
            }
        }
        templates = commands.mapValues { (_, rows) -> rows.sortedByDescending { t -> t.parts.sumOf { it.size } } }
    }.let { rows ->
        val owners = rows.filter { it.kind == "mine" }.map { it.pieces }
        rows.map { row ->
            if (row.kind in SUBJECTS && owners.any { it.size < row.pieces.size && row.pieces.windowed(it.size).contains(it) }) row.copy(own = true) else row
        }.sortedByDescending { it.pieces.size * 2 + if (it.own) 1 else 0 }
    }
    private val byKind = words.groupBy { it.kind }
    private val topics = words.filter { it.kind in QUESTION }
    internal val months by lazy {
        val locale = Locale.forLanguageTag(code)
        Month.entries.flatMap { m -> listOf(TextStyle.FULL, TextStyle.FULL_STANDALONE).map { fold(m.getDisplayName(it, locale)) } }.toSet()
    }

    private fun fold(value: String): String {
        val lower = Normalizer.normalize(value, Normalizer.Form.NFKC).lowercase(Locale.ROOT)
        if (code == "vi") return lower
        val simple = Normalizer.normalize(lower, Normalizer.Form.NFD).replace(ACCENTS, "")
            .replace("ß", "ss").replace("æ", "ae").replace("œ", "oe").replace('ø', 'o').replace('đ', 'd')
            .replace('ı', 'i').replace('ł', 'l').replace('ς', 'σ').replace('ة', 'ه').replace('ى', 'ي').replace('ٱ', 'ا').replace('ँ', 'ं')
        return Normalizer.normalize(simple, Normalizer.Form.NFC)
    }

    private fun pieces(text: String) = text.split(' ').flatMap { word ->
        if (word == "…") listOf(word) else units(word).let { words ->
            words.mapIndexed { i, token -> if (word.endsWith('*') && i == words.lastIndex) token.text + "*" else token.text }
        }
    }

    internal fun units(text: String): List<Word> = buildList {
        for (m in (if (unspaced) UNSEGMENTED else WORDS).findAll(text)) {
            val start = m.range.first
            val end = m.range.last + 1
            if (!m.value.first().isDigit()) {
                add(Word(fold(m.value), start, end))
                continue
            }
            val normal = m.value.map { it.digitToIntOrNull()?.digitToChar() ?: it }.joinToString("")
            val digits = normal.takeWhile { it.isDigit() }
            val number = digits.take(9).toInt()
            val minute = normal.drop(digits.length + 1).toIntOrNull()
            if (minute != null && (number > 23 || minute > 59)) {
                add(Word(digits, start, start + digits.length, number)); add(Word(normal.takeLast(2), end - 2, end, minute))
            } else add(Word(normal, start, end, number, minute, '.' in normal))
        }
    }

    private fun matches(piece: String, word: Word): Boolean {
        if (word.number != null) return false
        fun same(s: String) = if (piece.endsWith('*')) s.startsWith(piece.dropLast(1)) else piece == s
        return same(word.text) || prefixes.any { word.text.length > it.length + 1 && word.text.startsWith(it) && same(word.text.drop(it.length)) }
    }

    internal fun matches(pieces: List<String>, units: List<Word>, at: Int) = at >= 0 && at + pieces.size <= units.size && pieces.indices.all { matches(pieces[it], units[at + it]) }
    internal fun find(kind: String, units: List<Word>, at: Int): Entry? = byKind[kind]?.firstOrNull { matches(it.pieces, units, at) }
    internal fun length(kind: String, units: List<Word>, at: Int) = find(kind, units, at)?.pieces?.size ?: 0
    internal fun has(kind: String, units: List<Word>) = units.indices.any { length(kind, units, it) > 0 }

    private fun end(pieces: List<String>, units: List<Word>, start: Int, i: Int = 0): Int? = when {
        i == pieces.size -> start
        pieces[i] == "…" -> (start..minOf(start + 8, units.size)).firstNotNullOfOrNull { end(pieces, units, it, i + 1) }
        start < units.size && matches(pieces[i], units[start]) -> end(pieces, units, start + 1, i + 1)
        else -> null
    }

    internal fun longest(kind: String, units: List<Word>): IntRange? {
        var longest: IntRange? = null
        for (entry in byKind[kind].orEmpty()) for (i in units.indices) {
            val upper = end(entry.pieces, units, i) ?: continue
            if (upper - i > (longest?.count() ?: 0)) longest = i until upper
        }
        return longest
    }

    fun claimsChange(sentence: String, hasRead: Boolean): Boolean {
        val units = units(sentence)
        if (units.size < 2 && !unspaced) return false
        val namesOne = has("rem", units) || has("cal", units)
        return words.any { entry ->
            (entry.kind == "claim" || !hasRead && entry.kind == "done") && (entry.own || namesOne) && units.indices.any { end(entry.pieces, units, it) != null }
        }
    }

    /** A stand-in sentence only for the router. Exact list questions go straight to the phone. Anything
     * more specific keeps the original question for the brain, along with the matching day facts. */
    fun question(text: String): String? {
        if (text.length > 4096) return null
        val units = units(text)
        val kinds = mutableSetOf<String>()
        var i = 0
        var whole = true
        var owns = false
        while (i < units.size) {
            val hit = topics.firstOrNull { matches(it.pieces, units, i) }
            if (hit == null) { whole = false; i++; continue }
            kinds += hit.kind
            owns = owns || hit.own && hit.kind !in DAYS || hit.kind in OWN
            i += hit.pieces.size
        }
        if ("make" in kinds) return null
        val dated = kinds.any { it in DAYS }
        val late = "late" in kinds && "tomorrow" !in kinds
        val reminders = "rem" in kinds || "late" in kinds
        val calendar = kinds.any { it == "myday" || it == "myweek" || it == "cal" }
        if (reminders || calendar) {
            if (!dated && !owns && !late && !whole) return null
            if (!dated && !late && "myday" !in kinds && "myweek" !in kinds && has("how", units)) return null
        } else if (kinds.any { it in HEALTH }) {
            if (!dated && !owns) return null
            return when {
                "sleep" in kinds -> if (whole) "How did I sleep last night?" else "My sleep today?"
                "heart" in kinds -> "What's my resting heart rate?"
                "weight" in kinds -> "What's my weight?"
                "gym" in kinds -> "Show my recent workouts"
                else -> if (whole) "How active have I been?" else "My steps today?"
            }
        } else if (!dated || !whole || "on" !in kinds && text.trimEnd().lastOrNull() !in setOf('?', '？', '؟', ';')) return null
        val day = when {
            "tomorrow" in kinds -> "tomorrow"
            "next" in kinds -> "next week"
            "week" in kinds || "myweek" in kinds || "after" in kinds -> "this week"
            else -> WEEKDAYS.firstOrNull { it in kinds }?.let { DAY_NAMES.getValue(it) } ?: "today"
        }
        if (calendar && reminders) return "My calendar and ${if (late) "overdue " else ""}reminders $day?"
        if (!reminders) return if (whole) "What's on $day?" else "My calendar $day?"
        if (late) return if (whole) "Anything overdue?" else "My overdue reminders?"
        if (!dated) return if (whole) "Show my reminders" else "My reminders?"
        return if (whole) "What's due $day?" else "My reminders due $day?"
    }

    fun routed(text: String): String = question(text) ?: text.takeIf { Questions.direct(it) != null || ENGLISH.containsMatchIn(it) }.orEmpty()

    companion object {
        private val cache = ConcurrentHashMap<String, AskLanguage>()
        // Android uses ICU, where both braces must be escaped even though the JVM permits a bare closing one.
        private val HOLE = Regex("\\{[^}]*\\}")
        private val ACCENTS = Regex("[\u0300-\u036f\u0591-\u05c7\u0640\u064b-\u065f\u0670\u093c]")
        private const val DIGITS = "\\p{Nd}{1,2}[:.：]\\p{Nd}{2}(?!\\p{Nd}|[:.]\\p{Nd})|\\p{Nd}+"
        private const val SCRIPTS = "\u0e00-\u0e7f\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\uff66-\uff9f"
        private val WORDS = Regex("$DIGITS|[\\p{L}\\p{M}]+")
        private val UNSEGMENTED = Regex("$DIGITS|[\\p{L}\\p{M}&&[$SCRIPTS]]|[\\p{L}\\p{M}&&[^$SCRIPTS]]+")
        private val ENGLISH = Regex("(?i)\\b(?:my|today|tomorrow|yesterday|what|which|when|have i|did i|do i|am i|is there|how|any|overdue)\\b")
        internal val DAY_NAMES = mapOf("sun" to "Sunday", "mon" to "Monday", "tue" to "Tuesday", "wed" to "Wednesday", "thu" to "Thursday", "fri" to "Friday", "sat" to "Saturday")
        internal val WEEKDAYS = DAY_NAMES.keys
        private val DAYS = WEEKDAYS + setOf("today", "tonight", "tomorrow", "after", "week", "next", "past")
        private val OWN = setOf("mine", "myday", "myweek")
        private val HEALTH = setOf("sleep", "move", "heart", "weight", "gym")
        private val SUBJECTS = HEALTH + setOf("cal", "rem", "late", "on")
        private val QUESTION = SUBJECTS + DAYS + OWN + setOf("ask", "make", "fill")

        fun forLocale(locale: Locale): AskLanguage? = of(when (locale.language) {
            "zh" -> if (locale.script == "Hant" || locale.country in listOf("TW", "HK", "MO")) "zh-Hant" else "zh-Hans"
            "pt" -> if (locale.country == "PT") "pt-PT" else "pt-BR"
            "iw" -> "he"; "in" -> "id"; "no" -> "nb"
            else -> locale.language
        })

        fun of(code: String): AskLanguage? {
            if (code == "en") return null
            cache[code]?.let { return it }
            val data = AskLanguage::class.java.getResourceAsStream("/ask/$code.txt")?.bufferedReader()?.use { it.readText() } ?: return null
            return cache.getOrPut(code) { AskLanguage(code, data) }
        }
    }
}
