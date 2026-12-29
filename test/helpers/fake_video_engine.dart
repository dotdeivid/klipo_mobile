import 'dart:async';
import 'dart:typed_data';

import 'package:klipo_mobile/export/domain/export_failure.dart';
import 'package:klipo_mobile/engine/engine_ports.dart';
import 'package:klipo_mobile/export/domain/export_events.dart';

/// [ExportEngine] and [MediaProbe] whose export is driven by the test through
/// [emit].
class FakeVideoEngine implements ExportEngine, MediaProbe {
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

  @override
  Future<AudioSourceMessage> probeAudio(String uri) =>
      throw UnimplementedError();

  @override
  Future<Uint8List> audioLevels(String uri, {required int stepUs}) =>
      throw UnimplementedError();

  @override
  Future<List<int>> estimateBitrates(
    List<ClipMessage> clips, {
    required double pixelRatio,
    required int frameRate,
  }) async => const [1000000, 2000000, 3000000];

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
