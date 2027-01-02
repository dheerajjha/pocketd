package dev.pocketd.app.data

import android.app.Notification
import android.content.Context
import android.content.pm.ServiceInfo
import android.os.Build
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.ForegroundInfo
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import dev.pocketd.app.PocketdApp
import dev.pocketd.app.BuildConfig
import dev.pocketd.app.domain.brain.DownloadError
import dev.pocketd.app.domain.brain.DownloadException
import dev.pocketd.app.domain.brain.DownloadProgress
import dev.pocketd.app.domain.brain.ModelRecord
import dev.pocketd.app.domain.brain.ModelTransfer
import dev.pocketd.app.domain.server.WireJson
import dev.pocketd.app.notify.Notifications
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.takeWhile
import kotlinx.coroutines.flow.update
import kotlinx.serialization.encodeToString
import java.util.concurrent.TimeUnit

/** Every brain on its way, whoever asked for it: a tap on this phone or a request from a laptop. */
class Downloads(private val context: Context, private val store: ModelStore) {
    private val _transfers = MutableStateFlow<Map<String, ModelTransfer>>(emptyMap())
    val transfers: StateFlow<Map<String, ModelTransfer>> = _transfers.asStateFlow()

    @Synchronized fun start(model: ModelRecord) {
        if (store.isInstalled(model.id) || _transfers.value[model.id]?.isActive == true) return
        put(ModelTransfer(model, ModelTransfer.State.Waiting, _transfers.value[model.id]?.progress))
        // adb reverse serves the debug hub over loopback even without a validated internet connection.
        val local = BuildConfig.DEBUG && (context.applicationContext as PocketdApp).graph.hub.startsWith("http://127.0.0.1:")
        val work = OneTimeWorkRequestBuilder<DownloadWorker>()
            .setInputData(workDataOf(DownloadWorker.MODEL to WireJson.encodeToString(model)))
            .setConstraints(Constraints.Builder().setRequiredNetworkType(if (local) NetworkType.NOT_REQUIRED else NetworkType.CONNECTED).build())
            .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 15, TimeUnit.SECONDS)
            .addTag(DownloadWorker.TAG)
            .build()
        WorkManager.getInstance(context).enqueueUniqueWork(DownloadWorker.name(model.id), ExistingWorkPolicy.REPLACE, work)
    }

    /** Cancelling is a decision, so the bytes go too. A lost connection is not, and keeps them. */
    fun cancel(model: ModelRecord) {
        WorkManager.getInstance(context).cancelUniqueWork(DownloadWorker.name(model.id))
        _transfers.update { it - model.id }
        store.discardPartial(model)
    }

    fun put(transfer: ModelTransfer) = _transfers.update { it + (transfer.record.id to transfer) }
    fun clear(id: String) = _transfers.update { it - id }

    /** Progress for a laptop that asked over HTTP. The download is the phone's and doesn't stop when the laptop leaves. */
    fun pull(model: ModelRecord): Flow<DownloadProgress> = flow {
        if (store.isInstalled(model.id)) { emit(DownloadProgress(model.sizeBytes, model.sizeBytes)); return@flow }
        start(model)
        transfers.takeWhile { !store.isInstalled(model.id) }.collect { all ->
            when (val state = all[model.id]?.state) {
                null -> if (!store.isInstalled(model.id)) throw DownloadException(DownloadError.INTERRUPTED, "the download was cancelled on the phone")
                is ModelTransfer.State.Failed -> throw DownloadException(state.error)
                else -> all[model.id]?.progress?.let { emit(it) }
            }
        }
        emit(DownloadProgress(model.sizeBytes, model.sizeBytes))
    }
}

class DownloadWorker(context: Context, parameters: WorkerParameters) : CoroutineWorker(context, parameters) {
    private val graph = (context.applicationContext as PocketdApp).graph

    override suspend fun doWork(): Result {
        val model = WireJson.decodeFromString<ModelRecord>(inputData.getString(MODEL) ?: return Result.failure())
        val downloads = graph.downloads
        val startedAt = System.nanoTime()
        // Without this Android stops a background download after ten minutes, and the big ones take longer.
        runCatching { setForeground(info(model, null)) }
        var shown = 0
        return try {
            graph.store.download(model, onChecking = { downloads.put(ModelTransfer(model, ModelTransfer.State.Checking, downloads.transfers.value[model.id]?.progress)) }) { progress ->
                downloads.put(ModelTransfer(model, ModelTransfer.State.Running, progress))
                val percent = (progress.fraction * 100).toInt()
                if (percent != shown) { shown = percent; Notifications.update(applicationContext, id(model.id), notification(model, progress)) }
            }
            graph.brains.arrived(model, (System.nanoTime() - startedAt) / 1e9)
            downloads.clear(model.id)
            Result.success()
        } catch (e: CancellationException) {
            throw e
        } catch (e: DownloadException) {
            val kept = downloads.transfers.value[model.id]?.progress
            if (e.resumable) {
                downloads.put(ModelTransfer(model, ModelTransfer.State.Paused(e.error), kept))
                Result.retry()
            } else {
                graph.brains.failed(model, e.error)
                downloads.put(ModelTransfer(model, ModelTransfer.State.Failed(e.error), kept))
                Result.failure()
            }
        } catch (_: Exception) {
            // Storage can disappear between checking free space and writing a chunk or the manifest.
            graph.brains.failed(model, DownloadError.SERVER)
            downloads.put(ModelTransfer(model, ModelTransfer.State.Failed(DownloadError.SERVER)))
            Result.failure()
        }
    }

    override suspend fun getForegroundInfo() = info(WireJson.decodeFromString(inputData.getString(MODEL)!!), null)

    private fun info(model: ModelRecord, progress: DownloadProgress?): ForegroundInfo {
        val notification = notification(model, progress)
        return if (Build.VERSION.SDK_INT >= 29) ForegroundInfo(id(model.id), notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC) else ForegroundInfo(id(model.id), notification)
    }

    private fun notification(model: ModelRecord, progress: DownloadProgress?): Notification = Notifications.download(applicationContext, model, progress)

    companion object {
        const val MODEL = "model"
        const val TAG = "download"
        fun name(id: String) = "download:$id"
        fun id(model: String) = 1000 + (model.hashCode() and 0xFFFF)
    }
}
