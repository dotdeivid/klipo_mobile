import '../core/features/contracts/overlay_export.dart';
import '../editor/application/playback_item.dart';
import '../editor/domain/media_time.dart';
import '../editor/domain/clip_adjust.dart';
import '../editor/domain/overlay.dart';
import '../export/domain/export_events.dart';
import '../export/domain/export_failure.dart';
import '../export/domain/export_resolution.dart';
import 'engine_ports.dart';
import 'export_warnings.dart';
import 'generated/engine_api.g.dart';
import 'generated/media_api.g.dart';

/// The conversions from the app's own types to the native engine's messages.
/// Everything the engine receives is built here, so the application layer
/// does not know the wire format.

/// [item] as the engine plays it.
///
/// The speed curve is computed here, not in the engine: it receives the
/// timeline duration, the fastest speed and, with ramps, the steps of constant
/// speed it plays (see `SpeedCurve.stepStarts`). An audio has no picture, so
/// it carries the neutral placement, filter and adjustments.
ClipMessage clipMessageOf(PlaybackItem item) {
  final curve = item.curve;
  final visual = item is VisualPlaybackItem ? item : null;
  final transform = visual?.transform;
  final spans = visual?.spans;
  return ClipMessage(
    sourceUri: item.sourceUri,
    sourceDurationUs: item.sourceDurationUs.us,
    startUs: item.startUs.us,
    endUs: item.endUs.us,
    volume: item.volume,
    scale: transform?.scale ?? 1,
    rotationDegrees: transform?.rotationDegrees ?? 0,
    offsetX: transform?.offsetX ?? 0,
    offsetY: transform?.offsetY ?? 0,
    isImage: visual?.isImage ?? false,
    fadeInUs: item.fades.inUs,
    fadeOutUs: item.fades.outUs,
    zoomInUs: spans?.zoom.inUs ?? 0,
    zoomInScale: spans?.zoom.inScale ?? 1,
    zoomOutUs: spans?.zoom.outUs ?? 0,
    zoomOutScale: spans?.zoom.outScale ?? 1,
    blurInUs: spans?.blur.inUs ?? 0,
    blurOutUs: spans?.blur.outUs ?? 0,
    steadyBlur: visual?.steadyBlur ?? false,
    speed: item.speed.base,
    durationUs: curve.duration.us,
    maxSpeed: curve.maxSpeed,
    speedSteps: [
      for (final step in curve.stepStarts)
        SpeedStepMessage(startUs: step.startUs, speed: step.speed),
    ],
    timelineStartUs: item.timelineStartUs.us,
    lutAsset: visual?.lutAsset,
    adjust: adjustMessageOf(visual?.adjust ?? ClipAdjust.neutral),
  );
}

/// What of [item] changes live while it plays (see
/// `PlaybackEngine.setLiveParams`). An audio only has meaning for its volume.
ClipLiveMessage clipLiveMessageOf(PlaybackItem item) {
  final visual = item is VisualPlaybackItem ? item : null;
  final spans = visual?.spans;
  return ClipLiveMessage(
    volume: item.volume,
    fadeInUs: item.fades.inUs,
    fadeOutUs: item.fades.outUs,
    zoomInUs: spans?.zoom.inUs ?? 0,
    zoomInScale: spans?.zoom.inScale ?? 1,
    zoomOutUs: spans?.zoom.outUs ?? 0,
    zoomOutScale: spans?.zoom.outScale ?? 1,
    blurInUs: spans?.blur.inUs ?? 0,
    blurOutUs: spans?.blur.outUs ?? 0,
    steadyBlur: visual?.steadyBlur ?? false,
    lutAsset: visual?.lutAsset,
    adjust: adjustMessageOf(visual?.adjust ?? ClipAdjust.neutral),
  );
}

/// [message], how one output of a batch ended, as the app knows it.
ExportOutcome exportOutcomeOf(ExportOutcomeMessage message) => message.saved
    ? ExportSaved(message.index, exportWarningsOf(message.warnings))
    : ExportNotSaved(
        message.index,
        EngineFailure(
          EngineFailureKind.fromWire(message.errorCode),
          message.errorMessage,
        ),
      );

/// [adjust] as the engine takes it.
AdjustMessage adjustMessageOf(ClipAdjust adjust) => AdjustMessage(
  brightness: adjust.brightness,
  contrast: adjust.contrast,
  saturation: adjust.saturation,
  temperature: adjust.temperature,
  vignette: adjust.vignette,
);

/// The overlay [overlay] with what its exporter drew ([export]), as the
/// engine draws it over the video.
OverlayMessage overlayMessageOf(Overlay overlay, OverlayExport export) {
  final placement = overlay.placement;
  return OverlayMessage(
    isImage: export.isImage,
    startUs: overlay.startUs.us,
    durationUs: overlay.durationUs.us,
    centerX: placement.centerX,
    centerY: placement.centerY,
    widthFraction: export.baseWidthFraction * placement.scale,
    rotationDegrees: placement.rotationDegrees,
    source: export.source,
    scene: export.scene == null ? null : sceneMessageOf(export.scene!),
  );
}

/// [scene] as the engine takes it.
SpriteSceneMessage sceneMessageOf(SpriteSceneExport scene) =>
    SpriteSceneMessage(
      width: scene.width,
      height: scene.height,
      pieces: scene.pieces,
      shots: [
        for (final shot in scene.shots)
          SpriteShotMessage(
            startUs: shot.startUs,
            endUs: shot.endUs,
            sprites: [
              for (final sprite in shot.sprites)
                SpriteMessage(
                  piece: sprite.piece,
                  clip: sprite.clip,
                  keyTimes: sprite.keyTimes,
                  keys: sprite.keys,
                  blinkPeriodUs: sprite.blinkPeriodUs,
                  blinkOffUs: sprite.blinkOffUs,
                  blinkOriginUs: sprite.blinkOriginUs,
                ),
            ],
          ),
      ],
    );

/// [target] as the engine takes it.
ExportTargetMessage exportTargetMessageOf(ExportTarget target) =>
    ExportTargetMessage(
      targetShortSide: target.resolution.shortSide ?? 0,
      fileName: target.fileName,
      outputWidth: target.outputWidth,
      outputHeight: target.outputHeight,
      pixelRatio: target.pixelRatio,
      frameRate: target.options.frameRate.fps,
      quality: ExportQualityMessage.values.byName(target.options.quality.name),
      audioOnly: target.audioOnly,
    );

/// [status], the export the engine reports running, as the app knows it.
ExportStatus exportStatusOf(ExportStatusMessage status) => ExportStatus(
  resolutions: [
    for (final target in status.targets)
      ExportResolution.values.firstWhere(
        (r) => (r.shortSide ?? 0) == target.targetShortSide,
        orElse: () => ExportResolution.original,
      ),
  ],
  fileNames: [for (final target in status.targets) target.fileName],
  index: status.index,
  percent: status.percent,
  outcomes: [for (final outcome in status.outcomes) exportOutcomeOf(outcome)],
  audioOnly:
      status.targets.isNotEmpty && status.targets.every((t) => t.audioOnly),
);

/// [info] as the app knows it.
MediaInfo mediaInfoOf(MediaInfoMessage info) => MediaInfo(
  uri: info.uri,
  durationUs: SourceUs(info.durationUs),
  width: info.width,
  height: info.height,
  rotationDegrees: info.rotationDegrees,
  hasAudio: info.hasAudio,
  isImage: info.isImage,
);

/// [audio] as the app knows it.
AudioSourceInfo audioSourceOf(AudioSourceMessage audio) => AudioSourceInfo(
  uri: audio.uri,
  name: audio.name,
  durationUs: SourceUs(audio.durationUs),
);

/// [state] as the app knows it.
EnginePlaybackState playbackStateOf(PlaybackStateMessage state) =>
    EnginePlaybackState(
      isPlaying: state.isPlaying,
      clipIndex: state.clipIndex,
      positionInClip: TimelineUs(state.positionInClipUs),
      ended: state.ended,
    );

/// [size] as the app knows it.
EngineVideoSize videoSizeOf(VideoSizeMessage size) => EngineVideoSize(
  width: size.width,
  height: size.height,
  rotationCorrectionDegrees: size.rotationCorrectionDegrees,
  pixelAspectRatio: size.pixelAspectRatio,
);
