import '../editor/application/playback_item.dart';
import '../editor/domain/media_time.dart';
import '../export/domain/export_failure.dart';
import 'engine_events.dart';
import 'engine_guard.dart';
import 'engine_ports.dart';
import 'generated/engine_api.g.dart';
import 'message_mapper.dart';

/// [PlaybackEngine] backed by the native preview player.
class NativePlaybackEngine implements PlaybackEngine {
  NativePlaybackEngine(this._events, [EngineApi? api])
    : _api = api ?? EngineApi();

  final EngineEvents _events;
  final EngineApi _api;

  @override
  Stream<EnginePlaybackState> get playbackStates => _events.playbackStates;
  @override
  Stream<EngineVideoSize> get videoSizes => _events.videoSizes;
  @override
  Stream<EngineFailure> get failures => _events.failures;

  @override
  Future<int> createPreview() => guardEngine(_api.createPreview);

  @override
  Future<void> setClips(
    List<VisualPlaybackItem> clips, {
    List<AudioPlaybackItem> audios = const [],
    int clipIndex = 0,
    TimelineUs positionInClip = TimelineUs.zero,
    required double canvasAspectRatio,
  }) => guardEngine(
    () => _api.setClips(
      [for (final item in clips) clipMessageOf(item)],
      [for (final item in audios) clipMessageOf(item)],
      clipIndex,
      positionInClip.us,
      canvasAspectRatio,
    ),
  );

  @override
  Future<void> play() => guardEngine(_api.play);

  @override
  Future<void> pause() => guardEngine(_api.pause);

  @override
  Future<void> seekTo(int clipIndex, TimelineUs positionInClip) =>
      guardEngine(() => _api.seekTo(clipIndex, positionInClip.us));

  @override
  Future<void> setScrubbing(bool enabled) =>
      guardEngine(() => _api.setScrubbing(enabled));

  @override
  Future<void> setLiveParams(
    List<VisualPlaybackItem> clips, {
    List<AudioPlaybackItem> audios = const [],
    required bool muted,
  }) => guardEngine(
    () => _api.setLiveParams(
      [for (final item in clips) clipLiveMessageOf(item)],
      [for (final item in audios) clipLiveMessageOf(item)],
      muted,
    ),
  );

  @override
  Future<void> disposePreview() => guardEngine(_api.disposePreview);
}
