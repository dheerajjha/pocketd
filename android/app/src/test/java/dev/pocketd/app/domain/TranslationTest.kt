package dev.pocketd.app.domain

import dev.pocketd.app.domain.day.Questions
import dev.pocketd.app.domain.day.WriteCommand
import dev.pocketd.app.domain.language.AskCommand
import dev.pocketd.app.domain.language.AskLanguage
import dev.pocketd.app.domain.language.CommandReading
import dev.pocketd.app.domain.language.command
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Test
import org.w3c.dom.Element
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

class TranslationTest {
    private val folder = File("src/main/res")
    private val codes = folder.resolve("xml/locales.xml").readLines().mapNotNull { Regex("android:name=\"(.*?)\"").find(it)?.groupValues?.get(1) }
    private fun strings(code: String): Map<String, String> {
        val suffix = when (code) {
            "en" -> ""; "he" -> "-iw"; "id" -> "-in"; "zh-Hans" -> "-zh-rCN"; "zh-Hant" -> "-zh-rTW"
            else -> "-" + code.replace("-", "-r")
        }
        val doc = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(folder.resolve("values$suffix/strings.xml"))
        val nodes = doc.getElementsByTagName("string")
        return (0 until nodes.length).map { nodes.item(it) as Element }.filter { it.getAttribute("translatable") != "false" }.associate {
            it.getAttribute("name") to it.textContent.removeSurrounding("\"").replace("\\'", "'")
        }
    }

    @Test fun eachLocaleIsCompleteAndUsesTheSameArguments() {
        assertEquals(34, codes.distinct().size)
        val en = strings("en")
        val spec = Regex("%[1-9]\\$[sd]")
        fun slots(text: String) = spec.findAll(text).map { it.value }.sorted().toList()
        for (code in codes) {
            val translated = strings(code)
            assertEquals(code, en.keys, translated.keys)
            for ((key, text) in translated) {
                assertFalse("$code $key", Regex("iPhone|iPad|iOS\\b|Apple Account|App Store|@\\s*(?:info|action):").containsMatchIn(text))
                assertEquals("$code $key", slots(en.getValue(key)), slots(text))
            }
        }
    }

    @Test fun typedSuggestionsAndReminderStemsWorkInEveryLanguage() {
        val en = strings("en")
        val keys = "today tomorrow this_week next_week overdue due_today due_tomorrow due_this_week slept steps".split(' ').map { "ask_$it" }
        val errors = mutableListOf<String>()
        for (code in codes - "en") {
            val translated = strings(code)
            val dictionary = AskLanguage.of(code)!!
            for (key in keys) {
                val text = translated.getValue(key)
                val expected = Questions.direct(en.getValue(key))
                assertNotNull(key, expected)
                val plan = Questions.plan(dictionary.routed(text))
                if (plan != dev.pocketd.app.domain.day.QuestionPlan.Direct(expected!!) || dictionary.command(text) != CommandReading.None) errors += "$code $text -> $plan ${dictionary.command(text)}"
            }
            val prompt = translated.getValue("remind_stem") + "Zürich 7000 XK"
            val command = dictionary.command(prompt)
            if (command != CommandReading.Understood(AskCommand(WriteCommand.Kind.REMINDER, "Zürich 7000 XK"))) errors += "$code $prompt -> $command"
        }
        assertEquals(emptyList<String>(), errors)
    }
}
