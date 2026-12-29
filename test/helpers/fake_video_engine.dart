import 'package:klipo_mobile/editor/domain/media_time.dart';

import 'dart:async';
import 'dart:typed_data';

import 'package:klipo_mobile/editor/application/playback_item.dart';
import 'package:klipo_mobile/export/domain/export_failure.dart';
import 'package:klipo_mobile/engine/engine_ports.dart';
import 'package:klipo_mobile/export/domain/export_events.dart';

/// [ExportEngine] and [MediaProbe] whose export is driven by the test through
/// [emit].
class FakeVideoEngine implements ExportEngine, MediaProbe {
  final exportRequests =
      <
        ({
          List<VisualPlaybackItem> clips,
          List<AudioPlaybackItem> audios,
          List<ExportOverlay> overlays,
          List<ExportTarget> targets,
        })
      >[];
  final _events = StreamController<ExportEvent>.broadcast(sync: true);

  /// What [probe] returns per URI; anything else is a 1920x1080 video.
  final probes = <String, MediaInfo>{};

  @override
  Future<MediaInfo> probe(String uri) async =>
      probes[uri] ??
      MediaInfo(
        uri: uri,
        durationUs: const SourceUs(10000000),
        width: 1920,
        height: 1080,
        rotationDegrees: 0,
        hasAudio: true,
        isImage: false,
      );

  @override
  Future<AudioSourceInfo> probeAudio(String uri) => throw UnimplementedError();

  @override
  Future<Uint8List> audioLevels(String uri, {required int stepUs}) =>
      throw UnimplementedError();

  @override
  Future<List<int>> estimateBitrates(
    List<VisualPlaybackItem> clips, {
    required double pixelRatio,
    required int frameRate,
  }) async => const [1000000, 2000000, 3000000];

  /// When set, [startExport] fails with it.
  EngineFailure? startFailure;

  @override
  Stream<ExportEvent> get exportEvents => _events.stream;

  @override
  Future<void> startExport(
    List<VisualPlaybackItem> clips, {
    List<AudioPlaybackItem> audios = const [],
    List<ExportOverlay> overlays = const [],
    required List<ExportTarget> targets,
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
  ExportStatus? status;

  @override
  Future<ExportStatus?> exportStatus() async => status;

  @override
  Future<void> cancelExport() async =>
      emit(ExportFailed(const EngineFailure(EngineFailureKind.cancelled)));

  void emit(ExportEvent event) => _events.add(event);
}
