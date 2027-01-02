package com.klipo.klipo_mobile.export

import android.content.Context
import android.os.Build
import android.util.Log
import com.klipo.klipo_mobile.R
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.ExportJob
import com.klipo.klipo_mobile.engine.ExportListener
import com.klipo.klipo_mobile.engine.ExportWarning
import com.klipo.klipo_mobile.engine.ExportRunner
import com.klipo.klipo_mobile.engine.MediaInspector
import com.klipo.klipo_mobile.engine.isOutOfSpace
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.IOException
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Exports the outputs of a batch one after another and reports each outcome: the state goes to the
 * [ExportCoordinator.store] (through the [BatchReducer] rules) and the events to the UI.
 *
 * Threads: every entry point (the service callbacks, the Media3 listener, which uses the main looper, and
 * the [scope] coroutines) runs on the main thread, so the fields here need no synchronisation. The only
 * check-and-set that matters, "did this output already end?", lives in the store.
 */
internal class BatchRunner(
    private val context: Context,
    private val scope: CoroutineScope,
    private val inspector: MediaInspector,
    private val exporter: ExportRunner,
    private val coordinator: ExportCoordinator,
    private val notifier: ExportNotifier,
) {
    private var job: ExportJob? = null
    private var output: ExportOutput? = null
    private var lastNotifiedPercent = -1
    private var targetEnded: CompletableDeferred<Unit>? = null

    // The overlays of this batch are closed once: by the end of the run, or by close() when it never ran.
    private var overlaysClosed = false

    private val store get() = coordinator.store

    /** Exports every target in turn; returns once the batch ended and its result notification was shown. */
    suspend fun run(request: ExportRequest) {
        overlaysClosed = false
        withContext(Dispatchers.IO) { ExportOutput.deleteStalePending(context) }
        if (!hasRoomForBatch(request)) return
        for ((i, target) in request.targets.withIndex()) {
            if (store.state.value.aborted) break
            beginTarget(i)
            exportOne(request, target)
        }
        endBatch()
    }

    /** Stops the current output and skips the rest of the batch. */
    fun abort(error: EngineException) {
        job?.cancel()
        if (!store.state.value.targetEnded) discardOutput()
        report(store.apply(BatchEvent.Abort(error)), error)
    }

    /** Releases what the batch holds when the service goes away. */
    fun close() {
        job?.cancel()
        closeOverlays()
        if (!store.state.value.targetEnded) discardOutput()
    }

    /**
     * Checks once that every output of the batch fits together. When it does not, the whole batch fails at once: the
     * first output reports it and the rest are reported as skipped.
     */
    private suspend fun hasRoomForBatch(request: ExportRequest): Boolean {
        val fits = try {
            withContext(Dispatchers.IO) {
                val sources = request.clips.filterNot { it.isImage }.map { it.sourceUri }.distinct()
                val durations = sources.associateWith { inspector.probe(it).durationUs }
                val outputs = request.targets.map { (if (it.audioOnly) 0.0 else it.frame?.pixelRatio ?: 1.0) to it.options.quality.factor }
                // Android 10 writes through a temporary copy (see ExportOutput).
                val copies = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) 1 else 2
                ExportStorage.hasRoomForAll(context, request.clips, request.audios, durations, outputs, copies)
            }
        } catch (e: EngineException) {
            // Unreadable source: the per-output export reports it with its own error.
            Log.w(TAG, "Cannot estimate the batch size", e)
            true
        }
        if (fits) return true
        beginTarget(0)
        val error = EngineException(EngineErrorCode.NO_SPACE, "Not enough free space")
        report(store.apply(BatchEvent.Abort(error)), error)
        endBatch()
        return false
    }

    private fun beginTarget(i: Int) {
        job = null
        output = null
        lastNotifiedPercent = -1
        targetEnded = CompletableDeferred()
        store.beginTarget(i)
        notifier.showProgress(store.state.value, 0)
    }

    /** Runs one target and returns once it ended, saved or failed. */
    private suspend fun exportOne(request: ExportRequest, target: ExportTarget) {
        val clips = request.clips
        try {
            ExportStorage.clearTemp(context)
            val created = withContext(Dispatchers.IO) {
                val created = ExportOutput.create(context, target.fileName ?: displayName(target.audioOnly), OutputSpec.of(target.audioOnly))
                // Anything failing before the output is handed over must not leave its pending row and open file.
                try {
                    val sources = clips.filterNot { it.isImage }.map { it.sourceUri }.distinct()
                    val infos = sources.associateWith { inspector.probe(it) }
                    val durations = infos.mapValues { it.value.durationUs }
                    // An audio-only output writes no video.
                    val ratio = if (target.audioOnly) 0.0 else target.frame?.pixelRatio ?: 1.0
                    if (!ExportStorage.hasRoomFor(context, clips, request.audios, durations, created.copies, ratio, target.options.quality.factor)) {
                        throw EngineException(EngineErrorCode.NO_SPACE, "Not enough free space")
                    }
                } catch (t: Throwable) {
                    created.discard()
                    throw t
                }
                created
            }
            output = created
            if (store.state.value.targetEnded) {
                discardOutput()
            } else {
                job = if (target.audioOnly) {
                    exporter.startAudioExport(request.audios, created.path, Listener(created))
                } else {
                    exporter.startExport(clips, request.audios, target.frame, target.options, request.overlays, created.path, Listener(created))
                }
            }
        } catch (e: EngineException) {
            Log.w(TAG, "Export of output ${store.state.value.index + 1} failed", e)
            fail(e)
        } catch (e: IOException) {
            Log.w(TAG, "Cannot create the output", e)
            fail(EngineException(EngineErrorCode.EXPORT_FAILED, e.message ?: "Cannot create the output", e))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // Anything unexpected ends this output like a failure instead of crashing the app, and the pending
            // output is discarded.
            Log.e(TAG, "Export of output ${store.state.value.index + 1} failed unexpectedly", e)
            fail(EngineException(EngineErrorCode.EXPORT_FAILED, e.message ?: "Export failed", e))
        }
        targetEnded?.await()
    }

    /** Closes this batch's shared overlays, once; a later batch's are not touched. */
    private fun closeOverlays() {
        if (!overlaysClosed) {
            overlaysClosed = true
            exporter.endExportBatch()
        }
    }

    /** Ends the session: one summary notification for the whole batch. */
    private fun endBatch() {
        closeOverlays()
        coordinator.finish()
        notifier.showResult(store.state.value)
    }

    private inner class Listener(private val target: ExportOutput) : ExportListener {
        override fun onProgress(percent: Int) {
            if (store.state.value.targetEnded || percent == lastNotifiedPercent) return
            lastNotifiedPercent = percent
            store.setPercent(percent)
            notifier.showProgress(store.state.value, percent)
            coordinator.events?.onProgress(percent)
        }

        override fun onCompleted(warnings: List<ExportWarning>) {
            if (store.state.value.targetEnded) return
            notifier.showProgress(store.state.value, null)
            scope.launch {
                try {
                    val uri = withContext(Dispatchers.IO) {
                        // A cancel may have landed while this was queued.
                        if (store.state.value.targetEnded) null else target.publish()
                    } ?: return@launch
                    // A cancel may also land while publishing: then the video must not stay in the gallery.
                    if (!succeed(uri.toString(), warnings)) {
                        withContext(Dispatchers.IO) { ExportOutput.deletePublished(context, uri) }
                    }
                } catch (e: IOException) {
                    Log.w(TAG, "Cannot publish the output", e)
                    fail(EngineException(EngineErrorCode.NO_SPACE.takeIf { e.isOutOfSpace() } ?: EngineErrorCode.EXPORT_FAILED, e.message ?: context.getString(R.string.export_cannot_save), e))
                } catch (e: SecurityException) {
                    Log.w(TAG, "Cannot publish the output", e)
                    fail(EngineException(EngineErrorCode.EXPORT_FAILED, e.message ?: context.getString(R.string.export_cannot_save), e))
                }
            }
        }

        override fun onFailed(error: EngineException) = fail(error)
    }

    /** Returns false when the output had already ended (e.g. it was cancelled while publishing). */
    private fun succeed(uri: String, warnings: List<ExportWarning>): Boolean {
        val step = store.apply(BatchEvent.Saved(uri, warnings))
        if (!step.accepted) return false
        output = null
        // The last one frees the coordinator before Dart hears about it.
        if (step.endsBatch) coordinator.finish()
        coordinator.events?.onCompleted(uri, warnings)
        targetEnded?.complete(Unit)
        return true
    }

    private fun fail(error: EngineException) {
        if (store.state.value.targetEnded) return
        discardOutput()
        report(store.apply(BatchEvent.Failed(error)), error)
    }

    /**
     * Frees the session when the step ended the batch, then tells the UI: the error of the output that ran, and,
     * when outputs were skipped, the outcomes of the whole batch once. The outcomes were recorded before, so a
     * re-attached UI sees every one.
     */
    private fun report(step: BatchStep, error: EngineException) {
        if (!step.accepted) return
        if (step.endsBatch) coordinator.finish()
        if (step.reportsOwn) coordinator.events?.onFailed(error)
        if (step.skipped > 0) coordinator.events?.onBatchFinished(step.state.outcomes)
        targetEnded?.complete(Unit)
    }

    private fun discardOutput() {
        val target = output ?: return
        output = null
        // Off the main thread: deleting a large file can take a moment.
        scope.launch(Dispatchers.IO) {
            runCatching { target.discard() }.onFailure { Log.w(TAG, "Cannot discard the export output", it) }
        }
    }

    private fun displayName(audioOnly: Boolean): String {
        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
        return if (audioOnly) "Klipo_audio_$stamp.m4a" else "Klipo_$stamp.mp4"
    }

    private companion object {
        const val TAG = "BatchRunner"
    }
}
