package com.klipo.klipo_mobile.engine

/** Technical description of a source video. Times are in microseconds. */
data class MediaInfo(
    val uri: String,
    val durationUs: Long,
    val width: Int,
    val height: Int,
    val rotationDegrees: Int,
    val hasAudio: Boolean,
)

/** A trimmed range of a source video, in microseconds. */
data class EngineClip(
    val sourceUri: String,
    val startUs: Long,
    val endUs: Long,
    val transform: ClipTransform = ClipTransform.IDENTITY,
)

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
