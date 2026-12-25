import 'dart:async';

import 'package:klipo_mobile/engine/engine_failure.dart';
import 'package:klipo_mobile/engine/engine_ports.dart' show OverlayMessage;
import 'package:klipo_mobile/engine/video_engine.dart';

/// [VideoEngine] whose export is driven by the test through [emit].
class FakeVideoEngine extends VideoEngine {
  final exportRequests =
      <
        ({
          List<ClipMessage> clips,
          List<ClipMessage> audios,
          int aspectWidth,
          int aspectHeight,
          List<OverlayMessage> overlays,
          int targetShortSide,
          String fileName,
        })
      >[];
  final _events = StreamController<ExportEvent>.broadcast(sync: true);

  /// When set, [startExport] fails with it.
  EngineFailure? startFailure;

  @override
  Stream<ExportEvent> get exportEvents => _events.stream;

  @override
  Future<void> startExport(
    List<ClipMessage> clips, {
    List<ClipMessage> audios = const [],
    int canvasAspectWidth = 0,
    int canvasAspectHeight = 0,
    List<OverlayMessage> overlays = const [],
    int targetShortSide = 0,
    String fileName = '',
  }) async {
    exportRequests.add((
      clips: clips,
      audios: audios,
      aspectWidth: canvasAspectWidth,
      aspectHeight: canvasAspectHeight,
      overlays: overlays,
      targetShortSide: targetShortSide,
      fileName: fileName,
    ));
    if (startFailure case final failure?) throw failure;
  }

  @override
  Future<void> cancelExport() async =>
      emit(ExportFailed(const EngineFailure(EngineFailureKind.cancelled)));

  void emit(ExportEvent event) => _events.add(event);
}
