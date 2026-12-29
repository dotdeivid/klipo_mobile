package com.klipo.klipo_mobile.engine.media3

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import androidx.annotation.OptIn
import androidx.media3.common.OverlaySettings
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BitmapOverlay
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.EngineLyricsLine
import com.klipo.klipo_mobile.engine.EngineOverlay

/** What animated lyrics show at one time: line [lineIndex] with one opacity per unit. */
internal data class LyricsState(val lineIndex: Int, val opacities: List<Float>)

/**
 * The state of [lines] at timeline [timeUs]: the line shown then (its start reached, its end not) with each unit's
 * linear fade in; null when none is shown. Mirrors the Dart LyricsAnimation, which sent the times.
 */
internal fun lyricsStateAt(lines: List<EngineLyricsLine>, timeUs: Long): LyricsState? {
    val index = lines.indexOfLast { it.startUs <= timeUs }
    if (index < 0 || timeUs >= lines[index].endUs) return null
    val opacities = lines[index].units.map { unit ->
        when {
            timeUs < unit.startUs -> 0f
            unit.fadeUs <= 0 -> 1f
            else -> ((timeUs - unit.startUs).toFloat() / unit.fadeUs).coerceAtMost(1f)
        }
    }
    return LyricsState(index, opacities)
}

/**
 * Animated lyrics in the export, in one texture: the PNG of the current line is drawn into a single bitmap through
 * the rects of its units, each with its opacity. The bitmap is redrawn only when that state changes (Media3 uploads it
 * again only then, as its generation id changes), so a still line costs nothing. Line PNGs are decoded when their line
 * comes up and only one is kept.
 */
@OptIn(UnstableApi::class)
internal class LyricsBitmapOverlay(private val overlay: EngineOverlay) : BitmapOverlay(), FinishableOverlay {
    private val lines = overlay.lyricsLines.orEmpty()
    private val frame: Bitmap
    private val canvas: Canvas
    private val paint = Paint(Paint.FILTER_BITMAP_FLAG)
    private var lineBitmap: Bitmap? = null
    private var lineBitmapIndex = -1
    private var drawn: LyricsState? = null
    private var drawnOnce = false

    @Volatile private var visible: OverlaySettings? = null
    @Volatile private var hidden: OverlaySettings? = null
    private var glReleased = false
    private var jobDone = false

    init {
        val first = lines.firstOrNull()
            ?: throw EngineException(EngineErrorCode.EXPORT_FAILED, "Lyrics overlay without lines")
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(first.png, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
            throw EngineException(EngineErrorCode.EXPORT_FAILED, "Cannot read the rendered lyrics ${first.png}")
        }
        frame = Bitmap.createBitmap(bounds.outWidth, bounds.outHeight, Bitmap.Config.ARGB_8888)
        canvas = Canvas(frame)
    }

    override fun configure(videoSize: Size) {
        visible = overlaySettings(overlay, frame.width, frame.height, 1f, videoSize)
        hidden = overlaySettings(overlay, frame.width, frame.height, 0f, videoSize)
    }

    override fun getBitmap(presentationTimeUs: Long): Bitmap {
        val state = lyricsStateAt(lines, presentationTimeUs)
        if (!drawnOnce || state != drawn) {
            draw(state)
            drawn = state
            drawnOnce = true
        }
        return frame
    }

    override fun getOverlaySettings(presentationTimeUs: Long): OverlaySettings {
        val shown = lyricsStateAt(lines, presentationTimeUs) != null
        return (if (shown) visible else hidden) ?: overlaySettings(overlay, frame.width, frame.height, 0f, Size(1, 1))
    }

    private fun draw(state: LyricsState?) {
        frame.eraseColor(Color.TRANSPARENT)
        if (state == null) return
        val line = lines[state.lineIndex]
        val source = lineBitmap(state.lineIndex)
        val w = frame.width.toFloat()
        val h = frame.height.toFloat()
        line.units.forEachIndexed { i, unit ->
            val opacity = state.opacities.getOrElse(i) { 0f }
            if (opacity <= 0f) return@forEachIndexed
            val clip = Path()
            var r = 0
            while (r + 3 < unit.rects.size) {
                clip.addRect(unit.rects[r] * w, unit.rects[r + 1] * h, unit.rects[r + 2] * w, unit.rects[r + 3] * h, Path.Direction.CW)
                r += 4
            }
            canvas.save()
            canvas.clipPath(clip)
            paint.alpha = (opacity * 255).toInt().coerceIn(0, 255)
            canvas.drawBitmap(source, null, android.graphics.Rect(0, 0, frame.width, frame.height), paint)
            canvas.restore()
        }
    }

    private fun lineBitmap(index: Int): Bitmap {
        lineBitmap?.let { if (lineBitmapIndex == index) return it }
        lineBitmap?.recycle()
        val path = lines[index].png
        val decoded = BitmapFactory.decodeFile(path)
            ?: throw EngineException(EngineErrorCode.EXPORT_FAILED, "Cannot read the rendered lyrics $path")
        lineBitmap = decoded
        lineBitmapIndex = index
        return decoded
    }

    override fun release() {
        super.release()
        synchronized(this) { glReleased = true }
        recycleIfDone()
    }

    override fun finish() {
        synchronized(this) { jobDone = true }
        recycleIfDone()
    }

    private fun recycleIfDone() {
        synchronized(this) {
            if (glReleased && jobDone) {
                lineBitmap?.recycle()
                if (!frame.isRecycled) frame.recycle()
            }
        }
    }
}
