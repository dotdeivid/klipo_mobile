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
import com.klipo.klipo_mobile.engine.EngineLyricsScene
import com.klipo.klipo_mobile.engine.EngineLyricsSprite
import com.klipo.klipo_mobile.engine.EngineOverlay

/** One sprite as drawn at a time: sprite [sprite] of shot [shot], with its center, scale and opacity. */
internal data class LyricsSpritePose(
    val shot: Int,
    val sprite: Int,
    val cx: Float,
    val cy: Float,
    val sx: Float,
    val sy: Float,
    val alpha: Float,
)

/** The index of the shot of [scene] shown at [timeUs]; -1 when none is. */
internal fun lyricsShotAt(scene: EngineLyricsScene, timeUs: Long): Int {
    var low = 0
    var high = scene.shots.size
    while (low < high) {
        val mid = (low + high) / 2
        if (scene.shots[mid].startUs <= timeUs) low = mid + 1 else high = mid
    }
    val index = low - 1
    return if (index < 0 || timeUs >= scene.shots[index].endUs) -1 else index
}

/**
 * The sprites of [scene] drawn at [timeUs], with their poses; null when no shot shows then. Mirrors the Dart
 * LyricsSprite.poseAt, which built the keys.
 */
internal fun lyricsFrameAt(scene: EngineLyricsScene, timeUs: Long): List<LyricsSpritePose>? {
    val shotIndex = lyricsShotAt(scene, timeUs)
    if (shotIndex < 0) return null
    val shot = scene.shots[shotIndex]
    return shot.sprites.mapIndexedNotNull { i, sprite ->
        val pose = poseAt(sprite, timeUs, shot.startUs)
        if (pose[4] <= 0f) null else LyricsSpritePose(shotIndex, i, pose[0], pose[1], pose[2], pose[3], pose[4])
    }
}

private const val KEY_SIZE = 6

private fun poseAt(sprite: EngineLyricsSprite, timeUs: Long, shotStartUs: Long): FloatArray {
    val times = sprite.keyTimes
    val keys = sprite.keys
    var low = 0
    var high = times.size
    while (low < high) {
        val mid = (low + high) / 2
        if (times[mid] <= timeUs) low = mid + 1 else high = mid
    }
    val index = (low - 1).coerceAtLeast(0)
    val pose = FloatArray(5) { keys[index * KEY_SIZE + it] }
    if (low in 1 until times.size && keys[low * KEY_SIZE + 5] == 0f) {
        val t = (timeUs - times[index]).toFloat() / (times[low] - times[index])
        for (c in 0 until 5) pose[c] += (keys[low * KEY_SIZE + c] - pose[c]) * t
    }
    if (sprite.blinkPeriodUs > 0 && pose[4] > 0f) {
        val phase = Math.floorMod(timeUs - shotStartUs, sprite.blinkPeriodUs)
        if (phase >= sprite.blinkPeriodUs - sprite.blinkOffUs) pose[4] = 0f
    }
    return pose
}

/**
 * Animated lyrics in the export, in one texture: the sprites of the current shot draw their pieces (PNGs of laid out
 * lines, decoded when first needed, a few kept) into a single bitmap the size of the overlay's box, each posed and
 * clipped. The bitmap is redrawn only when what is drawn changes (Media3 uploads it again only then, as its
 * generation id changes), so a still frame costs nothing.
 */
@OptIn(UnstableApi::class)
internal class LyricsBitmapOverlay(private val overlay: EngineOverlay) : BitmapOverlay(), FinishableOverlay {
    private val scene = overlay.lyrics
        ?: throw EngineException(EngineErrorCode.EXPORT_FAILED, "Lyrics overlay without a scene")
    private val frame = Bitmap.createBitmap(scene.width.coerceAtLeast(1), scene.height.coerceAtLeast(1), Bitmap.Config.ARGB_8888)
    private val canvas = Canvas(frame)
    private val paint = Paint(Paint.FILTER_BITMAP_FLAG)
    private val pieces = object : LinkedHashMap<Int, Bitmap>(16, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<Int, Bitmap>): Boolean {
            if (size <= MAX_PIECES) return false
            eldest.value.recycle()
            return true
        }
    }
    private var drawn: List<LyricsSpritePose>? = null
    private var drawnOnce = false

    @Volatile private var visible: OverlaySettings? = null
    @Volatile private var hidden: OverlaySettings? = null
    private var glReleased = false
    private var jobDone = false

    override fun configure(videoSize: Size) {
        visible = overlaySettings(overlay, frame.width, frame.height, 1f, videoSize)
        hidden = overlaySettings(overlay, frame.width, frame.height, 0f, videoSize)
    }

    override fun getBitmap(presentationTimeUs: Long): Bitmap {
        val poses = lyricsFrameAt(scene, presentationTimeUs)
        if (!drawnOnce || poses != drawn) {
            draw(poses)
            drawn = poses
            drawnOnce = true
        }
        return frame
    }

    override fun getOverlaySettings(presentationTimeUs: Long): OverlaySettings {
        val shown = lyricsShotAt(scene, presentationTimeUs) >= 0
        return (if (shown) visible else hidden) ?: overlaySettings(overlay, frame.width, frame.height, 0f, Size(1, 1))
    }

    private fun draw(poses: List<LyricsSpritePose>?) {
        frame.eraseColor(Color.TRANSPARENT)
        poses ?: return
        val w = frame.width.toFloat()
        val h = frame.height.toFloat()
        for (pose in poses) {
            val sprite = scene.shots[pose.shot].sprites[pose.sprite]
            val piece = piece(sprite.piece)
            val pw = piece.width.toFloat()
            val ph = piece.height.toFloat()
            canvas.save()
            canvas.translate(pose.cx * w, pose.cy * h)
            canvas.scale(pose.sx, pose.sy)
            canvas.translate(-pw / 2f, -ph / 2f)
            if (sprite.clip.isNotEmpty()) {
                val clip = Path()
                var r = 0
                while (r + 3 < sprite.clip.size) {
                    clip.addRect(
                        sprite.clip[r] * pw, sprite.clip[r + 1] * ph, sprite.clip[r + 2] * pw, sprite.clip[r + 3] * ph,
                        Path.Direction.CW,
                    )
                    r += 4
                }
                canvas.clipPath(clip)
            }
            paint.alpha = (pose.alpha * 255).toInt().coerceIn(0, 255)
            canvas.drawBitmap(piece, 0f, 0f, paint)
            canvas.restore()
        }
    }

    private fun piece(index: Int): Bitmap = pieces.getOrPut(index) {
        val path = scene.pieces[index]
        BitmapFactory.decodeFile(path)
            ?: throw EngineException(EngineErrorCode.EXPORT_FAILED, "Cannot read the rendered lyrics $path")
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
                pieces.values.forEach { it.recycle() }
                pieces.clear()
                if (!frame.isRecycled) frame.recycle()
            }
        }
    }

    private companion object {
        /** Pieces kept decoded: a typewriter page holds up to a dozen lines. */
        const val MAX_PIECES = 16
    }
}
