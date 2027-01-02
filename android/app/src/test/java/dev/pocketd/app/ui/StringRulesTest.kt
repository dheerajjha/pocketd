package dev.pocketd.app.ui

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** Wording that has already cost this product a rejection, or would. It reads the files, so a new string is covered the day it is written. */
class StringRulesTest {
    private val strings = Regex("<(?:string|item)[^>]*>(.*?)</(?:string|item)>", RegexOption.DOT_MATCHES_ALL).findAll(File("src/main/res/values/strings.xml").readText()).map { it.groupValues[1] }.toList()
    private val sources = File("src/main/java").walkTopDown().filter { it.extension == "kt" }.toList()
    private fun none(pattern: String) = assertEquals(emptyList<String>(), strings.filter { Regex(pattern, RegexOption.IGNORE_CASE).containsMatchIn(it) })

    @Test fun nothingBelongsToAnotherPlatform() = none("\\b(?:iphone|ipad|ios|siri|app store|apple|testflight)\\b")
    @Test fun nobodyIsToldWhichButtonToPressOnASystemQuestion() = none("(?:tap|choose|press|select|click)\\s+[“\"']?allow|don.t allow")
    @Test fun theDataIsNeverCalledAnonymous() = none("anonym")
    @Test fun noPriceIsEverWrittenDown() = none("[$€£₹]\\s?\\d|\\d+\\.99")
    @Test fun nothingIsPromisedForLater() = none("coming soon|lorem|todo")
    @Test fun everyQuoteAndApostropheIsAProperOne() = none("\\w'\\w|\\\\\"")

    @Test fun thereIsEnoughToCheck() { assertTrue(strings.size > 500); assertTrue(sources.size > 50) }

    /** Words on screen live in strings.xml. A label typed into a composable is one nobody can translate. */
    @Test fun noScreenSpeaksInKotlin() {
        val typed = sources.filter { "/ui/" in it.path || "/widget/" in it.path || "/notify/" in it.path }.flatMap { file -> Regex("(?:Text|title|text|label|contentDescription)\\s*(?:=|\\()\\s*\"([A-Z][a-z]+[^\"$]*)\"").findAll(file.readText()).map { "${file.name}: ${it.groupValues[1]}" } }
        assertEquals(emptyList<String>(), typed)
    }
}
