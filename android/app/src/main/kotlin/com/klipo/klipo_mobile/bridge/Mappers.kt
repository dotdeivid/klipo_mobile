package com.klipo.klipo_mobile.bridge

import com.klipo.klipo_mobile.engine.AudioSource
import com.klipo.klipo_mobile.engine.ColorAdjust
import com.klipo.klipo_mobile.engine.ClipTransform
import com.klipo.klipo_mobile.engine.EngineClip
import com.klipo.klipo_mobile.engine.EngineLyricsLine
import com.klipo.klipo_mobile.engine.EngineLyricsUnit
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
    lyricsLines = lyricsLines?.map { line ->
        EngineLyricsLine(
            png = line.png,
            startUs = line.startUs,
            endUs = line.endUs,
            units = line.units.map { unit ->
                EngineLyricsUnit(
                    startUs = unit.startUs,
                    fadeUs = unit.fadeUs,
                    rects = FloatArray(unit.rects.size) { unit.rects[it].toFloat() },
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
