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
import kotlin.math.abs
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
 * (y down, possibly partly or fully outside it) and rotated clockwise.
 */
@OptIn(UnstableApi::class)
internal class TimedBitmapOverlay(
    private val overlay: EngineOverlay,
    private val bitmap: Bitmap,
) : BitmapOverlay() {
    // Rebuilt on every configure, so a smaller frame after an encoder
    // fallback gets the right scale.
    @Volatile private var visibleSettings: OverlaySettings = settings(alpha = 0f, Size(1, 1))
    @Volatile private var hiddenSettings: OverlaySettings = visibleSettings
    private var glReleased = false
    private var jobDone = false

    override fun configure(videoSize: Size) {
        visibleSettings = settings(alpha = 1f, videoSize)
        hiddenSettings = settings(alpha = 0f, videoSize)
    }

    override fun getBitmap(presentationTimeUs: Long): Bitmap = bitmap

    override fun getOverlaySettings(presentationTimeUs: Long): OverlaySettings =
        if (presentationTimeUs >= overlay.startUs && presentationTimeUs < overlay.startUs + overlay.durationUs) {
            visibleSettings
        } else {
            hiddenSettings
        }

    override fun release() {
        super.release()
        synchronized(this) { glReleased = true }
        recycleIfDone()
    }

    /** The job is over: the bitmap can go once the GL side let go of it too. */
    fun finish() {
        synchronized(this) { jobDone = true }
        recycleIfDone()
    }

    private fun recycleIfDone() {
        synchronized(this) {
            if (glReleased && jobDone && !bitmap.isRecycled) bitmap.recycle()
        }
    }

    private fun settings(alpha: Float, frame: Size): OverlaySettings {
        // Media3 draws the bitmap at its own pixel size; scale it so it ends
        // up widthFraction of the frame wide.
        val scale = overlay.widthFraction * frame.width / bitmap.width
        val anchors = overlayAnchors(
            overlay.centerX, overlay.centerY, scale * bitmap.width / frame.width, scale * bitmap.height / frame.height,
        )
        return StaticOverlaySettings.Builder()
            .setAlphaScale(if (anchors.outside) 0f else alpha)
            .setBackgroundFrameAnchor(anchors.frameX, anchors.frameY)
            .setOverlayFrameAnchor(anchors.anchorX.coerceIn(-1f, 1f), anchors.anchorY.coerceIn(-1f, 1f))
            .setScale(scale, scale)
            // Media3 turns counter-clockwise.
            .setRotationDegrees(-overlay.rotationDegrees)
            .build()
    }
}

/** Media3 anchors of an overlay: where on the frame, where on the bitmap, and whether it is fully off the frame. */
internal data class OverlayAnchors(
    val frameX: Float,
    val frameY: Float,
    val anchorX: Float,
    val anchorY: Float,
    val outside: Boolean,
)

/**
 * [centerX]/[centerY] are fractions of the frame (y down, 0..1, possibly outside it); [halfWidth]/[halfHeight] the
 * bitmap's half size in frame-anchor units (frame = 2 wide). Anchors run -1..1 with y up; the frame center is (0, 0).
 */
internal fun overlayAnchors(centerX: Float, centerY: Float, halfWidth: Float, halfHeight: Float): OverlayAnchors {
    val wantedX = 2 * centerX - 1
    val wantedY = 1 - 2 * centerY
    val frameX = wantedX.coerceIn(-1f, 1f)
    val frameY = wantedY.coerceIn(-1f, 1f)
    // Past the frame's edge the bitmap's own anchor takes the rest, in half-bitmap units, so the center lands where
    // the preview draws it.
    val anchorX = (frameX - wantedX) / halfWidth
    val anchorY = (frameY - wantedY) / halfHeight
    // Entirely outside the frame: nothing to draw.
    return OverlayAnchors(frameX, frameY, anchorX, anchorY, abs(anchorX) > 1f || abs(anchorY) > 1f)
}
