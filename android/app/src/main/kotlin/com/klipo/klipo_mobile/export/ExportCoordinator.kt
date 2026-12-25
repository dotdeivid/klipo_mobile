package com.klipo.klipo_mobile.export

import android.content.Context
import android.content.Intent
import androidx.core.content.ContextCompat
import com.klipo.klipo_mobile.engine.CanvasAspect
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

/**
 * Hands an export request from the UI to [ExportService] and its events back.
 * Only one export runs at a time. Used from the main thread.
 */
/** What to export: video clips, audios mixed in from the start, and the frame shape. */
data class ExportRequest(
    val clips: List<EngineClip>,
    val audios: List<EngineClip>,
    val canvas: CanvasAspect?,
    val overlays: List<EngineOverlay> = emptyList(),
    /** Wanted short side of the output in pixels; null keeps the native size. */
    val targetShortSide: Int? = null,
    /** File name in the gallery; null picks a timestamped "Klipo_" name. */
    val fileName: String? = null,
)

object ExportCoordinator {
    /** Where events go; null while no UI listens (they are then dropped). */
    var events: ExportEvents? = null

    private var pending: ExportRequest? = null
    internal var service: ExportService? = null
    private var running = false

    fun start(context: Context, request: ExportRequest) {
        if (running) throw EngineException(EngineErrorCode.EXPORT_BUSY, "An export is already running")
        running = true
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
    }
}
