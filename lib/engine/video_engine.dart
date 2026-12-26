import 'dart:async';

import 'package:flutter/services.dart';

import '../export/domain/export_failure.dart';
import 'engine_ports.dart';
import '../export/domain/export_events.dart';
import 'generated/engine_api.g.dart';

export 'generated/engine_api.g.dart'
    show
        AudioSourceMessage,
        ClipMessage,
        ExportStatusMessage,
        ExportTargetMessage,
        MediaInfoMessage,
        PlaybackStateMessage,
        VideoSizeMessage;

/// Dart client of the native video engine.
///
/// Wraps the Pigeon APIs, turns platform errors into [EngineFailure] and
/// exposes native events as streams.
class VideoEngine
    implements
        EngineEventsApi,
        PlaybackEngine,
        MediaPickerPort,
        MediaProbe,
        ThumbnailSource,
        FrameSaver,
        ExportEngine,
        ProjectStorage {
  VideoEngine({VideoPickerApi? picker, EngineApi? api})
    : _picker = picker ?? VideoPickerApi(),
      _api = api ?? EngineApi() {
    EngineEventsApi.setUp(this);
  }

  final VideoPickerApi _picker;
  final EngineApi _api;
  final _playbackStates = StreamController<PlaybackStateMessage>.broadcast();
  final _videoSizes = StreamController<VideoSizeMessage>.broadcast();
  final _failures = StreamController<EngineFailure>.broadcast();
  final _exportEvents = StreamController<ExportEvent>.broadcast();

  @override
  Stream<PlaybackStateMessage> get playbackStates => _playbackStates.stream;
  @override
  Stream<VideoSizeMessage> get videoSizes => _videoSizes.stream;
  @override
  Stream<EngineFailure> get failures => _failures.stream;
  @override
  Stream<ExportEvent> get exportEvents => _exportEvents.stream;

  /// Opens the gallery picker for a video or photo. Null when cancelled.
  @override
  Future<String?> pickMedia() => _guard(_picker.pickMedia);

  /// Opens the gallery picker for several videos and photos. Empty when
  /// cancelled.
  @override
  Future<List<String>> pickManyMedia() => _guard(_picker.pickManyMedia);

  /// Opens the file picker for a video, which gives its real name. Null when
  /// cancelled.
  @override
  Future<String?> pickVideoFile() => _guard(_picker.pickVideoFile);

  /// Opens the system file picker for audio files. Empty when cancelled.
  @override
  Future<List<String>> pickAudios() => _guard(_picker.pickAudios);

  /// Releases the lasting read access to every picked file not in [uris].
  @override
  Future<void> keepReadAccessOnly(Set<String> uris) =>
      _guard(() => _picker.keepReadAccessOnly(uris.toList()));

  @override
  Future<MediaInfoMessage> probe(String uri) => _guard(() => _api.probe(uri));

  /// The sound of [uri]; fails with [EngineFailureKind.noAudio] if it has none.
  @override
  Future<AudioSourceMessage> probeAudio(String uri) =>
      _guard(() => _api.probeAudio(uri));

  /// Loudness of the sound of [uri]: one byte (0 silent, 255 loudest) per
  /// [stepUs] of the source.
  @override
  Future<Uint8List> audioLevels(String uri, {required int stepUs}) =>
      _guard(() => _api.audioLevels(uri, stepUs));

  /// Creates the preview player and returns its texture id.
  @override
  Future<int> createPreview() => _guard(_api.createPreview);

  /// Frames are fitted into a black canvas of [canvasAspectRatio]; [audios]
  /// play back to back from the start.
  @override
  Future<void> setClips(
    List<ClipMessage> clips, {
    List<ClipMessage> audios = const [],
    int clipIndex = 0,
    int positionInClipUs = 0,
    required double canvasAspectRatio,
  }) => _guard(
    () => _api.setClips(
      clips,
      audios,
      clipIndex,
      positionInClipUs,
      canvasAspectRatio,
    ),
  );

  @override
  Future<void> play() => _guard(_api.play);

  @override
  Future<void> pause() => _guard(_api.pause);

  @override
  Future<void> seekTo(int clipIndex, int positionInClipUs) =>
      _guard(() => _api.seekTo(clipIndex, positionInClipUs));

  @override
  Future<void> setScrubbing(bool enabled) =>
      _guard(() => _api.setScrubbing(enabled));

  /// Changes the gain of each loaded clip and audio, and mutes the clips,
  /// live.
  @override
  Future<void> setVolumes(
    List<double> volumes, {
    List<double> audioVolumes = const [],
    required bool muted,
  }) => _guard(() => _api.setVolumes(volumes, audioVolumes, muted));

  /// Changes the color filter (LUT asset or null) of each loaded clip, live.
  @override
  Future<void> setFilters(List<String?> lutAssets) =>
      _guard(() => _api.setFilters(lutAssets));

  /// Changes the color adjustments of each loaded clip, live.
  @override
  Future<void> setAdjusts(List<AdjustMessage> adjusts) =>
      _guard(() => _api.setAdjusts(adjusts));

  @override
  Future<void> setFades(List<int> fadeInsUs, List<int> fadeOutsUs) =>
      _guard(() => _api.setFades(fadeInsUs, fadeOutsUs));

  @override
  Future<void> setTransitionSpans(
    List<int> zoomInsUs,
    List<int> zoomOutsUs,
    List<int> blurInsUs,
    List<int> blurOutsUs,
  ) => _guard(
    () => _api.setTransitionSpans(zoomInsUs, zoomOutsUs, blurInsUs, blurOutsUs),
  );

  /// JPEG bytes of a frame. Fails with [EngineFailureKind.cancelled] after
  /// [cancelThumbnail].
  @override
  Future<Uint8List> thumbnail({
    required int requestId,
    required String uri,
    required int timeUs,
    required int minShortEdgePx,
    required bool exact,
  }) => _guard(
    () => _api.thumbnail(requestId, uri, timeUs, minShortEdgePx, exact),
  );

  @override
  Future<void> cancelThumbnail(int requestId) =>
      _guard(() => _api.cancelThumbnail(requestId));

  @override
  Future<void> disposePreview() => _guard(_api.disposePreview);

  /// Private directory where projects are saved.
  @override
  Future<String> projectsDirectory() => _guard(_api.projectsDirectory);

  @override
  Future<void> deleteUnusedFrames(Set<String> usedUris) =>
      _guard(() => _api.deleteUnusedFrames(usedUris.toList()));

  @override
  Future<String> extractFrame(String uri, int sourceUs) =>
      _guard(() => _api.extractFrame(uri, sourceUs));

  /// Estimated bitrate (bps) of the low, recommended and high levels.
  @override
  Future<List<int>> estimateBitrates(
    List<ClipMessage> clips, {
    required double pixelRatio,
    required int frameRate,
  }) => _guard(() => _api.estimateBitrates(clips, pixelRatio, frameRate));

  /// Starts exporting [clips], with [audios] mixed in, to the gallery, once
  /// per entry of [targets]; follow it in [exportEvents].
  /// The video is fitted in the black frame each target describes. Frees the
  /// preview decoders: reload the preview when it ends.
  @override
  Future<void> startExport(
    List<ClipMessage> clips, {
    List<ClipMessage> audios = const [],
    List<OverlayMessage> overlays = const [],
    required List<ExportTargetMessage> targets,
  }) => _guard(() => _api.startExport(clips, audios, overlays, targets));

  /// The export running in the background, or null.
  @override
  Future<ExportStatusMessage?> exportStatus() => _guard(_api.exportStatus);

  /// Stops the export; it then ends with [EngineFailureKind.cancelled].
  @override
  Future<void> cancelExport() => _guard(_api.cancelExport);

  @override
  void onPlaybackState(PlaybackStateMessage state) =>
      _playbackStates.add(state);

  @override
  void onVideoSize(VideoSizeMessage size) => _videoSizes.add(size);

  @override
  void onError(String code, String message) =>
      _failures.add(EngineFailure(EngineFailureKind.fromWire(code), message));

  @override
  void onExportProgress(int percent) =>
      _exportEvents.add(ExportProgress(percent));

  @override
  void onExportCompleted(ExportResultMessage result) => _exportEvents.add(
    ExportCompleted(result.uri, [
      for (final warning in result.warnings)
        if (warning.code == 'resolution_reduced')
          ResolutionReduced(warning.value ?? 0)
        else if (warning.code == 'hdr_to_sdr')
          const HdrToSdr(),
    ]),
  );

  @override
  void onExportFailed(String code, String message) => _exportEvents.add(
    ExportFailed(EngineFailure(EngineFailureKind.fromWire(code), message)),
  );

  void dispose() {
    EngineEventsApi.setUp(null);
    _exportEvents.close();
    _playbackStates.close();
    _videoSizes.close();
    _failures.close();
  }

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on PlatformException catch (e) {
      throw EngineFailure(EngineFailureKind.fromWire(e.code), e.message);
    }
  }
}
