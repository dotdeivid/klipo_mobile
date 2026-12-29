import '../export/domain/export_events.dart';
import 'engine_events.dart';
import 'engine_guard.dart';
import 'engine_ports.dart';
import 'generated/engine_api.g.dart';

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
    List<ClipMessage> clips, {
    required double pixelRatio,
    required int frameRate,
  }) => guardEngine(() => _api.estimateBitrates(clips, pixelRatio, frameRate));

  @override
  Future<void> startExport(
    List<ClipMessage> clips, {
    List<ClipMessage> audios = const [],
    List<OverlayMessage> overlays = const [],
    required List<ExportTargetMessage> targets,
  }) => guardEngine(() => _api.startExport(clips, audios, overlays, targets));

  @override
  Future<ExportStatusMessage?> exportStatus() => guardEngine(_api.exportStatus);

  @override
  Future<void> cancelExport() => guardEngine(_api.cancelExport);
}
