import 'dart:async';

import 'package:klipo_mobile/engine/engine_failure.dart';
import 'package:klipo_mobile/engine/video_engine.dart';

/// [VideoEngine] whose export is driven by the test through [emit].
class FakeVideoEngine extends VideoEngine {
  final exportRequests = <List<ClipMessage>>[];
  final _events = StreamController<ExportEvent>.broadcast(sync: true);

  /// When set, [startExport] fails with it.
  EngineFailure? startFailure;

  @override
  Stream<ExportEvent> get exportEvents => _events.stream;

  @override
  Future<void> startExport(List<ClipMessage> clips) async {
    exportRequests.add(clips);
    if (startFailure case final failure?) throw failure;
  }

  @override
  Future<void> cancelExport() async =>
      emit(ExportFailed(const EngineFailure(EngineFailureKind.cancelled)));

  void emit(ExportEvent event) => _events.add(event);
}
