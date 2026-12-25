package com.klipo.klipo_mobile.engine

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
    /** Playback speed: 2 plays twice as fast, so the clip lasts half as long. */
    val speed: Float = 1f,
    /**
     * Progressive speed: 1x to [speedRampInSpeed] over [speedRampInUs] of timeline at the start
     * (that speed then governs the body instead of [speed]), and from the body speed to
     * [speedRampOutSpeed] over the last [speedRampOutUs]. 0 means no ramp.
     */
    val speedRampInUs: Long = 0,
    val speedRampInSpeed: Float = 1f,
    val speedRampOutUs: Long = 0,
    val speedRampOutSpeed: Float = 1f,
    /** Where the item starts on the timeline; audios use it to leave silent gaps. */
    val timelineStartUs: Long = 0,
) {
    /** Length of the clip's range of its source. */
    val sourceSpanUs get() = endUs - startUs

    /** How the speed varies along the clip. */
    val curve get() = SpeedCurve(sourceSpanUs, speed, speedRampInUs, speedRampInSpeed, speedRampOutUs, speedRampOutSpeed)

    /** Length of the clip on the timeline, after its [speed] and its ramps. */
    val durationUs get() = curve.durationUs
    val hasFades get() = fadeInUs > 0 || fadeOutUs > 0
}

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

/** Proportions of the frame the video is composed on, e.g. 9:16. */
data class CanvasAspect(val width: Int, val height: Int) {
    init {
        require(width > 0 && height > 0) { "Invalid canvas aspect $width:$height" }
    }
}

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
