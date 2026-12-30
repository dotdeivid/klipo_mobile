package com.klipo.klipo_mobile.export

import android.content.Context
import android.content.Intent
import androidx.core.content.ContextCompat
import com.klipo.klipo_mobile.engine.ExportOptions
import com.klipo.klipo_mobile.engine.OutputFrame
import com.klipo.klipo_mobile.engine.EngineClip
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.EngineOverlay
import com.klipo.klipo_mobile.engine.ExportWarning
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.SharedFlow

/** Receives export events on the main thread. */
interface ExportEvents {
    fun onProgress(percent: Int)

    fun onCompleted(uri: String, warnings: List<ExportWarning>)

    fun onFailed(error: EngineException)

    /**
     * The batch ended with outputs that never ran (skipped after a failure or a cancel): the [outcomes] of every
     * output, by index, sent once. Outputs that ran were reported by [onCompleted] / [onFailed].
     */
    fun onBatchFinished(outcomes: Map<Int, TargetOutcome>)
}

/** What to export: video clips, audios mixed in from the start, the overlays and the outputs. */
data class ExportRequest(
    val clips: List<EngineClip>,
    val audios: List<EngineClip>,
    val overlays: List<EngineOverlay> = emptyList(),
    /** The outputs, exported one after another in one service session. */
    val targets: List<ExportTarget>,
)

/** One output of a batch. */
data class ExportTarget(
    /** Wanted short side of the output in pixels; null keeps the native size. Informational. */
    val targetShortSide: Int? = null,
    /** The frame to write, computed by Dart; null writes the video as is. */
    val frame: OutputFrame? = null,
    /** Frame rate and quality of the output. */
    val options: ExportOptions = ExportOptions(),
    /** File name in the gallery; null picks a timestamped "Klipo_" name. */
    val fileName: String? = null,
    /** Writes only the mixed sound, as an .m4a in Music; the frame and options do not apply. */
    val audioOnly: Boolean = false,
)

/**
 * Hands an export request from the UI to [ExportService] and its events back.
 * Only one export runs at a time. The state of the session lives in [store]; the service does not register
 * itself here: it observes [store] and [cancelRequests] and acts on them. One instance per process, owned by the
 * Application.
 */
class ExportCoordinator(
    /** The session state; tests pass a fresh one. */
    val store: ExportSessionStore = ExportSessionStore(),
) {
    /** Where events go; null while no UI listens (they are then dropped). */
    @Volatile var events: ExportEvents? = null

    @Volatile private var pending: ExportRequest? = null

    private val cancels = MutableSharedFlow<Unit>(extraBufferCapacity = 1, onBufferOverflow = BufferOverflow.DROP_OLDEST)

    /** Emits when the UI asks to cancel the running export; the service collects it while it runs one. */
    val cancelRequests: SharedFlow<Unit> get() = cancels

    /** The request being exported, or null when none runs. */
    fun activeRequest(): ExportRequest? = store.state.value.request

    fun start(context: Context, request: ExportRequest) {
        if (request.targets.isEmpty()) return
        if (!store.tryStart(request)) throw EngineException(EngineErrorCode.EXPORT_BUSY, "An export is already running")
        pending = request
        try {
            ContextCompat.startForegroundService(context, Intent(context, ExportService::class.java))
        } catch (e: RuntimeException) {
            // E.g. ForegroundServiceStartNotAllowedException (API 31+) or SecurityException: without this the
            // session would stay "running" and every later export would fail as busy.
            pending = null
            finish()
            throw EngineException(EngineErrorCode.EXPORT_FAILED, e.message ?: "Cannot start the export service", e)
        }
    }

    fun cancel() {
        if (cancels.subscriptionCount.value > 0) {
            // The service runs the export: it aborts it.
            cancels.tryEmit(Unit)
        } else if (store.state.value.running) {
            // The service has not started yet.
            pending = null
            finish()
            events?.onFailed(EngineException(EngineErrorCode.CANCELLED, "Export cancelled"))
        }
    }

    internal fun takePending(): ExportRequest? = pending.also { pending = null }

    internal fun finish() = store.finish()
}
