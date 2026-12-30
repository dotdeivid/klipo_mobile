// The private fields cannot be named initializing formals.
// ignore_for_file: prefer_initializing_formals

import 'dart:developer' as developer;
import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/cache/cache_scope.dart';
import '../../core/features/contracts/feature_contracts.dart';
import '../../core/features/contracts/overlay_export.dart';
import '../../editor/application/playback_plan.dart';
import '../../editor/application/thumbnail_loader.dart';
import '../../editor/domain/audio_edits.dart';
import '../../editor/domain/clip.dart';
import '../../editor/domain/project.dart';
import '../../engine/engine_providers.dart';
import '../domain/export_options.dart';
import '../domain/export_resolution.dart' hide nativeShortSide;
import '../domain/export_resolution.dart' as export_size show nativeShortSide;
import 'core_overlay_exporters.dart';
import 'overlay_renderer.dart';

/// Every exporter: the core's texts and pictures plus the ones the enabled
/// features add.
final overlayExportersProvider = Provider<OverlayExporters>(
  (ref) => OverlayExporters([
    TextOverlayExporter(ref.watch(overlayRendererProvider)),
    ImageOverlayExporter((uri, minShortEdgePx) {
      final loader = ref.read(thumbnailLoaderProvider);
      return loader
          .load(
            uri: uri,
            timeUs: 0,
            minShortEdgePx: minShortEdgePx,
            exact: false,
          )
          .bytes;
    }),
    ...ref.watch(featureOverlayExportersProvider).exporters,
  ]),
);

final exportRequestBuilderProvider = Provider<ExportRequestBuilder>(
  (ref) => ExportRequestBuilder(
    probe: ref.watch(mediaProbeProvider),
    engine: ref.watch(exportEngineProvider),
    exporters: ref.watch(overlayExportersProvider),
  ),
);

/// Everything the engine needs to start an export, worked out from a project.
class ExportRequest {
  const ExportRequest({
    required this.clips,
    required this.audios,
    required this.overlays,
    required this.targets,
  });

  final List<VisualPlaybackItem> clips;
  final List<AudioPlaybackItem> audios;
  final List<ExportOverlay> overlays;
  final List<ExportTarget> targets;
}

/// Builds the engine's export request: probes the sources, rasterises the
/// overlay texts and sizes each output.
class ExportRequestBuilder {
  const ExportRequestBuilder({
    required MediaProbe probe,
    required ExportEngine engine,
    required OverlayExporters exporters,
  }) : _probe = probe,
       _engine = engine,
       _exporters = exporters;

  final MediaProbe _probe;
  final ExportEngine _engine;
  final OverlayExporters _exporters;

  /// Short side of the project's native output, or null when unknown.
  Future<int?> nativeShortSide(Project project) async {
    try {
      final infos = await probeAll({
        for (final clip in project.clips) clip.sourceUri,
      });
      return export_size.nativeShortSide(project, infos);
    } on Object catch (error) {
      developer.log('Cannot probe the native size', error: error);
      return null;
    }
  }

  /// Estimated bitrate (bps) of the low, recommended and high levels for
  /// exporting [project] at [resolution] and [frameRate], from the engine's
  /// own bitrate rule; null when it cannot be worked out.
  Future<List<int>?> estimateBitrates(
    Project project,
    ExportResolution resolution,
    int frameRate,
  ) async {
    try {
      final plan = PlaybackPlan.forExport(project);
      final clips = plan.items;
      if (clips.isEmpty) return null;
      final infos = await probeAll([for (final clip in clips) clip.sourceUri]);
      final output = exportOutputFor(
        clips: clips,
        infos: infos,
        canvasAspectWidth: project.canvas.aspectWidth,
        canvasAspectHeight: project.canvas.aspectHeight,
        targetShortSide: resolution.shortSide,
      );
      return await _engine.estimateBitrates(
        clips,
        pixelRatio: output.pixelRatio,
        frameRate: frameRate,
      );
    } on Object catch (error) {
      developer.log('Cannot estimate the bitrates', error: error);
      return null;
    }
  }

  /// Probe of each of [uris].
  Future<Map<String, MediaInfo>> probeAll(Iterable<String> uris) async {
    return {for (final uri in uris.toSet()) uri: await _probe.probe(uri)};
  }

  /// Output file names, one per resolution, sharing the timestamp of [now].
  static List<String> fileNames(
    List<ExportResolution> resolutions,
    DateTime now,
  ) {
    final stamp = _timestamp(now);
    return [
      for (final resolution in resolutions)
        'Klipo_$stamp${resolution.fileSuffix}.mp4',
    ];
  }

  /// The request for [project]: one target per entry of [resolutions], named
  /// by [fileNames]. Throws what the probe or the overlay rendering throws.
  Future<ExportRequest> build(
    Project project,
    List<ExportResolution> resolutions,
    List<String> fileNames, [
    ExportOptions options = const ExportOptions(),
  ]) async {
    final overlays = await _exportOverlays(project);
    // Contiguous pieces of one source, placed alike, are a single cut.
    final plan = PlaybackPlan.forExport(project);
    final clips = plan.items;
    final infos = await probeAll([for (final clip in clips) clip.sourceUri]);
    return ExportRequest(
      clips: clips,
      audios: plan.audioItems,
      overlays: overlays,
      targets: [
        for (var i = 0; i < resolutions.length; i++)
          _target(
            resolutions[i],
            fileNames[i],
            exportOutputFor(
              clips: clips,
              infos: infos,
              canvasAspectWidth: project.canvas.aspectWidth,
              canvasAspectHeight: project.canvas.aspectHeight,
              targetShortSide: resolutions[i].shortSide,
            ),
            options,
          ),
      ],
    );
  }

  /// Output file name of an exported audio, stamped with [now].
  static String audioFileName(DateTime now) =>
      'Klipo_audio_${_timestamp(now)}.m4a';

  /// The request that saves only [audio], from the start of its own sound,
  /// named [fileName]: no video, no overlays, no frame. The project's plan is
  /// not used: it cuts the audios where the video ends.
  ExportRequest buildAudio(AudioClip audio, String fileName) {
    final item = AudioPlaybackItem.fromClip(
      // Sound starts at 0 of the file, with no silence before it.
      audioFromZero(audio).copyWith(timelineStartUs: TimelineUs.zero),
    );
    return ExportRequest(
      clips: const [],
      audios: [item],
      overlays: const [],
      targets: [
        ExportTarget(
          resolution: ExportResolution.original,
          fileName: fileName,
          outputWidth: 0,
          outputHeight: 0,
          pixelRatio: 1,
          options: const ExportOptions(),
          audioOnly: true,
        ),
      ],
    );
  }

  static ExportTarget _target(
    ExportResolution resolution,
    String fileName,
    ExportOutput output,
    ExportOptions options,
  ) => ExportTarget(
    resolution: resolution,
    fileName: fileName,
    outputWidth: output.width,
    outputHeight: output.height,
    pixelRatio: output.pixelRatio,
    options: options,
  );

  static String _timestamp(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year.toString().padLeft(4, '0')}${two(t.month)}${two(t.day)}'
        '_${two(t.hour)}${two(t.minute)}${two(t.second)}';
  }

  /// Short side, in pixels, of the canvas texts are rendered on. The engine
  /// scales the result to the real output size.
  static const overlayReferenceShortSidePx = 1080.0;

  /// The overlays that appear in the video, ready for the engine: texts are
  /// rendered to PNG files first. Anything starting after the video's end is
  /// left out.
  Future<List<ExportOverlay>> _exportOverlays(Project project) async {
    final visible = [
      for (final overlay in project.overlaysInDrawOrder)
        if (overlay.startUs < project.durationUs) overlay,
    ];
    if (visible.isEmpty) return const [];
    final aspect = project.canvasAspectRatio;
    final canvasPx = aspect >= 1
        ? Size(
            overlayReferenceShortSidePx * aspect,
            overlayReferenceShortSidePx,
          )
        : Size(
            overlayReferenceShortSidePx,
            overlayReferenceShortSidePx / aspect,
          );
    // Layouts and PNG widths live for this pass only.
    final caches = CacheScope();
    final drawn = <ExportOverlay>[];
    try {
      for (final overlay in visible) {
        // Content nobody exports (a feature that is off) is kept in the
        // project, not drawn.
        final export = await _exporters
            .of(overlay.content)
            ?.export(
              overlay: overlay,
              canvasPx: canvasPx,
              audios: project.audios,
              caches: caches,
            );
        // Content with nothing to show in its range is left out.
        if (export == null) continue;
        drawn.add(ExportOverlay(overlay, export));
      }
    } finally {
      caches.dispose();
    }
    return drawn;
  }
}
