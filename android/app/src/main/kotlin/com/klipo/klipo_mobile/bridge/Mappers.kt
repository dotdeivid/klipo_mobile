package com.klipo.klipo_mobile.bridge

import com.klipo.klipo_mobile.engine.AudioSource
import com.klipo.klipo_mobile.engine.ColorAdjust
import com.klipo.klipo_mobile.engine.ClipTransform
import com.klipo.klipo_mobile.engine.EngineClip
import com.klipo.klipo_mobile.engine.LiveClip
import com.klipo.klipo_mobile.engine.EngineSpriteScene
import com.klipo.klipo_mobile.engine.EngineSpriteShot
import com.klipo.klipo_mobile.engine.EngineOverlay
import com.klipo.klipo_mobile.engine.EngineOverlayContent
import com.klipo.klipo_mobile.engine.EngineSprite
import com.klipo.klipo_mobile.engine.EngineSpriteKey
import com.klipo.klipo_mobile.engine.ExportWarning
import com.klipo.klipo_mobile.export.TargetOutcome
import com.klipo.klipo_mobile.engine.MediaInfo
import com.klipo.klipo_mobile.engine.ExportOptions
import com.klipo.klipo_mobile.engine.ExportQuality
import com.klipo.klipo_mobile.engine.OutputFrame
import com.klipo.klipo_mobile.engine.PlaybackState
import com.klipo.klipo_mobile.engine.SpeedStep
import com.klipo.klipo_mobile.engine.VideoGeometry
import com.klipo.klipo_mobile.export.ExportTarget

/** Conversions between the Pigeon messages and the engine models. */

internal fun MediaInfo.toMessage() = MediaInfoMessage(
    uri = uri,
    durationUs = durationUs,
    width = width.toLong(),
    height = height.toLong(),
    rotationDegrees = rotationDegrees.toLong(),
    hasAudio = hasAudio,
    isImage = isImage,
)

internal fun AudioSource.toMessage() = AudioSourceMessage(uri = uri, name = name, durationUs = durationUs)

internal fun PlaybackState.toMessage() = PlaybackStateMessage(
    isPlaying = isPlaying,
    clipIndex = clipIndex.toLong(),
    positionInClipUs = positionInClipUs,
    ended = ended,
)

internal fun VideoGeometry.toMessage() = VideoSizeMessage(
    width = width.toLong(),
    height = height.toLong(),
    rotationCorrectionDegrees = rotationCorrectionDegrees.toLong(),
    pixelAspectRatio = pixelAspectRatio.toDouble(),
)

internal fun ExportWarning.toMessage() = when (this) {
    is ExportWarning.ResolutionReduced -> ExportWarningMessage("resolution_reduced", outputHeight.toLong())
    ExportWarning.HdrToSdr -> ExportWarningMessage("hdr_to_sdr")
}

internal fun TargetOutcome.toMessage(index: Int) = when (this) {
    is TargetOutcome.Saved -> ExportOutcomeMessage(
        index = index.toLong(),
        saved = true,
        warnings = warnings.map { it.toMessage() },
        errorCode = "",
        errorMessage = "",
    )
    is TargetOutcome.Failed -> ExportOutcomeMessage(
        index = index.toLong(),
        saved = false,
        warnings = emptyList(),
        errorCode = error.code.wireName,
        errorMessage = error.message ?: "",
    )
}

internal fun ClipLiveMessage.toLiveClip() = LiveClip(
    volume = volume.toFloat(),
    lutAsset = lutAsset,
    adjust = adjust?.toColorAdjust() ?: ColorAdjust.NEUTRAL,
    fadeInUs = fadeInUs,
    fadeOutUs = fadeOutUs,
    zoomInUs = zoomInUs,
    zoomInScale = zoomInScale.toFloat(),
    zoomOutUs = zoomOutUs,
    zoomOutScale = zoomOutScale.toFloat(),
    blurInUs = blurInUs,
    blurOutUs = blurOutUs,
    steadyBlur = steadyBlur,
)

internal fun ClipMessage.toEngineClip() = EngineClip(
    sourceUri = sourceUri,
    sourceDurationUs = sourceDurationUs,
    startUs = startUs,
    endUs = endUs,
    volume = volume.toFloat(),
    transform = ClipTransform(
        scale = scale.toFloat(),
        rotationDegrees = rotationDegrees.toFloat(),
        offsetX = offsetX.toFloat(),
        offsetY = offsetY.toFloat(),
    ),
    isImage = isImage,
    fadeInUs = fadeInUs,
    fadeOutUs = fadeOutUs,
    zoomInUs = zoomInUs,
    zoomInScale = zoomInScale.toFloat(),
    zoomOutUs = zoomOutUs,
    zoomOutScale = zoomOutScale.toFloat(),
    blurInUs = blurInUs,
    blurOutUs = blurOutUs,
    steadyBlur = steadyBlur,
    speed = speed.toFloat(),
    speedSteps = speedSteps.map { SpeedStep(it.startUs, it.speed.toFloat()) },
    timelineStartUs = timelineStartUs,
    durationUs = durationUs,
    maxSpeed = maxSpeed.toFloat(),
    lutAsset = lutAsset,
    adjust = adjust?.toColorAdjust() ?: ColorAdjust.NEUTRAL,
)

internal fun AdjustMessage.toColorAdjust() = ColorAdjust(
    brightness = brightness.toIntChecked("brightness"),
    contrast = contrast.toIntChecked("contrast"),
    saturation = saturation.toIntChecked("saturation"),
    temperature = temperature.toIntChecked("temperature"),
    vignette = vignette.toIntChecked("vignette"),
)

internal fun OverlayMessage.toEngineOverlay() = EngineOverlay(
    content = when {
        scene != null -> EngineOverlayContent.AnimatedScene(scene.toEngineScene())
        isImage -> EngineOverlayContent.PictureUri(source)
        else -> EngineOverlayContent.StaticTextPng(source)
    },
    startUs = startUs,
    durationUs = durationUs,
    centerX = centerX.toFloat(),
    centerY = centerY.toFloat(),
    widthFraction = widthFraction.toFloat(),
    rotationDegrees = rotationDegrees.toFloat(),
)

private fun SpriteSceneMessage.toEngineScene() = EngineSpriteScene(
    width = width.toIntChecked("width"),
    height = height.toIntChecked("height"),
    pieces = pieces,
    shots = shots.map { shot ->
        EngineSpriteShot(startUs = shot.startUs, endUs = shot.endUs, sprites = shot.sprites.map { it.toEngineSprite() })
    },
)

/** The wire sends the keys as parallel lists: times, and [SPRITE_KEY_VALUES] values per key. */
private fun SpriteMessage.toEngineSprite() = EngineSprite(
    piece = piece.toIntChecked("piece"),
    clip = FloatArray(clip.size) { clip[it].toFloat() },
    keys = keyTimes.indices.map { i ->
        val at = i * SPRITE_KEY_VALUES
        EngineSpriteKey(
            timeUs = keyTimes[i],
            cx = keys[at].toFloat(),
            cy = keys[at + 1].toFloat(),
            sx = keys[at + 2].toFloat(),
            sy = keys[at + 3].toFloat(),
            alpha = keys[at + 4].toFloat(),
            jump = keys[at + 5] != 0.0,
        )
    },
    blinkPeriodUs = blinkPeriodUs,
    blinkOffUs = blinkOffUs,
    blinkOriginUs = blinkOriginUs,
)

/** Values per key on the wire: cx, cy, sx, sy, alpha and 1 when the key is a jump. */
private const val SPRITE_KEY_VALUES = 6

internal fun ExportTargetMessage.toExportTarget() = ExportTarget(
    targetShortSide = targetShortSide.toIntChecked("targetShortSide").takeIf { it > 0 },
    fileName = fileName.takeIf { it.isNotBlank() },
    audioOnly = audioOnly,
    options = ExportOptions(
        frameRate = if (frameRate >= 60) 60 else 30,
        quality = when (quality) {
            ExportQualityMessage.LOW -> ExportQuality.LOW
            ExportQualityMessage.RECOMMENDED -> ExportQuality.RECOMMENDED
            ExportQualityMessage.HIGH -> ExportQuality.HIGH
        },
    ),
    frame = if (outputWidth > 0 && outputHeight > 0) {
        OutputFrame(outputWidth.toIntChecked("outputWidth"), outputHeight.toIntChecked("outputHeight"), pixelRatio)
    } else {
        null
    },
)

/** The Int value of this wire number, or [IllegalArgumentException] naming [what] when it does not fit. */
internal fun Long.toIntChecked(what: String): Int = try {
    Math.toIntExact(this)
} catch (e: ArithmeticException) {
    throw IllegalArgumentException("$what is out of range: $this", e)
}
