package com.klipo.klipo_mobile.engine

import kotlin.math.roundToLong

/**
 * Technical description of a source video or picture. Times are in
 * microseconds; a picture has no duration (0) and is already upright.
 */
data class MediaInfo(
    val uri: String,
    val durationUs: Long,
    val width: Int,
    val height: Int,
    val rotationDegrees: Int,
    val hasAudio: Boolean,
    val isImage: Boolean = false,
)

/** The sound of a file: an audio file or the soundtrack of a video. */
data class AudioSource(
    val uri: String,
    /** File name without its extension. */
    val name: String,
    val durationUs: Long,
)

data class EngineClip(
    val sourceUri: String,
    /** Length of the whole source, before trimming. */
    val sourceDurationUs: Long,
    val startUs: Long,
    val endUs: Long,
    val transform: ClipTransform = ClipTransform.IDENTITY,
    /** Gain of the clip's sound: 0 silences it, 1 keeps it, 2 doubles it. */
    val volume: Float = 1f,
    /** A still picture shown for [endUs] - [startUs]. */
    val isImage: Boolean = false,
    /** Fade from black and silence at the start, and to them at the end; 0 means none. */
    val fadeInUs: Long = 0,
    val fadeOutUs: Long = 0,
    /** Zoom and blur of the clip's transitions at its start and end; 0 means none. */
    val zoomInUs: Long = 0,
    val zoomOutUs: Long = 0,
    val blurInUs: Long = 0,
    val blurOutUs: Long = 0,
    /** Playback speed: 2 plays twice as fast, so the clip lasts half as long. */
    val speed: Float = 1f,
    /**
     * Progressive speed, worked out by Dart: empty when the clip plays at the constant [speed];
     * otherwise the steps of constant speed it plays instead.
     */
    val speedSteps: List<SpeedStep> = emptyList(),
    /** Where the item starts on the timeline; audios use it to leave silent gaps. */
    val timelineStartUs: Long = 0,
    /** Length of the clip on the timeline, after its speed and its steps (Dart owns the curve). */
    val durationUs: Long = if (speed == 1f) endUs - startUs else ((endUs - startUs) / speed.toDouble()).roundToLong(),
    /** Fastest speed anywhere along the clip. */
    val maxSpeed: Float = speed,
    /** Flutter asset path of the LUT image of the clip's color filter; null for none. */
    val lutAsset: String? = null,
    /** Color adjustments drawn after the filter. */
    val adjust: ColorAdjust = ColorAdjust.NEUTRAL,
) {
    /** Whether the clip's frames are colored by a filter or by adjustments, so they need drawing. */
    val hasLook get() = lutAsset != null || !adjust.isNeutral

    /** Length of the clip's range of its source. */
    val sourceSpanUs get() = endUs - startUs

    /** Whether the speed changes along the clip (a stepped curve). */
    val hasSpeedSteps get() = speedSteps.isNotEmpty()

    /** Timeline-to-source mapping of the clip, for the scrubbing player. */
    val curve get() = SpeedCurve(sourceSpanUs, speed, speedSteps)
    val hasFades get() = fadeInUs > 0 || fadeOutUs > 0
}

/**
 * Color adjustments of a clip as the user set them: [brightness], [contrast], [saturation] and
 * [temperature] from -100 to 100 (0 changes nothing), [vignette] from 0 to 100.
 */
data class ColorAdjust(
    val brightness: Int = 0,
    val contrast: Int = 0,
    val saturation: Int = 0,
    val temperature: Int = 0,
    val vignette: Int = 0,
) {
    val isNeutral get() = this == NEUTRAL

    /** Whether some adjustment is a plain color transform (everything but the vignette). */
    val hasMatrix get() = brightness != 0 || contrast != 0 || saturation != 0 || temperature != 0

    companion object {
        val NEUTRAL = ColorAdjust()
    }
}

/** From [startUs] of source time (from the clip's start) the clip plays at [speed], until the next step. */
data class SpeedStep(val startUs: Long, val speed: Float)

/**
 * Placement of a clip on the canvas, after fitting and centering it: scale
 * over the fitted size, clockwise degrees, offsets as fractions of the canvas
 * size (positive moves right and down).
 */
data class ClipTransform(
    val scale: Float = 1f,
    val rotationDegrees: Float = 0f,
    val offsetX: Float = 0f,
    val offsetY: Float = 0f,
) {
    val isIdentity get() = this == IDENTITY

    companion object {
        val IDENTITY = ClipTransform()
    }
}

/**
 * A text (a PNG file at [source]) or a picture ([isImage], a content URI at
 * [source]) drawn over the exported frame from [startUs] for [durationUs].
 * Placement in an output frame of W x H pixels: [widthFraction] * W pixels
 * wide (height keeps the bitmap's ratio), centered at ([centerX] * W,
 * [centerY] * H) from the top left, rotated [rotationDegrees] clockwise.
 */
data class EngineOverlay(
    val isImage: Boolean,
    val startUs: Long,
    val durationUs: Long,
    val centerX: Float,
    val centerY: Float,
    val widthFraction: Float,
    val rotationDegrees: Float,
    val source: String,
    /** The scene of animated lyrics; null for any other overlay ([source] is then unused). */
    val lyrics: EngineLyricsScene? = null,
)

/** Animated lyrics drawn into one [width] x [height] bitmap: PNGs of laid out lines ([pieces]) drawn by [shots]. */
data class EngineLyricsScene(
    val width: Int,
    val height: Int,
    val pieces: List<String>,
    val shots: List<EngineLyricsShot>,
)

/** The sprites shown from [startUs] until [endUs]; shots come in time order and never overlap. */
data class EngineLyricsShot(
    val startUs: Long,
    val endUs: Long,
    val sprites: List<EngineLyricsSprite>,
)

/**
 * Piece [piece] drawn at its own size, only through [clip] when not empty (left, top, right, bottom fractions of the
 * piece, four values per rect), posed by [keyTimes] and [keys] (six values per key: center x and y as fractions of the
 * bitmap, scale x and y, opacity, 1 when it jumps to the key instead of moving there linearly). Hidden for the last
 * [blinkOffUs] of every [blinkPeriodUs] from [blinkOriginUs], when that period is above 0.
 */
class EngineLyricsSprite(
    val piece: Int,
    val clip: FloatArray,
    val keyTimes: LongArray,
    val keys: FloatArray,
    val blinkPeriodUs: Long = 0,
    val blinkOffUs: Long = 0,
    val blinkOriginUs: Long = 0,
)

data class PlaybackState(
    val isPlaying: Boolean,
    val clipIndex: Int,
    val positionInClipUs: Long,
    val ended: Boolean,
)

/**
 * Display size of the video (already rotated). [rotationCorrectionDegrees] is
 * the clockwise rotation the UI must still apply because the surface did not.
 */
data class VideoGeometry(
    val width: Int,
    val height: Int,
    val rotationCorrectionDegrees: Int,
    val pixelAspectRatio: Float,
)

enum class EngineErrorCode(val wireName: String) {
    UNSUPPORTED_FILE("unsupported_file"),
    PERMISSION_LOST("permission_lost"),
    PLAYBACK_FAILED("playback_failed"),
    NO_SPACE("no_space"),
    EXPORT_FAILED("export_failed"),
    NO_AUDIO("no_audio"),
    EXPORT_BUSY("export_busy"),
    CANCELLED("cancelled"),
}

/**
 * The frame an export writes, computed by Dart: [width] x [height] pixels, with [pixelRatio] output
 * pixels over native ones (at most 1) to scale the bitrate and the space needed.
 */
data class OutputFrame(val width: Int, val height: Int, val pixelRatio: Double)

/** Bitrate level of an export; [factor] scales the recommended bitrate. */
enum class ExportQuality(val factor: Double) {
    LOW(0.5),
    RECOMMENDED(1.0),
    HIGH(1.5),
}

/** How every output is encoded besides its size: [frameRate] is the highest rate (30 or 60). */
data class ExportOptions(val frameRate: Int = 30, val quality: ExportQuality = ExportQuality.RECOMMENDED)

/** Something the export had to change to succeed on this device. */
sealed interface ExportWarning {
    /** The encoder could not keep the original resolution. */
    data class ResolutionReduced(val outputHeight: Int) : ExportWarning

    /** HDR could not be kept and was converted to SDR. */
    data object HdrToSdr : ExportWarning
}

/** Receives export events on the main thread. Exactly one terminal call. */
interface ExportListener {
    fun onProgress(percent: Int)

    fun onCompleted(warnings: List<ExportWarning>)

    fun onFailed(error: EngineException)
}

/** A running export. Cancelling stops it without further listener calls. */
interface ExportJob {
    fun cancel()
}

class EngineException(
    val code: EngineErrorCode,
    message: String,
    cause: Throwable? = null,
) : Exception(message, cause)
