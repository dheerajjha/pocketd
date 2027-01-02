package dev.pocketd.app.domain.brain

/**
 * Pocketd's short list of LiteRT-LM downloads. Other models are reachable through search or `POST /api/models/add`.
 *
 * Every entry is public (a gated repository answers 401 to a download, and Pocketd has no accounts), pinned to the
 * published commit, and carries that file's exact size.
 */
object ModelCatalog {
    /** Preferred wherever it fits: the smallest brain here that was seen to answer questions about a day correctly. */
    const val STARTER_ID = "gemma-4-e2b"

    val all: List<ModelRecord> = listOf(
        // "2B effective" describes the arithmetic, not the file, which carries the whole nested model. Half of it is
        // embeddings the engine reads from storage as it needs them, so it holds far less memory than it weighs.
        ModelRecord(
            id = STARTER_ID, displayName = "Gemma 4 E2B",
            repoId = "litert-community/gemma-4-E2B-it-litert-lm", filename = "gemma-4-E2B-it.litertlm", revision = "c6a1202a829ddd234650c1adaebfa7215c935c8b",
            parameters = "2B effective", quantization = "2, 4 and 8-bit", sizeBytes = 2_481_831_936, contextLength = 32_768,
            license = "Apache-2.0", vision = true, toolSupport = Support.YES, thinks = true,
            // 1,733 MB on a Galaxy S26 Ultra per Google's model card, at half this context.
            measuredBytes = 1_900_000_000,
        ),
        ModelRecord(
            id = "gemma-4-e4b", displayName = "Gemma 4 E4B",
            repoId = "litert-community/gemma-4-E4B-it-litert-lm", filename = "gemma-4-E4B-it.litertlm", revision = "b36a48015f01c40eb6f973fc4dd3b7e67d1f734e",
            parameters = "4B effective", quantization = "2, 4 and 8-bit", sizeBytes = 3_486_040_064, contextLength = 32_768,
            license = "Apache-2.0", vision = true, toolSupport = Support.YES, thinks = true,
        ),
        // Good for a quick check that everything works. Asked about a day it invents one, so it is never offered for that.
        ModelRecord(
            id = "smollm2-360m", displayName = "SmolLM2 360M",
            repoId = "litert-community/SmolLM2-360M-Instruct", filename = "SmolLM2_360M_instruct.litertlm", revision = "327625a06971d1333da38549f7680e30ced80a6e",
            parameters = "360M", quantization = "8-bit", sizeBytes = 373_719_040, contextLength = 8_192,
            license = "Apache-2.0", toolSupport = Support.NO, measuredBytes = 950_000_000,
        ),
        ModelRecord(
            id = "smolvlm2-500m", displayName = "SmolVLM2 500M",
            repoId = "litert-community/SmolVLM2-500M", filename = "SmolVLM2-500M.litertlm", revision = "0243cfa30742de1eb0d43e143199439b32e99260",
            parameters = "500M", quantization = "8-bit", sizeBytes = 363_085_824, contextLength = 2_048,
            license = "Apache-2.0", vision = true, toolSupport = Support.NO,
        ),
    )

    fun find(id: String): ModelRecord? = all.firstOrNull { it.id == id }

    /** Every brain a list here should show: curated, then installed, then on its way. The curated name wins. */
    fun listing(installed: List<ModelRecord>, arriving: List<ModelRecord>): List<ModelRecord> =
        (all + installed + arriving).distinctBy { it.id }
}

/** The one brain Pocketd recommends on this phone. Blind to what is installed: the recommendation is about the phone. */
object BrainRecommendation {
    private val smallestFirst = compareBy<ModelRecord>({ it.sizeBytes }, { it.id })

    fun recommended(budget: DeviceBudget, catalog: List<ModelRecord> = ModelCatalog.all): ModelRecord? {
        val pool = catalog.filter { it.dayAccess.readsYourDay && budget.fit(it).isDownloadable }.sortedWith(smallestFirst)
        val comfortable = pool.filter { budget.fit(it) == Fit.COMFORTABLE }
        return comfortable.firstOrNull { it.id == ModelCatalog.STARTER_ID } ?: comfortable.firstOrNull() ?: pool.firstOrNull()
    }

    /** What to offer somebody who already has [installed]. Nothing, once a brain that reads their day is here. */
    fun offer(budget: DeviceBudget, installed: List<ModelRecord>, catalog: List<ModelRecord> = ModelCatalog.all): ModelRecord? =
        if (installed.any { it.dayAccess.readsYourDay }) null
        else recommended(budget, catalog)?.takeIf { pick -> installed.none { it.id == pick.id } }

    /** The rest of the catalogue in reading order: the brains that read the day first, smallest first within each. */
    fun toDownload(installed: Set<String>, listing: List<ModelRecord>): List<ModelRecord> =
        listing.filter { it.id !in installed }.sortedWith(compareByDescending<ModelRecord> { it.dayAccess.readsYourDay }.then(smallestFirst))
}
