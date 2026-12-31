package com.klipo.klipo_mobile.engine.media3

import android.content.Context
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
import com.klipo.klipo_mobile.engine.EngineSpriteScene
import com.klipo.klipo_mobile.engine.EngineSprite
import com.klipo.klipo_mobile.engine.EngineOverlay
import com.klipo.klipo_mobile.engine.EngineOverlayContent

/** The index of the shot of [scene] shown at [timeUs]; -1 when none is. */
internal fun spriteShotAt(scene: EngineSpriteScene, timeUs: Long): Int {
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
 * The sprites of one shot as drawn at a time, in preallocated arrays: filling it again allocates nothing. Sprite
 * [i] of the frame is sprite [sprite] `[i]` of the shot, with its center, scale and opacity in [pose]. Follows the
 * evaluation rules of the Dart `sprite_scene.dart`, which built the keys.
 */
internal class SpriteFrame(capacity: Int) {
    /** The shot shown, -1 when none is, [NEVER] before the first fill. */
    var shot = NEVER
        private set
    var count = 0
        private set
    private val sprite = IntArray(capacity)
    private val pose = FloatArray(capacity * POSE_SIZE)

    /** Poses the sprites of shot [shotIndex] of [scene] (-1: no shot) at [timeUs]; the invisible ones are left out. */
    fun fill(scene: EngineSpriteScene, shotIndex: Int, timeUs: Long) {
        shot = shotIndex
        count = 0
        if (shotIndex < 0) return
        scene.shots[shotIndex].sprites.forEachIndexed { i, s ->
            if (poseAt(s, timeUs, pose, count * POSE_SIZE)) sprite[count++] = i
        }
    }

    fun sameAs(other: SpriteFrame): Boolean {
        if (shot != other.shot || count != other.count) return false
        for (i in 0 until count) if (sprite[i] != other.sprite[i]) return false
        for (i in 0 until count * POSE_SIZE) if (pose[i] != other.pose[i]) return false
        return true
    }

    fun spriteAt(i: Int) = sprite[i]
    fun cx(i: Int) = pose[i * POSE_SIZE]
    fun cy(i: Int) = pose[i * POSE_SIZE + 1]
    fun sx(i: Int) = pose[i * POSE_SIZE + 2]
    fun sy(i: Int) = pose[i * POSE_SIZE + 3]
    fun alpha(i: Int) = pose[i * POSE_SIZE + 4]

    companion object {
        const val NEVER = -2
        private const val POSE_SIZE = 5

        /** The room one frame of [scene] needs. */
        fun capacityOf(scene: EngineSpriteScene) = scene.shots.maxOfOrNull { it.sprites.size } ?: 0
    }
}

/** Writes the pose (cx, cy, sx, sy, alpha) of [sprite] at [timeUs] into [out] from [at]; false when it is invisible then. */
private fun poseAt(sprite: EngineSprite, timeUs: Long, out: FloatArray, at: Int): Boolean {
    val keys = sprite.keys
    var low = 0
    var high = keys.size
    while (low < high) {
        val mid = (low + high) / 2
        if (keys[mid].timeUs <= timeUs) low = mid + 1 else high = mid
    }
    val from = keys[(low - 1).coerceAtLeast(0)]
    var cx = from.cx
    var cy = from.cy
    var sx = from.sx
    var sy = from.sy
    var alpha = from.alpha
    if (low in 1 until keys.size && !keys[low].jump) {
        val to = keys[low]
        val t = (timeUs - from.timeUs).toFloat() / (to.timeUs - from.timeUs)
        cx += (to.cx - cx) * t
        cy += (to.cy - cy) * t
        sx += (to.sx - sx) * t
        sy += (to.sy - sy) * t
        alpha += (to.alpha - alpha) * t
    }
    if (sprite.blinkPeriodUs > 0 && alpha > 0f) {
        val phase = Math.floorMod(timeUs - sprite.blinkOriginUs, sprite.blinkPeriodUs)
        if (phase >= sprite.blinkPeriodUs - sprite.blinkOffUs) alpha = 0f
    }
    if (alpha <= 0f) return false
    out[at] = cx
    out[at + 1] = cy
    out[at + 2] = sx
    out[at + 3] = sy
    out[at + 4] = alpha
    return true
}

/**
 * What the sprite overlays of one export share across the targets of a batch: the single bitmap the scene is drawn
 * into, the decoded pieces (a few kept) and what was last drawn into the bitmap. The jobs of a batch run one after
 * another, so only one overlay draws at a time. Freed with [recycle] once the batch is over and no overlay is in use.
 */
internal class SpriteAssets(val scene: EngineSpriteScene, val context: Context) {
    // Made when first drawn: an export with many scenes holds only those it reached.
    private val frameHolder = lazy {
        Bitmap.createBitmap(scene.width.coerceAtLeast(1), scene.height.coerceAtLeast(1), Bitmap.Config.ARGB_8888)
    }
    val frame: Bitmap by frameHolder
    val canvas by lazy { Canvas(frame) }
    val pieces = object : LinkedHashMap<Int, Bitmap>(16, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<Int, Bitmap>): Boolean {
            if (size <= MAX_PIECES) return false
            eldest.value.recycle()
            return true
        }
    }

    /** The Lottie pieces of the scene (null for a PNG one), decoded when first drawn. */
    private val lottieRefs = scene.pieces.map(::parseLottiePiece)
    private val lotties = HashMap<Int, LottiePiece>()

    /** The picture pieces of the scene (null for any other), decoded as bitmaps when first drawn. */
    val pictureRefs = scene.pieces.map(::parsePicturePiece)

    fun lottieOf(piece: Int): LottiePiece? {
        val ref = lottieRefs[piece] ?: return null
        return lotties.getOrPut(piece) { LottiePiece.load(context, ref) }
    }

    /** A number that changes with the animation frames [poses] draws at [timeUs]; 0 when none animates. */
    fun animationTick(poses: SpriteFrame, timeUs: Long): Long {
        var tick = 0L
        for (i in 0 until poses.count) {
            val shot = scene.shots[poses.shot]
            val lottie = lottieOf(shot.sprites[poses.spriteAt(i)].piece) ?: continue
            tick = tick * 31 + lottie.frameAt(timeUs - shot.startUs) + 1
        }
        return tick
    }

    /** What [frame] shows now, to redraw only on a change. */
    var drawn = SpriteFrame(SpriteFrame.capacityOf(scene))

    /** The [animationTick] of what [drawn] shows. */
    var drawnTick = -1L

    /** The frame being posed; swaps with [drawn] after a draw. */
    var next = SpriteFrame(SpriteFrame.capacityOf(scene))

    fun recycle() {
        pieces.values.forEach { it.recycle() }
        pieces.clear()
        if (frameHolder.isInitialized() && !frame.isRecycled) frame.recycle()
    }

    private companion object {
        /** Pieces kept decoded: a typewriter page holds up to a dozen lines. */
        const val MAX_PIECES = 16
    }
}

/**
 * An animated overlay in the export, in one texture: the sprites of the current shot draw their pieces (PNGs of laid out
 * lines, decoded when first needed, a few kept, or Lottie animations drawn at their frame) into a single bitmap the size of the overlay's box, each posed and
 * clipped. The bitmap is redrawn only when what is drawn changes (Media3 uploads it again only then, as its
 * generation id changes), so a still frame costs nothing.
 */
@OptIn(UnstableApi::class)
internal class SpriteBitmapOverlay(
    private val overlay: EngineOverlay,
    private val assets: SpriteAssets,
    private val lifetime: BatchLifetime,
) : BitmapOverlay(), FinishableOverlay {
    private val scene = assets.scene
    private val frame: Bitmap get() = assets.frame
    private val canvas: Canvas get() = assets.canvas
    private val paint = Paint(Paint.FILTER_BITMAP_FLAG)
    private val clip = Path()

    @Volatile private var visible: OverlaySettings? = null
    @Volatile private var hidden: OverlaySettings? = null
    private var glReleased = false
    private var jobDone = false
    private var letGo = false

    // The shot lookup of getOverlaySettings is reused by getBitmap, which Media3 asks for the same time.
    private var shotTimeUs = Long.MIN_VALUE
    private var shotIndex = -1

    init {
        lifetime.acquire()
    }

    override fun configure(videoSize: Size) {
        // An encoder fallback runs a new attempt on the same overlay: its GL side is in use again.
        synchronized(this) { glReleased = false }
        visible = overlaySettings(overlay, frame.width, frame.height, 1f, videoSize)
        hidden = overlaySettings(overlay, frame.width, frame.height, 0f, videoSize)
    }

    @Synchronized
    private fun shotAt(timeUs: Long): Int {
        if (timeUs != shotTimeUs) {
            shotIndex = spriteShotAt(scene, timeUs)
            shotTimeUs = timeUs
        }
        return shotIndex
    }

    override fun getBitmap(presentationTimeUs: Long): Bitmap {
        val next = assets.next
        next.fill(scene, shotAt(presentationTimeUs), presentationTimeUs)
        // A Lottie piece changes the picture with no change of pose.
        val tick = assets.animationTick(next, presentationTimeUs)
        if (!next.sameAs(assets.drawn) || tick != assets.drawnTick) {
            draw(next, presentationTimeUs)
            assets.drawnTick = tick
            assets.next = assets.drawn
            assets.drawn = next
        }
        return frame
    }

    override fun getOverlaySettings(presentationTimeUs: Long): OverlaySettings {
        val shown = shotAt(presentationTimeUs) >= 0
        return (if (shown) visible else hidden) ?: overlaySettings(overlay, frame.width, frame.height, 0f, Size(1, 1))
    }

    private fun draw(poses: SpriteFrame, timeUs: Long) {
        frame.eraseColor(Color.TRANSPARENT)
        val w = frame.width.toFloat()
        val h = frame.height.toFloat()
        for (i in 0 until poses.count) {
            val sprite = scene.shots[poses.shot].sprites[poses.spriteAt(i)]
            val lottie = assets.lottieOf(sprite.piece)
            val piece = if (lottie == null) piece(sprite.piece) else null
            val pw = (piece?.width ?: lottie!!.ref.width).toFloat()
            val ph = (piece?.height ?: lottie!!.ref.height).toFloat()
            canvas.save()
            canvas.translate(poses.cx(i) * w, poses.cy(i) * h)
            canvas.scale(poses.sx(i), poses.sy(i))
            canvas.translate(-pw / 2f, -ph / 2f)
            if (sprite.clip.isNotEmpty()) {
                clip.rewind()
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
            val alpha = (poses.alpha(i) * 255).toInt().coerceIn(0, 255)
            if (lottie != null) {
                // The animation starts with its shot (the overlay), as in the preview.
                lottie.draw(canvas, lottie.frameAt(timeUs - scene.shots[poses.shot].startUs), alpha)
            } else {
                paint.alpha = alpha
                canvas.drawBitmap(piece!!, 0f, 0f, paint)
            }
            canvas.restore()
        }
    }

    private fun piece(index: Int): Bitmap = assets.pieces.getOrPut(index) {
        // A picture piece is decoded and fitted here; it is kept (and recycled) like a PNG one.
        assets.pictureRefs[index]?.let { return@getOrPut decodePicturePiece(assets.context, it) }
        val path = scene.pieces[index]
        BitmapFactory.decodeFile(path)
            ?: throw EngineException(EngineErrorCode.EXPORT_FAILED, "Cannot read the rendered piece $path")
    }

    override fun release() {
        super.release()
        synchronized(this) { glReleased = true }
        letGoIfDone()
    }

    override fun finish() {
        synchronized(this) { jobDone = true }
        letGoIfDone()
    }

    private fun letGoIfDone() {
        val now = synchronized(this) { (glReleased && jobDone && !letGo).also { if (it) letGo = true } }
        if (now) lifetime.letGo()
    }
}
