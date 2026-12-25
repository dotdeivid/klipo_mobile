package com.klipo.klipo_mobile.engine.media3

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.media.ExifInterface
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
import com.klipo.klipo_mobile.engine.SpeedCurve
import kotlin.math.max

/** Still pictures (photos) used as clips. */
internal object Pictures {
    /** Frames per second written for a picture. */
    const val FRAME_RATE = 30

    /** Long side a picture is reduced to when it sets the output size. */
    const val MAX_LONG_SIDE = 1920

    fun isImage(context: Context, uri: String): Boolean =
        context.contentResolver.getType(Uri.parse(uri))?.startsWith("image/") == true

    /** Width and height as displayed, after the photo's orientation. */
    fun displaySize(context: Context, uri: String): Pair<Int, Int> {
        val parsed = Uri.parse(uri)
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        val orientation = try {
            context.contentResolver.openInputStream(parsed)?.use { BitmapFactory.decodeStream(it, null, bounds) }
            context.contentResolver.openInputStream(parsed)?.use {
                ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
            } ?: ExifInterface.ORIENTATION_NORMAL
        } catch (e: SecurityException) {
            throw EngineException(EngineErrorCode.PERMISSION_LOST, "No permission to read $uri", e)
        } catch (e: Exception) {
            throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "Cannot open $uri", e)
        }
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
            throw EngineException(EngineErrorCode.UNSUPPORTED_FILE, "Not a picture: $uri")
        }
        val quarterTurn = orientation in QUARTER_TURNS
        return if (quarterTurn) bounds.outHeight to bounds.outWidth else bounds.outWidth to bounds.outHeight
    }

    /** The picture, upright, with its long side at most [maxLongSide]. */
    fun decode(context: Context, uri: String, maxLongSide: Int): Bitmap = try {
        val source = ImageDecoder.createSource(context.contentResolver, Uri.parse(uri))
        ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
            val longSide = max(info.size.width, info.size.height)
            if (longSide > maxLongSide) {
                val scale = maxLongSide.toDouble() / longSide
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

    private val QUARTER_TURNS = setOf(
        ExifInterface.ORIENTATION_ROTATE_90,
        ExifInterface.ORIENTATION_ROTATE_270,
        ExifInterface.ORIENTATION_TRANSPOSE,
        ExifInterface.ORIENTATION_TRANSVERSE,
    )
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
 * [Pictures.FRAME_RATE].
 */
@OptIn(UnstableApi::class, ExperimentalApi::class)
internal fun EngineClip.editedItem(declareDuration: Boolean): EditedMediaItem.Builder {
    val builder = EditedMediaItem.Builder(mediaItem())
    if (isImage) {
        builder.setFrameRate(Pictures.FRAME_RATE)
        return builder
    }
    if (declareDuration) builder.setDurationUs(sourceDurationUs)
    if (speed != 1f || curve.hasRamps) {
        val provider = curve.takeIf { it.hasRamps }?.let { SteppedSpeed(it) } ?: ConstantSpeed(speed)
        builder.setSpeed(SpeedParameters(provider, /* shouldMaintainPitch= */ true))
        // Faster clips would otherwise have more frames per second than
        // players and encoders handle.
        if (curve.maxSpeed > 1f) builder.setFrameRate(MAX_SPED_UP_FRAME_RATE)
    }
    return builder
}

/** Highest frame rate of a sped-up clip. */
private const val MAX_SPED_UP_FRAME_RATE = 60

/**
 * The clip's speed ramps as constant-speed steps (see [SpeedCurve]). Times
 * are source time from the start of the clipped range, which is what
 * Media3's speed-changing sources read; the same provider drives the preview
 * and the export.
 */
@OptIn(UnstableApi::class)
private class SteppedSpeed(curve: SpeedCurve) : SpeedProvider {
    private val startsUs: LongArray
    private val speeds: FloatArray

    init {
        val (starts, steps) = curve.stepStarts()
        startsUs = starts
        speeds = steps
    }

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
