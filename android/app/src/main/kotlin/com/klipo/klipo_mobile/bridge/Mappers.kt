package com.klipo.klipo_mobile.bridge

import com.klipo.klipo_mobile.engine.AudioSource
import com.klipo.klipo_mobile.engine.ColorAdjust
import com.klipo.klipo_mobile.engine.ClipTransform
import com.klipo.klipo_mobile.engine.EngineClip
import com.klipo.klipo_mobile.engine.EngineLyricsScene
import com.klipo.klipo_mobile.engine.EngineLyricsShot
import com.klipo.klipo_mobile.engine.EngineLyricsSprite
import com.klipo.klipo_mobile.engine.EngineOverlay
import com.klipo.klipo_mobile.engine.ExportWarning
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
    zoomOutUs = zoomOutUs,
    blurInUs = blurInUs,
    blurOutUs = blurOutUs,
    speed = speed.toFloat(),
    speedSteps = speedSteps.map { SpeedStep(it.startUs, it.speed.toFloat()) },
    timelineStartUs = timelineStartUs,
    durationUs = durationUs,
    maxSpeed = maxSpeed.toFloat(),
    lutAsset = lutAsset,
    adjust = adjust?.toColorAdjust() ?: ColorAdjust.NEUTRAL,
)

internal fun AdjustMessage.toColorAdjust() = ColorAdjust(
    brightness = brightness.toInt(),
    contrast = contrast.toInt(),
    saturation = saturation.toInt(),
    temperature = temperature.toInt(),
    vignette = vignette.toInt(),
)

internal fun OverlayMessage.toEngineOverlay() = EngineOverlay(
    isImage = isImage,
    startUs = startUs,
    durationUs = durationUs,
    centerX = centerX.toFloat(),
    centerY = centerY.toFloat(),
    widthFraction = widthFraction.toFloat(),
    rotationDegrees = rotationDegrees.toFloat(),
    source = source,
    lyrics = lyrics?.let { scene ->
        EngineLyricsScene(
            width = scene.width.toInt(),
            height = scene.height.toInt(),
            pieces = scene.pieces,
            shots = scene.shots.map { shot ->
                EngineLyricsShot(
                    startUs = shot.startUs,
                    endUs = shot.endUs,
                    sprites = shot.sprites.map { sprite ->
                        EngineLyricsSprite(
                            piece = sprite.piece.toInt(),
                            clip = FloatArray(sprite.clip.size) { sprite.clip[it].toFloat() },
                            keyTimes = LongArray(sprite.keyTimes.size) { sprite.keyTimes[it] },
                            keys = FloatArray(sprite.keys.size) { sprite.keys[it].toFloat() },
                            blinkPeriodUs = sprite.blinkPeriodUs,
                            blinkOffUs = sprite.blinkOffUs,
                            blinkOriginUs = sprite.blinkOriginUs,
                        )
                    },
                )
            },
        )
    },
)

internal fun ExportTargetMessage.toExportTarget() = ExportTarget(
    targetShortSide = targetShortSide.toInt().takeIf { it > 0 },
    fileName = fileName.takeIf { it.isNotBlank() },
    options = ExportOptions(
        frameRate = if (frameRate >= 60) 60 else 30,
        quality = when (quality) {
            ExportQualityMessage.LOW -> ExportQuality.LOW
            ExportQualityMessage.RECOMMENDED -> ExportQuality.RECOMMENDED
            ExportQualityMessage.HIGH -> ExportQuality.HIGH
        },
    ),
    frame = if (outputWidth > 0 && outputHeight > 0) {
        OutputFrame(outputWidth.toInt(), outputHeight.toInt(), pixelRatio)
    } else {
        null
    },
)
