import 'dart:async';

import '../export/domain/export_events.dart';
import '../export/domain/export_failure.dart';
import 'export_warnings.dart';
import 'generated/engine_api.g.dart';

/// Receives what the native engine reports on its own and exposes it as
/// streams: the playback ones feed [PlaybackEngine], the export ones
/// [ExportEngine].
class EngineEvents implements EngineEventsApi {
  EngineEvents() {
    EngineEventsApi.setUp(this);
  }

  final _playbackStates = StreamController<PlaybackStateMessage>.broadcast();
  final _videoSizes = StreamController<VideoSizeMessage>.broadcast();
  final _failures = StreamController<EngineFailure>.broadcast();
  final _exportEvents = StreamController<ExportEvent>.broadcast();

  Stream<PlaybackStateMessage> get playbackStates => _playbackStates.stream;
  Stream<VideoSizeMessage> get videoSizes => _videoSizes.stream;
  Stream<EngineFailure> get failures => _failures.stream;
  Stream<ExportEvent> get exportEvents => _exportEvents.stream;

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
    ExportCompleted(result.uri, exportWarningsOf(result.warnings)),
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
}
