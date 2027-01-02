package dev.pocketd.app.state

import android.app.ActivityManager
import dev.pocketd.app.AppGraph
import dev.pocketd.app.data.Diagnostics.What
import dev.pocketd.app.domain.brain.BrainRecommendation
import dev.pocketd.app.domain.brain.BrainStatus
import dev.pocketd.app.domain.brain.DeviceBudget
import dev.pocketd.app.domain.brain.DownloadError
import dev.pocketd.app.domain.brain.LoadFailure
import dev.pocketd.app.domain.brain.ModelRecord
import dev.pocketd.app.domain.brain.dayAccess
import dev.pocketd.app.domain.inference.InferenceException
import dev.pocketd.app.domain.track.Event
import dev.pocketd.app.domain.track.Schema
import dev.pocketd.app.engine.EngineHost
import dev.pocketd.app.engine.EngineSettings
import dev.pocketd.app.engine.LiteRtEngine
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** Which brain answers, and getting it into memory and out again without anybody having to think about it. */
class Brains(private val graph: AppGraph) {
    data class Failure(val id: String, val reason: LoadFailure)

    private val _loaded = MutableStateFlow<ModelRecord?>(null)
    val loaded: StateFlow<ModelRecord?> = _loaded.asStateFlow()
    private val _loading = MutableStateFlow<String?>(null)
    val loading: StateFlow<String?> = _loading.asStateFlow()
    private val _failure = MutableStateFlow<Failure?>(null)
    val failure: StateFlow<Failure?> = _failure.asStateFlow()
    private val _onGpu = MutableStateFlow(false)
    val onGpu: StateFlow<Boolean> = _onGpu.asStateFlow()

    private val physical by lazy { ActivityManager.MemoryInfo().also { graph.app.getSystemService(ActivityManager::class.java).getMemoryInfo(it) }.totalMem }
    val budget: DeviceBudget get() = DeviceBudget(physical, graph.device.provenBytes)

    private var selectionRevision = 0L
    fun destination() = dev.pocketd.app.domain.chat.VoiceTurn.Destination(chosen()?.id, loaded.value?.id?.takeIf { status.value.canAnswer && loading.value == null }, selectionRevision)

    val engine = LiteRtEngine(object : EngineHost {
        override fun file(model: ModelRecord) = graph.store.file(model)
        override val cacheDir = graph.app.cacheDir.resolve("engine").apply { mkdirs() }
        override var gpuInDoubt get() = graph.device.gpuInDoubt; set(new) { graph.device.gpuInDoubt = new }
        override fun loaded(model: ModelRecord, millis: Long, onGpu: Boolean) {
            if (model.estimatedResidentBytes > graph.device.provenBytes) graph.device.provenBytes = model.estimatedResidentBytes
            _loaded.value = model; _loading.value = null; _failure.value = null; _onGpu.value = onGpu
            graph.diagnostics.note(What.LOADED, model.id + if (onGpu) " gpu" else " cpu", millis)
            graph.track.record(Event.loadSucceeded(model.id, Schema.ramClass(physical), millis))
        }
        override fun failed(model: ModelRecord, error: Exception) {
            val reason = when (error) { is InferenceException.OutOfMemory -> LoadFailure.OUT_OF_MEMORY; is InferenceException.ModelNotFound -> LoadFailure.FILE_MISSING; is InferenceException.Backend -> if ("magic" in error.message.orEmpty() || "INVALID_ARGUMENT" in error.message.orEmpty()) LoadFailure.UNSUPPORTED else LoadFailure.OTHER; else -> LoadFailure.OTHER }
            _loaded.value = null; _loading.value = null; _failure.value = Failure(model.id, reason)
            graph.diagnostics.note(What.LOAD_FAILED, "${model.id} ${reason.wire}")
            graph.track.record(Event.loadFailed(model.id, Schema.ramClass(physical), reason.wire))
        }
    })

    init { graph.scope.launch { graph.device.server.flow.collect { engine.update(EngineSettings(it.maxContextTokens, it.sampling, it.thinksForOthers, it.usesGpu)) } } }

    /** The brain the phone uses: the one chosen, or else one that reads the day, or else whatever is here. */
    fun chosen(): ModelRecord? {
        val here = graph.store.installed.value
        return here.firstOrNull { it.id == graph.device.brain.value } ?: here.firstOrNull { it.dayAccess.readsYourDay } ?: here.firstOrNull()
    }

    val status: StateFlow<BrainStatus> = combine(loaded, loading, failure, graph.downloads.transfers, graph.store.installed) { loaded, loading, failure, transfers, installed ->
        BrainStatus.derive(loaded, loading != null, transfers.values.firstOrNull { it.isActive }, installed.isNotEmpty(), failure?.reason)
    }.stateIn(graph.scope, SharingStarted.Eagerly, BrainStatus.None(graph.store.installed.value.isNotEmpty()))

    private val loadGate = Mutex()

    /** Puts the phone's brain in memory if it isn't, and returns it. Null when there is none, or it wouldn't start. */
    suspend fun ready(): ModelRecord? = loadGate.withLock {
        val want = chosen() ?: return null
        engine.loadedModel()?.let { if (it.id == want.id) return it }
        _loading.value = want.id
        try { engine.load(want); want } catch (e: CancellationException) { throw e } catch (_: Exception) { null } finally { _loading.value = null }
    }

    fun use(model: ModelRecord) {
        selectionRevision++
        graph.device.brain.value = model.id
        graph.scope.launch { graph.chats.stopForBrainChange(); engine.interrupt(); ready(); graph.chats.brainMayBeReady() }
    }

    fun remove(model: ModelRecord) {
        if (chosen()?.id == model.id) selectionRevision++
        graph.scope.launch {
            if (loaded.value?.id == model.id) { graph.chats.stopForBrainChange(); release() }
            if (graph.device.brain.value == model.id) graph.device.brain.value = null
            if (failure.value?.id == model.id) _failure.value = null
            graph.store.delete(model)
        }
    }

    fun download(model: ModelRecord) {
        graph.track.record(Event.downloadStarted(model.id, model.sizeBytes))
        graph.downloads.start(model)
    }

    fun cancelDownload(model: ModelRecord) {
        graph.track.record(Event.downloadCancelled(model.id, ((graph.downloads.transfers.value[model.id]?.fraction ?: 0.0) * 100).toInt()))
        graph.downloads.cancel(model)
    }

    /** The download worker calls these two. A new brain is used at once unless that would take a working one away. */
    fun arrived(model: ModelRecord, seconds: Double) {
        graph.diagnostics.note(What.DOWNLOADED, model.id)
        graph.track.record(Event.downloadCompleted(model.id, seconds))
        graph.scope.launch {
            if (graph.device.brain.value == null || BrainStatus.shouldUseArrival(status.value, model)) {
                selectionRevision++
                graph.device.brain.value = model.id
                if (graph.isInForeground.value) ready()
            }
            graph.chats.brainMayBeReady()
        }
    }

    fun failed(model: ModelRecord, error: DownloadError) {
        graph.diagnostics.note(What.DOWNLOAD_FAILED, "${model.id} ${error.name.lowercase()}")
        graph.track.record(Event.downloadFailed(model.id, when (error) { DownloadError.OFFLINE -> "offline"; DownloadError.INTERRUPTED -> "timed_out"; DownloadError.NO_SPACE -> "insufficient_disk"; DownloadError.TOO_BIG -> "insufficient_memory"; DownloadError.INCOMPLETE, DownloadError.DAMAGED -> "incomplete_bytes"; else -> "http_error" }))
    }

    fun recommended() = BrainRecommendation.recommended(budget)

    // Memory. A brain is a gigabyte or two, so it goes when nobody is using it and comes back when somebody asks.

    private var releasing: Job? = null

    fun keep() { releasing?.cancel(); releasing = null }

    fun releaseSoon() {
        releasing?.cancel()
        releasing = graph.scope.launch { delay(IDLE_MILLIS); releaseIfIdle() }
    }

    fun releaseIfIdle() {
        if (graph.isInForeground.value || graph.device.serverShouldRun.value || graph.chats.isWriting) return
        graph.scope.launch { release() }
    }

    private suspend fun release() {
        val model = loaded.value ?: return
        engine.unload()
        _loaded.value = null
        graph.diagnostics.note(What.RELEASED, model.id)
    }

    private companion object { const val IDLE_MILLIS = 3 * 60_000L }
}
