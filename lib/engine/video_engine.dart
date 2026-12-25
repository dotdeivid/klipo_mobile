import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'engine_failure.dart';
import 'generated/engine_api.g.dart';

export 'generated/engine_api.g.dart'
    show ClipMessage, MediaInfoMessage, PlaybackStateMessage, VideoSizeMessage;

/// Something the export had to change to succeed on this device.
sealed class ExportWarning {
  const ExportWarning();
}

class ResolutionReduced extends ExportWarning {
  const ResolutionReduced(this.outputHeight);

  final int outputHeight;
}

class HdrToSdr extends ExportWarning {
  const HdrToSdr();
}

sealed class ExportEvent {
  const ExportEvent();
}

class ExportProgress extends ExportEvent {
  const ExportProgress(this.percent);

  final int percent;
}

class ExportCompleted extends ExportEvent {
  const ExportCompleted(this.uri, this.warnings);

  /// content:// URI of the video saved in the gallery.
  final String uri;
  final List<ExportWarning> warnings;
}

class ExportFailed extends ExportEvent {
  const ExportFailed(this.failure);

  final EngineFailure failure;
}

/// Dart client of the native video engine.
///
/// Wraps the Pigeon APIs, turns platform errors into [EngineFailure] and
/// exposes native events as streams.
class VideoEngine implements EngineEventsApi {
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

  Stream<PlaybackStateMessage> get playbackStates => _playbackStates.stream;
  Stream<VideoSizeMessage> get videoSizes => _videoSizes.stream;
  Stream<EngineFailure> get failures => _failures.stream;
  Stream<ExportEvent> get exportEvents => _exportEvents.stream;

  /// Opens the system picker. Returns null when the user cancels.
  Future<String?> pickVideo() => _guard(_picker.pickVideo);

  /// Opens the system picker for several videos. Empty when cancelled.
  Future<List<String>> pickVideos() => _guard(_picker.pickVideos);

  Future<MediaInfoMessage> probe(String uri) => _guard(() => _api.probe(uri));

  /// Creates the preview player and returns its texture id.
  Future<int> createPreview() => _guard(_api.createPreview);

  Future<void> setClips(
    List<ClipMessage> clips, {
    int clipIndex = 0,
    int positionInClipUs = 0,
  }) => _guard(() => _api.setClips(clips, clipIndex, positionInClipUs));

  Future<void> play() => _guard(_api.play);

  Future<void> pause() => _guard(_api.pause);

  Future<void> seekTo(int clipIndex, int positionInClipUs) =>
      _guard(() => _api.seekTo(clipIndex, positionInClipUs));

  Future<void> setScrubbing(bool enabled) =>
      _guard(() => _api.setScrubbing(enabled));

  /// JPEG bytes of a frame. Fails with [EngineFailureKind.cancelled] after
  /// [cancelThumbnail].
  Future<Uint8List> thumbnail({
    required int requestId,
    required String uri,
    required int timeUs,
    required int minShortEdgePx,
    required bool exact,
  }) => _guard(
    () => _api.thumbnail(requestId, uri, timeUs, minShortEdgePx, exact),
  );

  Future<void> cancelThumbnail(int requestId) =>
      _guard(() => _api.cancelThumbnail(requestId));

  Future<void> disposePreview() => _guard(_api.disposePreview);

  /// Private directory where projects are saved.
  Future<String> projectsDirectory() => _guard(_api.projectsDirectory);

  /// Starts exporting [clips] to the gallery; follow it in [exportEvents].
  /// The video is fitted in a black frame of [canvasAspectWidth] by
  /// [canvasAspectHeight]; both 0 keep its shape. Frees the preview decoders:
  /// reload the preview when it ends.
  Future<void> startExport(
    List<ClipMessage> clips, {
    int canvasAspectWidth = 0,
    int canvasAspectHeight = 0,
  }) => _guard(
    () => _api.startExport(clips, canvasAspectWidth, canvasAspectHeight),
  );

  /// Stops the export; it then ends with [EngineFailureKind.cancelled].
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

final videoEngineProvider = Provider<VideoEngine>((ref) {
  final engine = VideoEngine();
  ref.onDispose(engine.dispose);
  return engine;
});
