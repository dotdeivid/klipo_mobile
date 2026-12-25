import 'dart:async';

import 'package:klipo_mobile/export/domain/export_failure.dart';
import 'package:klipo_mobile/engine/engine_ports.dart'
    show MediaInfoMessage, OverlayMessage;
import 'package:klipo_mobile/engine/video_engine.dart';
import 'package:klipo_mobile/export/domain/export_events.dart';

/// [VideoEngine] whose export is driven by the test through [emit].
class FakeVideoEngine extends VideoEngine {
  final exportRequests =
      <
        ({
          List<ClipMessage> clips,
          List<ClipMessage> audios,
          List<OverlayMessage> overlays,
          List<ExportTargetMessage> targets,
        })
      >[];
  final _events = StreamController<ExportEvent>.broadcast(sync: true);

  /// What [probe] returns per URI; anything else is a 1920x1080 video.
  final probes = <String, MediaInfoMessage>{};

  @override
  Future<MediaInfoMessage> probe(String uri) async =>
      probes[uri] ??
      MediaInfoMessage(
        uri: uri,
        durationUs: 10000000,
        width: 1920,
        height: 1080,
        rotationDegrees: 0,
        hasAudio: true,
        isImage: false,
      );

  /// When set, [startExport] fails with it.
  EngineFailure? startFailure;

  @override
  Stream<ExportEvent> get exportEvents => _events.stream;

  @override
  Future<void> startExport(
    List<ClipMessage> clips, {
    List<ClipMessage> audios = const [],
    List<OverlayMessage> overlays = const [],
    required List<ExportTargetMessage> targets,
  }) async {
    exportRequests.add((
      clips: clips,
      audios: audios,
      overlays: overlays,
      targets: targets,
    ));
    if (startFailure case final failure?) throw failure;
  }

  /// What [exportStatus] returns.
  ExportStatusMessage? status;

  @override
  Future<ExportStatusMessage?> exportStatus() async => status;

  @override
  Future<void> cancelExport() async =>
      emit(ExportFailed(const EngineFailure(EngineFailureKind.cancelled)));

  void emit(ExportEvent event) => _events.add(event);
}
