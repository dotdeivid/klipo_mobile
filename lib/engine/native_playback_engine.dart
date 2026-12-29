import '../export/domain/export_failure.dart';
import 'engine_events.dart';
import 'engine_guard.dart';
import 'engine_ports.dart';
import 'generated/engine_api.g.dart';

/// [PlaybackEngine] backed by the native preview player.
class NativePlaybackEngine implements PlaybackEngine {
  NativePlaybackEngine(this._events, [EngineApi? api])
    : _api = api ?? EngineApi();

  final EngineEvents _events;
  final EngineApi _api;

  @override
  Stream<PlaybackStateMessage> get playbackStates => _events.playbackStates;
  @override
  Stream<VideoSizeMessage> get videoSizes => _events.videoSizes;
  @override
  Stream<EngineFailure> get failures => _events.failures;

  @override
  Future<int> createPreview() => guardEngine(_api.createPreview);

  @override
  Future<void> setClips(
    List<ClipMessage> clips, {
    List<ClipMessage> audios = const [],
    int clipIndex = 0,
    int positionInClipUs = 0,
    required double canvasAspectRatio,
  }) => guardEngine(
    () => _api.setClips(
      clips,
      audios,
      clipIndex,
      positionInClipUs,
      canvasAspectRatio,
    ),
  );

  @override
  Future<void> play() => guardEngine(_api.play);

  @override
  Future<void> pause() => guardEngine(_api.pause);

  @override
  Future<void> seekTo(int clipIndex, int positionInClipUs) =>
      guardEngine(() => _api.seekTo(clipIndex, positionInClipUs));

  @override
  Future<void> setScrubbing(bool enabled) =>
      guardEngine(() => _api.setScrubbing(enabled));

  @override
  Future<void> setVolumes(
    List<double> volumes, {
    List<double> audioVolumes = const [],
    required bool muted,
  }) => guardEngine(() => _api.setVolumes(volumes, audioVolumes, muted));

  @override
  Future<void> setFilters(List<String?> lutAssets) =>
      guardEngine(() => _api.setFilters(lutAssets));

  @override
  Future<void> setAdjusts(List<AdjustMessage> adjusts) =>
      guardEngine(() => _api.setAdjusts(adjusts));

  @override
  Future<void> setFades(List<int> fadeInsUs, List<int> fadeOutsUs) =>
      guardEngine(() => _api.setFades(fadeInsUs, fadeOutsUs));

  @override
  Future<void> setTransitionSpans(
    List<int> zoomInsUs,
    List<int> zoomOutsUs,
    List<int> blurInsUs,
    List<int> blurOutsUs,
  ) => guardEngine(
    () => _api.setTransitionSpans(zoomInsUs, zoomOutsUs, blurInsUs, blurOutsUs),
  );

  @override
  Future<void> disposePreview() => guardEngine(_api.disposePreview);
}
