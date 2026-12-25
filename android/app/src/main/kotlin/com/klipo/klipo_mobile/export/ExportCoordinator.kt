package com.klipo.klipo_mobile.export

import android.content.Context
import android.content.Intent
import androidx.core.content.ContextCompat
import com.klipo.klipo_mobile.engine.CanvasAspect
import com.klipo.klipo_mobile.engine.EngineClip
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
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
object ExportCoordinator {
    /** Where events go; null while no UI listens (they are then dropped). */
    var events: ExportEvents? = null

    internal var pendingClips: List<EngineClip>? = null
        private set
    internal var pendingCanvas: CanvasAspect? = null
        private set
    internal var service: ExportService? = null
    private var running = false

    fun start(context: Context, clips: List<EngineClip>, canvas: CanvasAspect?) {
        if (running) throw EngineException(EngineErrorCode.EXPORT_BUSY, "An export is already running")
        running = true
        pendingClips = clips
        pendingCanvas = canvas
        ContextCompat.startForegroundService(context, Intent(context, ExportService::class.java))
    }

    fun cancel() {
        val current = service
        if (current != null) {
            current.cancelExport()
        } else if (running) {
            // The service has not started yet.
            pendingClips = null
            finish()
            events?.onFailed(EngineException(EngineErrorCode.CANCELLED, "Export cancelled"))
        }
    }

    internal fun takePendingClips(): List<EngineClip>? = pendingClips.also { pendingClips = null }

    internal fun finish() {
        running = false
    }
}
