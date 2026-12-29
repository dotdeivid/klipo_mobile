import '../editor/application/playback_item.dart';
import '../export/domain/export_events.dart';
import 'engine_events.dart';
import 'engine_guard.dart';
import 'engine_ports.dart';
import 'generated/engine_api.g.dart';
import 'message_mapper.dart';

/// [ExportEngine] backed by the native export service.
class NativeExportEngine implements ExportEngine {
  NativeExportEngine(this._events, [EngineApi? api])
    : _api = api ?? EngineApi();

  final EngineEvents _events;
  final EngineApi _api;

  @override
  Stream<ExportEvent> get exportEvents => _events.exportEvents;

  @override
  Future<List<int>> estimateBitrates(
    List<VisualPlaybackItem> clips, {
    required double pixelRatio,
    required int frameRate,
  }) => guardEngine(
    () => _api.estimateBitrates(
      [for (final item in clips) clipMessageOf(item)],
      pixelRatio,
      frameRate,
    ),
  );

  @override
  Future<void> startExport(
    List<VisualPlaybackItem> clips, {
    List<AudioPlaybackItem> audios = const [],
    List<ExportOverlay> overlays = const [],
    required List<ExportTarget> targets,
  }) => guardEngine(
    () => _api.startExport(
      [for (final item in clips) clipMessageOf(item)],
      [for (final item in audios) clipMessageOf(item)],
      [for (final o in overlays) overlayMessageOf(o.overlay, o.export)],
      [for (final target in targets) exportTargetMessageOf(target)],
    ),
  );

  @override
  Future<ExportStatus?> exportStatus() => guardEngine(() async {
    final status = await _api.exportStatus();
    return status == null ? null : exportStatusOf(status);
  });

  @override
  Future<void> cancelExport() => guardEngine(_api.cancelExport);
}
