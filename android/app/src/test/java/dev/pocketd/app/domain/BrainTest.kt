package dev.pocketd.app.domain

import dev.pocketd.app.domain.brain.BrainRecommendation
import dev.pocketd.app.domain.brain.BrainStatus
import dev.pocketd.app.domain.brain.DayAccess
import dev.pocketd.app.domain.brain.DeviceBudget
import dev.pocketd.app.domain.brain.DownloadProgress
import dev.pocketd.app.domain.brain.Fit
import dev.pocketd.app.domain.brain.HubSearch
import dev.pocketd.app.domain.brain.LoadFailure
import dev.pocketd.app.domain.brain.ModelCatalog
import dev.pocketd.app.domain.brain.ModelRecord
import dev.pocketd.app.domain.brain.ModelTransfer
import dev.pocketd.app.domain.brain.ProgressThrottle
import dev.pocketd.app.domain.brain.Support
import dev.pocketd.app.domain.brain.TransferPace
import dev.pocketd.app.domain.brain.dayAccess
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private const val GB = 1_073_741_824L
private fun phone(gigabytes: Int) = DeviceBudget(gigabytes * GB)
private fun brain(id: String, bytes: Long, tools: Support = Support.YES, vision: Boolean = false) = ModelRecord(
    id, id, "someone/$id", "$id.litertlm", parameters = "1B", quantization = "8-bit", sizeBytes = bytes, contextLength = 4096, license = "MIT", vision = vision, toolSupport = tools, measuredBytes = bytes,
)

class CatalogueTest {
    @Test fun everyBrainIsPinnedToOneCommitAndCarriesItsExactSize() {
        for (model in ModelCatalog.all) {
            assertTrue(model.id, Regex("[0-9a-f]{40}").matches(model.revision))
            assertTrue(model.id, model.sizeBytes > 100_000_000)
            assertTrue(model.id, model.filename.endsWith(HubSearch.SUFFIX))
            assertTrue(model.id, Regex("[a-z0-9.-]+").matches(model.id))
            assertEquals("https://huggingface.co/${model.repoId}/resolve/${model.revision}/${model.filename}?download=true", model.downloadUrl())
        }
        assertEquals(ModelCatalog.all.size, ModelCatalog.all.map { it.id }.toSet().size)
    }

    @Test fun onlyBrainsSeenToGetADayRightAreSaidToReadOne() {
        assertEquals(listOf("gemma-4-e2b", "gemma-4-e4b"), ModelCatalog.all.filter { it.dayAccess.readsYourDay }.map { it.id })
        // The catalogue outranks whatever an older build wrote down about the same brain.
        assertEquals(DayAccess.CHAT_ONLY, ModelCatalog.find("smollm2-360m")!!.copy(toolSupport = Support.YES).dayAccess)
        assertEquals(DayAccess.CHAT_ONLY, brain("unknown", 1, Support.UNKNOWN).dayAccess)
    }

    @Test fun aMeasurementOutranksTheGuess() {
        val guessed = brain("a", 1_000_000_000).copy(measuredBytes = null)
        assertEquals(1_250_000_000L + 512 * 1024 * 1024, guessed.estimatedResidentBytes)
        assertEquals(950_000_000L, ModelCatalog.find("smollm2-360m")!!.estimatedResidentBytes)
    }

    @Test fun theListShowsEachBrainOnceAndTheCuratedNameWins() {
        val renamed = ModelCatalog.all[0].copy(displayName = "Something else")
        val listed = ModelCatalog.listing(listOf(renamed, brain("mine", 1)), listOf(brain("coming", 1)))
        assertEquals(ModelCatalog.all.map { it.id } + "mine" + "coming", listed.map { it.id })
        assertEquals("Gemma 4 E2B", listed[0].displayName)
    }
}

class BudgetTest {
    @Test fun theMeterUsesWorkingMemoryAndTheSameBudgetAsTheFitDecision() {
        val light = brain("starter", GB).copy(sizeBytes = 2 * GB)
        assertEquals(.5f, phone(4).fill(light), .0001f)
        assertEquals(.25f, DeviceBudget(4 * GB, 4 * GB).fill(light), .0001f)
        assertEquals(1f, phone(2).fill(brain("large", 3 * GB)), 0f)
        assertEquals(1f, DeviceBudget(0).fill(light), 0f)
    }

    @Test fun halfThePhoneIsTheBrainsAndSeventyPercentOfThatIsComfortable() {
        assertEquals(4 * GB, phone(8).usableBytes)
        assertEquals(Fit.COMFORTABLE, phone(8).fit((2.8 * GB).toLong()))
        assertEquals(Fit.TIGHT, phone(8).fit((2.9 * GB).toLong()))
        assertEquals(Fit.TIGHT, phone(8).fit(4 * GB))
        assertEquals(Fit.WILL_NOT_FIT, phone(8).fit(4 * GB + 1))
    }

    @Test fun aBrainThatHasRunHereWidensTheBudgetAndNothingNarrowsIt() {
        assertEquals(3 * GB, DeviceBudget(4 * GB, provenBytes = 3 * GB).usableBytes)
        assertEquals(2 * GB, DeviceBudget(4 * GB, provenBytes = 1).usableBytes)
        assertEquals("never more than there is", 4 * GB, DeviceBudget(4 * GB, provenBytes = 9 * GB).usableBytes)
    }

    @Test fun oneAnswerForEachPhone() {
        for ((gigabytes, expected) in listOf(3 to null, 4 to "gemma-4-e2b", 6 to "gemma-4-e2b", 8 to "gemma-4-e2b", 12 to "gemma-4-e2b", 16 to "gemma-4-e2b")) assertEquals("$gigabytes GB", expected, BrainRecommendation.recommended(phone(gigabytes))?.id)
        assertEquals(Fit.TIGHT, phone(4).fit(ModelCatalog.all[0]))
        assertEquals(Fit.COMFORTABLE, phone(6).fit(ModelCatalog.all[0]))
    }

    @Test fun aRecommendationAlwaysReadsTheDayAndAlwaysFits() {
        for (gigabytes in 1..24) BrainRecommendation.recommended(phone(gigabytes))?.let {
            assertTrue(it.dayAccess.readsYourDay)
            assertTrue(phone(gigabytes).fit(it).isDownloadable)
        }
        assertNull(BrainRecommendation.recommended(phone(8), listOf(brain("chat", GB, Support.NO), brain("untested", GB, Support.UNKNOWN))))
    }

    @Test fun withoutAComfortableStarterTheSmallestReaderIsNext() {
        val starter = ModelCatalog.all[0].copy(measuredBytes = 3 * GB)
        val small = brain("small", GB); val other = brain("other", 2 * GB)
        assertEquals(small, BrainRecommendation.recommended(phone(8), listOf(starter, other, small)))
        assertNull(BrainRecommendation.offer(phone(8), listOf(other), listOf(starter, other, small)))
        assertEquals(small, BrainRecommendation.offer(phone(8), listOf(brain("chat", GB, Support.NO)), listOf(starter, small)))
    }

    @Test fun whatIsLeftToDownloadStartsWithBrainsThatReadTheDay() {
        assertEquals(listOf("gemma-4-e4b", "smolvlm2-500m", "smollm2-360m"), BrainRecommendation.toDownload(setOf("gemma-4-e2b"), ModelCatalog.all).map { it.id })
    }
}

class HubSearchTest {
    private fun repository(id: String, vararg files: String, downloads: Int = 0, tag: String? = null, tags: List<String> = emptyList(), gated: String = "false") =
        HubSearch.repositories("""[{"id":"$id","downloads":$downloads,"gated":$gated,${tag?.let { "\"pipeline_tag\":\"$it\"," }.orEmpty()}"tags":${tags.map { "\"$it\"" }},"siblings":${files.map { "{\"rfilename\":\"$it\"}" }}}]""")[0]

    @Test fun buildsForOneChipABrowserOrAMacAreNotForPhones() {
        for (name in listOf("Qwen3_1.7B.litertlm", "Phi-4-mini-instruct_multi-prefill-seq_q8_ekv4096.litertlm", "gemma-4-E2B-it.litertlm", "SmolLM2_360M_instruct.litertlm")) assertTrue(name, HubSearch.isForPhones(name))
        for (name in listOf("gemma3-1b-it-int4-web.litertlm", "Gemma3-1B-IT_q4_ekv1280_sm8750.litertlm", "model.qualcomm.sm8650.litertlm", "Gemma3-1B-IT_seq128_q4_ekv1280.mt6993.litertlm", "gemma-4-E2B-it-gpu.litertlm", "thing_google_tensor_g5.litertlm", "x-coreai.litertlm")) assertFalse(name, HubSearch.isForPhones(name))
    }

    @Test fun onlySomethingToTalkToIsListed() {
        assertTrue(HubSearch.isListable(repository("a/Qwen3-1.7B", "q.litertlm", tag = "text-generation")))
        assertTrue(HubSearch.isListable(repository("a/Qwen3-1.7B", "q.litertlm")))
        assertFalse("no file a phone can run", HubSearch.isListable(repository("a/Qwen3-1.7B", "q-web.litertlm", "readme.md")))
        assertFalse(HubSearch.isListable(repository("a/whisper-small", "w.litertlm", tag = "text-generation")))
        assertFalse(HubSearch.isListable(repository("a/embedding-gemma", "e.litertlm")))
        assertFalse(HubSearch.isListable(repository("a/speech", "s.litertlm", tag = "text-to-speech")))
        assertFalse(HubSearch.isListable(repository("a/Qwen-uncensored", "q.litertlm")))
    }

    @Test fun aGatedRepositorySaysSoHoweverItIsWritten() {
        assertFalse(repository("a/b").gated)
        assertTrue(repository("a/b", gated = "\"auto\"").gated)
        assertTrue(repository("a/b", gated = "\"manual\"").gated)
    }

    @Test fun theNameSaysHowBigItIs() {
        assertEquals(3.8, HubSearch.statedBillions("Phi-4-3.8B")!!, 0.0)
        assertEquals(0.36, HubSearch.statedBillions("SmolLM2-360M-Instruct")!!, 1e-9)
        assertNull(HubSearch.statedBillions("model-8bit"))
        assertNull(HubSearch.statedBillions("Phi-4-mini-instruct"))
    }

    @Test fun resultsPutTheBestFitFirstAndLeaveOutWhatCannotRun() {
        val found = listOf(repository("a/Huge-70B", "h.litertlm", downloads = 9000), repository("a/Nameless", "n.litertlm", downloads = 500), repository("a/Small-0.6B", "s.litertlm", downloads = 5), repository("a/Smaller-0.3B", "t.litertlm", downloads = 50))
        assertEquals(listOf("a/Smaller-0.3B", "a/Small-0.6B", "a/Nameless"), HubSearch.ranked(found, phone(8)).map { it.id })
    }

    @Test fun aFoundFileIsChatOnlyUntilSomebodyChecksIt() {
        val file = HubSearch.files("""[{"path":"Phi-4-mini_q8_ekv4096.litertlm","size":3910090752},{"path":"readme.md","size":1},{"path":"a-web.litertlm","size":5}]""").single()
        assertEquals("q8", file.quantization)
        val record = HubSearch.record("litert-community/Phi-4-mini-instruct", file)
        assertEquals("litert-community-phi-4-mini-q8-ekv4096", record.id)
        assertEquals(DayAccess.CHAT_ONLY, record.dayAccess)
        assertEquals(3_910_090_752, record.sizeBytes)
    }
}

class TransferTest {
    @Test fun atMostFiveReportsASecondAndAlwaysTheEnds() {
        val throttle = ProgressThrottle()
        assertEquals(11, (0..2000).count { throttle.admits(it.toLong(), 100_000, it.toLong()) })
        val other = ProgressThrottle()
        assertTrue(other.admits(1, 100, 0)); assertFalse(other.admits(2, 100, 10)); assertTrue("the end is never dropped", other.admits(100, 100, 20))
    }

    @Test fun noTimeLeftBeforeThereIsOneWorthSaying() {
        val pace = TransferPace()
        pace.observe(0, 0.0); pace.observe(5_000_000, 1.0)
        assertNull(pace.secondsLeft(5_000_000, 100_000_000))
        pace.observe(12_000_000, 2.5)
        assertNotNull(pace.bytesPerSecond)
    }

    @Test fun aSteadyDownloadHasASteadyTimeLeft() {
        val pace = TransferPace()
        for (second in 0..10) pace.observe(second * 5_000_000L, second.toDouble())
        assertEquals(5_000_000.0, pace.bytesPerSecond!!, 1.0)
        assertEquals(200.0, pace.secondsLeft(0, 1_000_000_000)!!, 1.0)
    }

    @Test fun aSlowerNetworkIsNoticedWithinSeconds() {
        val pace = TransferPace()
        var bytes = 0L
        for (second in 0..20) { pace.observe(bytes, second.toDouble()); bytes += 10_000_000 }
        for (second in 21..40) { bytes += 1_000_000; pace.observe(bytes, second.toDouble()) }
        assertTrue(pace.bytesPerSecond!! < 1_500_000)
    }

    @Test fun aResumedDownloadMeasuresOnlyWhatArrivesNow() {
        val pace = TransferPace()
        for (second in 0..5) pace.observe(900_000_000 + second * 2_000_000L, second.toDouble())
        assertEquals(2_000_000.0, pace.bytesPerSecond!!, 1.0)
    }

    @Test fun theGuessBeforehandIsOrdinaryWifi() { assertEquals(9, TransferPace.expectedMinutes(2_481_831_936)); assertEquals(1, TransferPace.expectedMinutes(1)) }
}

class BrainStatusTest {
    private val reader = ModelCatalog.all[0]
    private val chatter = ModelCatalog.find("smollm2-360m")!!
    private val coming = ModelTransfer(reader, ModelTransfer.State.Running, DownloadProgress(1, 4, 130.0))

    @Test fun theMostUsefulTruthWins() {
        assertEquals(BrainStatus.Loading, BrainStatus.derive(reader, true, coming, true, LoadFailure.OTHER))
        assertEquals(BrainStatus.Ready, BrainStatus.derive(reader, false, coming, true, null))
        assertEquals(BrainStatus.CannotReadYourDay, BrainStatus.derive(chatter, false, coming, true, null))
        assertEquals("a download is the way out of a failure", BrainStatus.Arriving(0.25, 3), BrainStatus.derive(null, false, coming, true, LoadFailure.OUT_OF_MEMORY))
        assertEquals(BrainStatus.Failed(LoadFailure.OUT_OF_MEMORY), BrainStatus.derive(null, false, null, true, LoadFailure.OUT_OF_MEMORY))
        assertEquals(BrainStatus.None(false), BrainStatus.derive(null, false, null, false, null))
    }

    @Test fun minutesAreRoundedUpAndNeverZero() {
        assertEquals(1, BrainStatus.minutes(3.0)); assertEquals(2, BrainStatus.minutes(61.0)); assertNull(BrainStatus.minutes(0.0)); assertNull(BrainStatus.minutes(Double.POSITIVE_INFINITY)); assertNull(BrainStatus.minutes(1e9))
    }

    @Test fun aNewBrainNeverTakesOverFromOneThatReadsTheDay() {
        assertFalse(BrainStatus.shouldUseArrival(BrainStatus.Ready, reader))
        assertTrue(BrainStatus.shouldUseArrival(BrainStatus.CannotReadYourDay, reader))
        assertFalse(BrainStatus.shouldUseArrival(BrainStatus.CannotReadYourDay, chatter))
        assertTrue(BrainStatus.shouldUseArrival(BrainStatus.None(false), chatter))
    }
}
