package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.media3.common.util.Size
import androidx.annotation.OptIn
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BitmapOverlay
import androidx.media3.common.OverlaySettings
import androidx.media3.effect.StaticOverlaySettings
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.EngineOverlay

/** Texts and pictures drawn over the exported frame. */
internal object ExportOverlays {
    /** Long side a picture overlay is reduced to; larger than any export frame needs. */
    private const val MAX_PICTURE_LONG_SIDE = 2048

    /** Decodes every overlay's bitmap. Off the main thread. */
    fun load(context: Context, overlays: List<EngineOverlay>): List<BitmapOverlay> =
        overlays.map { overlay ->
            val bitmap = if (overlay.isImage) {
                Pictures.decode(context, overlay.source, MAX_PICTURE_LONG_SIDE)
            } else {
                BitmapFactory.decodeFile(overlay.source)
                    ?: throw EngineException(EngineErrorCode.EXPORT_FAILED, "Cannot read the rendered overlay ${overlay.source}")
            }
            TimedBitmapOverlay(overlay, bitmap)
        }
}

/**
 * Draws [bitmap] only between the overlay's start and end (fully transparent
 * outside). Placement follows [EngineOverlay]: the bitmap is scaled to
 * widthFraction * frame width, centered on (centerX, centerY) of the frame
 * (y down) and rotated clockwise.
 */
@OptIn(UnstableApi::class)
internal class TimedBitmapOverlay(
    private val overlay: EngineOverlay,
    private val bitmap: Bitmap,
) : BitmapOverlay() {
    private var frameWidth = 0

    private val visibleSettings: OverlaySettings by lazy { settings(alpha = 1f) }
    private val hiddenSettings: OverlaySettings by lazy { settings(alpha = 0f) }

    override fun configure(videoSize: Size) {
        frameWidth = videoSize.width
    }

    override fun getBitmap(presentationTimeUs: Long): Bitmap = bitmap

    override fun getOverlaySettings(presentationTimeUs: Long): OverlaySettings =
        if (presentationTimeUs >= overlay.startUs && presentationTimeUs < overlay.startUs + overlay.durationUs) {
            visibleSettings
        } else {
            hiddenSettings
        }

    private fun settings(alpha: Float): OverlaySettings {
        // Media3 draws the bitmap at its own pixel size; scale it so it ends
        // up widthFraction of the frame wide.
        val scale = overlay.widthFraction * frameWidth / bitmap.width
        return StaticOverlaySettings.Builder()
            .setAlphaScale(alpha)
            // Anchors run -1..1 with y up; the overlay's is the frame's (0, 0).
            .setBackgroundFrameAnchor(
                (2 * overlay.centerX - 1).coerceIn(-1f, 1f),
                (1 - 2 * overlay.centerY).coerceIn(-1f, 1f),
            )
            .setScale(scale, scale)
            // Media3 turns counter-clockwise.
            .setRotationDegrees(-overlay.rotationDegrees)
            .build()
    }
}
