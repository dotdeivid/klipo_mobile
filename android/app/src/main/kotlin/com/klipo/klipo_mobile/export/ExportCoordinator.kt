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

/** Receives export events on the main thread. */
interface ExportEvents {
    fun onProgress(percent: Int)

    fun onCompleted(uri: String, warnings: List<ExportWarning>)

    fun onFailed(error: EngineException)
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
)

/**
 * Hands an export request from the UI to [ExportService] and its events back.
 * Only one export runs at a time. Used from the main thread.
 */
object ExportCoordinator {
    /** Where events go; null while no UI listens (they are then dropped). */
    var events: ExportEvents? = null

    private var pending: ExportRequest? = null
    internal var service: ExportService? = null
    private var running = false
    private var active: ExportRequest? = null

    /** Position and progress of the output being exported (read by the UI). */
    @Volatile var currentIndex = 0
    @Volatile var currentPercent = 0

    /** The request being exported, or null when none runs. */
    fun activeRequest(): ExportRequest? = if (running) active else null

    fun start(context: Context, request: ExportRequest) {
        if (running) throw EngineException(EngineErrorCode.EXPORT_BUSY, "An export is already running")
        if (request.targets.isEmpty()) return
        running = true
        active = request
        currentIndex = 0
        currentPercent = 0
        pending = request
        ContextCompat.startForegroundService(context, Intent(context, ExportService::class.java))
    }

    fun cancel() {
        val current = service
        if (current != null) {
            current.cancelExport()
        } else if (running) {
            // The service has not started yet.
            pending = null
            finish()
            events?.onFailed(EngineException(EngineErrorCode.CANCELLED, "Export cancelled"))
        }
    }

    internal fun takePending(): ExportRequest? = pending.also { pending = null }

    internal fun finish() {
        running = false
        active = null
    }
}
