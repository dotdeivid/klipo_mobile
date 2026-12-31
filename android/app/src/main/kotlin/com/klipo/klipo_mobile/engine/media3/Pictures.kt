package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.util.ExperimentalApi
import androidx.media3.common.audio.SpeedProvider
import androidx.media3.common.SpeedParameters
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.EditedMediaItem
import com.klipo.klipo_mobile.engine.EngineClip
import com.klipo.klipo_mobile.engine.EngineErrorCode
import com.klipo.klipo_mobile.engine.EngineException
import com.klipo.klipo_mobile.engine.SpeedStep
import kotlin.math.max
import kotlin.math.min

/** Still pictures (photos) used as clips. */
internal object Pictures {
    /** Frames per second written for a picture. */
    const val FRAME_RATE = 30

    /** Long side a picture is reduced to when it sets the output size. */
    const val MAX_LONG_SIDE = 1920

    fun isImage(context: Context, uri: String): Boolean {
        val parsed = Uri.parse(uri)
        // A file:// picture (a saved freeze frame) has no content type: go by its extension.
        if (parsed.scheme == "file") return parsed.path.orEmpty().substringAfterLast('.').lowercase() in FILE_EXTENSIONS
        return UriTypes.of(context, uri)?.startsWith("image/") == true
    }

    /** Forgets the cached content types (memory pressure). */
    fun clearCaches() = UriTypes.clear()

    private val FILE_EXTENSIONS = setOf("jpg", "jpeg", "png", "webp", "heic", "heif", "avif")

    /**
     * Width and height as displayed, after the photo's orientation: the size [decode] sees. Read from the
     * image header in one pass, aborting before any pixel is decoded.
     */
    fun displaySize(context: Context, uri: String): Pair<Int, Int> {
        var size: Pair<Int, Int>? = null
        try {
            val source = ImageDecoder.createSource(context.contentResolver, Uri.parse(uri))
            ImageDecoder.decodeBitmap(source) { _, info, _ ->
                size = info.size.width to info.size.height
                throw HeaderRead
            }
        } catch (e: HeaderRead) {
            // Expected: the header was all that was needed.
        } catch (e: SecurityException) {
            throw EngineException(EngineErrorCode.PERMISSION_LOST, "No permission to read $uri", e)
        } catch (e: Exception) {
            // The abort may arrive wrapped: a recorded size is still a good one.
            if (size == null) throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "Cannot open $uri", e)
        }
        val (width, height) = size ?: throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "Not a picture: $uri")
        if (width <= 0 || height <= 0) throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "Not a picture: $uri")
        return width to height
    }

    /** Thrown from the header listener to stop decoding once the size is known. */
    private object HeaderRead : RuntimeException() {
        private fun readResolve(): Any = HeaderRead
        override fun fillInStackTrace(): Throwable = this
    }

    /** The picture, upright, with its long side at most [maxLongSide]. */
    fun decode(context: Context, uri: String, maxLongSide: Int): Bitmap =
        decode(context, uri) { width, height -> maxLongSide.toDouble() / max(width, height) }

    /**
     * The picture, upright, large enough that any centered part with the proportions of [width] x [height] still
     * covers that many pixels: its short side reaches the box's long side (whichever way the picture turns).
     */
    fun decodeCovering(context: Context, uri: String, width: Int, height: Int): Bitmap =
        decode(context, uri) { sourceWidth, sourceHeight ->
            max(width, height).toDouble() / min(sourceWidth, sourceHeight)
        }

    // Decodes at [scaleOf] the picture's size, never above 1.
    private fun decode(context: Context, uri: String, scaleOf: (Int, Int) -> Double): Bitmap = try {
        val source = ImageDecoder.createSource(context.contentResolver, Uri.parse(uri))
        ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
            val scale = scaleOf(info.size.width, info.size.height)
            if (scale < 1) {
                decoder.setTargetSize(
                    max(1, (info.size.width * scale).toInt()),
                    max(1, (info.size.height * scale).toInt()),
                )
            }
            // Thumbnails are compressed again: software memory is enough.
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
        }
    } catch (e: SecurityException) {
        throw EngineException(EngineErrorCode.PERMISSION_LOST, "No permission to read $uri", e)
    } catch (e: Exception) {
        throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "Cannot decode $uri", e)
    }
}

/** The clip's range of its source: the trimmed video, or the picture for the clip's length. */
@OptIn(UnstableApi::class)
internal fun EngineClip.mediaItem(): MediaItem {
    val builder = MediaItem.Builder().setUri(sourceUri)
    return if (isImage) {
        // Media3 takes whole milliseconds: the nearest one.
        builder.setImageDurationMs((sourceSpanUs + 500) / 1000).build()
    } else {
        builder.setClippingConfiguration(
            MediaItem.ClippingConfiguration.Builder()
                .setStartPositionUs(startUs)
                .setEndPositionUs(endUs)
                .build(),
        ).build()
    }
}

/**
 * Starts an [EditedMediaItem] for the clip. A video declares its whole
 * source length (CompositionPlayer needs it) and plays at its speed (in steps
 * when it has speed ramps), keeping the pitch of its sound; a picture lasts the clip's length at
 * [pictureFrameRate].
 */
@OptIn(UnstableApi::class, ExperimentalApi::class)
internal fun EngineClip.editedItem(
    declareDuration: Boolean,
    pictureFrameRate: Int = Pictures.FRAME_RATE,
): EditedMediaItem.Builder {
    val builder = EditedMediaItem.Builder(mediaItem())
    if (isImage) {
        builder.setFrameRate(pictureFrameRate)
        return builder
    }
    if (declareDuration) builder.setDurationUs(sourceDurationUs)
    if (speed != 1f || hasSpeedSteps) {
        val provider = if (hasSpeedSteps) SteppedSpeed(speedSteps) else ConstantSpeed(speed)
        builder.setSpeed(SpeedParameters(provider, /* shouldMaintainPitch= */ true))
        // Faster clips would otherwise have more frames per second than
        // players and encoders handle.
        if (maxSpeed > 1f) builder.setFrameRate(MAX_SPED_UP_FRAME_RATE)
    }
    return builder
}

/** Highest frame rate of a sped-up clip. */
private const val MAX_SPED_UP_FRAME_RATE = 60

/**
 * The clip's speed ramps as constant-speed steps worked out by Dart. Times
 * are source time from the start of the clipped range, which is what
 * Media3's speed-changing sources read; the same provider drives the preview
 * and the export.
 */
@OptIn(UnstableApi::class)
private class SteppedSpeed(steps: List<SpeedStep>) : SpeedProvider {
    private val startsUs = LongArray(steps.size) { steps[it].startUs }
    private val speeds = FloatArray(steps.size) { steps[it].speed }

    private fun indexAt(timeUs: Long): Int {
        var low = 0
        var high = startsUs.size - 1
        while (low < high) {
            val mid = (low + high + 1) ushr 1
            if (startsUs[mid] <= timeUs) low = mid else high = mid - 1
        }
        return low
    }

    override fun getSpeed(timeUs: Long) = speeds[indexAt(timeUs)]

    override fun getNextSpeedChangeTimeUs(timeUs: Long): Long {
        val next = indexAt(timeUs) + 1
        return if (next < startsUs.size) startsUs[next] else C.TIME_UNSET
    }
}

/** The same [speed] all along. */
@OptIn(UnstableApi::class)
private class ConstantSpeed(private val speed: Float) : SpeedProvider {
    override fun getSpeed(timeUs: Long) = speed

    override fun getNextSpeedChangeTimeUs(timeUs: Long) = C.TIME_UNSET
}
