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
import kotlin.math.cos
import kotlin.math.sin
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.EngineOverlay
import com.klipo.klipo_mobile.engine.EngineOverlayContent

/** Texts and pictures drawn over the exported frame. */
internal object ExportOverlays {
    /** Long side a picture overlay is reduced to; larger than any export frame needs. */
    private const val MAX_PICTURE_LONG_SIDE = 2048

    /**
     * Decodes every overlay's bitmap once for a whole batch and groups the ones that never overlap in time into lanes:
     * one [LaneBitmapOverlay] per lane, so the export draws one texture per lane instead of one per overlay. Each job
     * of the batch takes its own overlays from [PreparedOverlays.newOverlays]; the bitmaps go with
     * [PreparedOverlays.close]. Off the main thread.
     */
    fun prepare(context: Context, overlays: List<EngineOverlay>): PreparedOverlays {
        // Animated overlays change their bitmap over time: each has its own overlay. The project's draw order is kept:
        // contiguous runs of still overlays become lanes, and every animated overlay sits between them where it was.
        val factories = ArrayList<(BatchLifetime) -> BitmapOverlay>()
        val bitmaps = ArrayList<Bitmap>()
        val assets = ArrayList<SpriteAssets>()
        val lifetime = BatchLifetime {
            bitmaps.forEach { if (!it.isRecycled) it.recycle() }
            assets.forEach { it.recycle() }
        }
        try {
            for (run in drawRuns(overlays)) {
                if (run.first().isAnimated) {
                    for (overlay in run) {
                        val shared = SpriteAssets((overlay.content as EngineOverlayContent.AnimatedScene).scene, context)
                        assets += shared
                        factories += { SpriteBitmapOverlay(overlay, shared, it) }
                    }
                } else {
                    for (lane in lanesOf(context, run)) {
                        lane.mapTo(bitmaps) { it.bitmap }
                        factories += { LaneBitmapOverlay(lane, it) }
                    }
                }
            }
        } catch (e: Throwable) {
            // What was decoded so far belongs to no job.
            lifetime.close()
            throw e
        }
        return PreparedOverlays(factories, lifetime)
    }

    /** [overlays] split into contiguous runs of the same kind: animated ones or still ones, order preserved. */
    internal fun drawRuns(overlays: List<EngineOverlay>): List<List<EngineOverlay>> {
        val runs = ArrayList<MutableList<EngineOverlay>>()
        for (overlay in overlays) {
            val last = runs.lastOrNull()
            if (last != null && last.first().isAnimated == overlay.isAnimated) last += overlay else runs += mutableListOf(overlay)
        }
        return runs
    }

    private fun lanesOf(context: Context, overlays: List<EngineOverlay>): List<List<LaneItem>> {
        val lanes = assignOverlayLanes(overlays.map { TimeSpan(it.startUs, it.startUs + it.durationUs) })
        val items = ArrayList<LaneItem>(overlays.size)
        try {
            overlays.mapTo(items) { overlay ->
                val bitmap = when (val content = overlay.content) {
                    is EngineOverlayContent.PictureUri -> Pictures.decode(context, content.uri, MAX_PICTURE_LONG_SIDE)
                    is EngineOverlayContent.StaticTextPng -> BitmapFactory.decodeFile(content.path)
                        ?: throw EngineException(EngineErrorCode.EXPORT_FAILED, "Cannot read the rendered overlay ${content.path}")
                    is EngineOverlayContent.AnimatedScene ->
                        throw EngineException(EngineErrorCode.EXPORT_FAILED, "Animated overlays are not drawn in lanes")
                }
                LaneItem(overlay, bitmap)
            }
        } catch (e: Throwable) {
            items.forEach { it.bitmap.recycle() }
            throw e
        }
        return items.indices.groupBy { lanes[it] }.toSortedMap().values.map { indices -> indices.map { items[it] } }
    }
}

/**
 * The overlays of one export batch, decoded once. Every target of the batch draws the same bitmaps, so [newOverlays]
 * hands each job fresh overlay objects (their GL state is per job) over the shared bitmaps, and the batch frees them
 * with [close] when it is over.
 */
internal class PreparedOverlays(
    private val factories: List<(BatchLifetime) -> BitmapOverlay>,
    private val lifetime: BatchLifetime,
) {
    fun newOverlays(): List<BitmapOverlay> = factories.map { it(lifetime) }

    /** The batch is over: the bitmaps go once the last job's GL side has let go of them. */
    fun close() = lifetime.close()
}

/**
 * Keeps what a batch shares alive until the batch is [close]d and every overlay taken from it has let go ([acquire]d
 * ones call [letGo] once their job is over and their GL side is released); then [recycle] runs once.
 */
internal class BatchLifetime(private val recycle: () -> Unit) {
    private var users = 0
    private var closed = false
    private var recycled = false

    @Synchronized fun acquire() {
        users++
    }

    @Synchronized fun letGo() {
        users--
        recycleIfDone()
    }

    @Synchronized fun close() {
        closed = true
        recycleIfDone()
    }

    private fun recycleIfDone() {
        if (closed && users <= 0 && !recycled) {
            recycled = true
            recycle()
        }
    }
}

/** One overlay with its decoded bitmap. */
internal class LaneItem(val overlay: EngineOverlay, val bitmap: Bitmap)

/**
 * One lane of time-disjoint overlays behind a single texture slot: the bitmap switches by presentation time, and
 * between items the last one stays bound but fully transparent. Placement of each item follows [EngineOverlay]: the
 * bitmap is scaled to widthFraction * frame width, centered on (centerX, centerY) of the frame (y down, possibly
 * partly or fully outside it) and rotated clockwise.
 */
@OptIn(UnstableApi::class)
internal class LaneBitmapOverlay(items: List<LaneItem>, private val lifetime: BatchLifetime) : BitmapOverlay(), FinishableOverlay {
    private val items = items.sortedBy { it.overlay.startUs }

    // Rebuilt on every configure, so a smaller frame after an encoder fallback gets the right scale.
    @Volatile private var visible: List<OverlaySettings> = emptyList()
    @Volatile private var hidden: List<OverlaySettings> = emptyList()
    private var glReleased = false
    private var jobDone = false
    private var letGo = false

    init {
        lifetime.acquire()
    }

    override fun configure(videoSize: Size) {
        // An encoder fallback runs a new attempt on the same overlay: its GL side is in use again.
        synchronized(this) { glReleased = false }
        visible = items.map { settings(it, alpha = 1f, videoSize) }
        hidden = items.map { settings(it, alpha = 0f, videoSize) }
    }

    /** The last item that has started, or the first one before any has. */
    private fun indexAt(presentationTimeUs: Long): Int {
        val last = items.indexOfLast { it.overlay.startUs <= presentationTimeUs }
        return if (last < 0) 0 else last
    }

    override fun getBitmap(presentationTimeUs: Long): Bitmap = items[indexAt(presentationTimeUs)].bitmap

    override fun getOverlaySettings(presentationTimeUs: Long): OverlaySettings {
        val index = indexAt(presentationTimeUs)
        val overlay = items[index].overlay
        val shown = presentationTimeUs >= overlay.startUs && presentationTimeUs < overlay.startUs + overlay.durationUs
        return (if (shown) visible else hidden)[index]
    }

    override fun release() {
        super.release()
        synchronized(this) { glReleased = true }
        recycleIfDone()
    }

    /** The job is over: the shared bitmaps are let go once the GL side let go of them too. */
    override fun finish() {
        synchronized(this) { jobDone = true }
        recycleIfDone()
    }

    private fun recycleIfDone() {
        val now = synchronized(this) { (glReleased && jobDone && !letGo).also { if (it) letGo = true } }
        if (now) lifetime.letGo()
    }

    private fun settings(item: LaneItem, alpha: Float, frame: Size): OverlaySettings =
        overlaySettings(item.overlay, item.bitmap.width, item.bitmap.height, alpha, frame)
}

/** An export overlay that holds bitmaps until the job is over. */
internal interface FinishableOverlay {
    /** The job is over: what the overlay holds can go once the GL side let go of it too. */
    fun finish()
}

/**
 * Media3 settings placing a [bitmapWidth] x [bitmapHeight] bitmap of [overlay] on a [frame] as [EngineOverlay]
 * describes, with [alpha] (none when it is fully off the frame).
 */
@OptIn(UnstableApi::class)
internal fun overlaySettings(
    overlay: EngineOverlay,
    bitmapWidth: Int,
    bitmapHeight: Int,
    alpha: Float,
    frame: Size,
): OverlaySettings {
    // Media3 draws the bitmap at its own pixel size; scale it so it ends
    // up widthFraction of the frame wide.
    val scale = overlay.widthFraction * frame.width / bitmapWidth
    val anchors = overlayAnchors(
        overlay.centerX, overlay.centerY, scale * bitmapWidth / frame.width, scale * bitmapHeight / frame.height,
        overlay.rotationDegrees, frame.width.toFloat() / frame.height,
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
 * bitmap's half size in frame-anchor units (frame = 2 wide), [rotationDegrees] its clockwise turn and [frameAspect]
 * the frame's width / height. Anchors run -1..1 with y up; the frame center is (0, 0). The bitmap anchor is given in the
 * bitmap's own (rotated) axes and may exceed -1..1 when the bitmap is out of frame; callers clamp it for Media3.
 */
internal fun overlayAnchors(
    centerX: Float,
    centerY: Float,
    halfWidth: Float,
    halfHeight: Float,
    rotationDegrees: Float = 0f,
    frameAspect: Float = 1f,
): OverlayAnchors {
    val wantedX = 2 * centerX - 1
    val wantedY = 1 - 2 * centerY
    val frameX = wantedX.coerceIn(-1f, 1f)
    val frameY = wantedY.coerceIn(-1f, 1f)
    // Past the frame's edge the bitmap's own anchor takes the rest, in half-bitmap units, so the center lands where
    // the preview draws it.
    // The bitmap turns about its own anchor, so the displacement is expressed along its rotated axes. Rotation happens
    // in pixels: x runs frameAspect times longer than y per anchor unit.
    val radians = Math.toRadians(rotationDegrees.toDouble())
    val turnCos = cos(radians).toFloat()
    val turnSin = sin(radians).toFloat()
    val dx = (frameX - wantedX) * frameAspect
    val dy = frameY - wantedY
    val anchorX = (dx * turnCos - dy * turnSin) / (halfWidth * frameAspect)
    val anchorY = (dx * turnSin + dy * turnCos) / halfHeight
    // Entirely outside the frame: nothing to draw. The bitmap turns about its center, so what counts is the half
    // extent of its rotated bounding box.
    val cos = abs(turnCos)
    val sin = abs(turnSin)
    // Rotation happens in pixels, so the half sizes cross over through the frame's width / height ratio.
    val extentX = cos * halfWidth + sin * halfHeight / frameAspect
    val extentY = sin * halfWidth * frameAspect + cos * halfHeight
    val outside = abs(frameX - wantedX) > extentX + 1e-6f || abs(frameY - wantedY) > extentY + 1e-6f
    return OverlayAnchors(frameX, frameY, anchorX, anchorY, outside)
}
