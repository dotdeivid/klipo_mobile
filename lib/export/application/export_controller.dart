import 'dart:async';
import 'dart:developer' as developer;
import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../editor/application/playback_controller.dart';
import '../../editor/application/playback_plan.dart';
import '../../editor/domain/overlay.dart';
import '../../editor/domain/project.dart';
import '../../engine/engine_failure.dart';
import '../../engine/engine_providers.dart';
import '../domain/export_resolution.dart' hide nativeShortSide;
import '../domain/export_resolution.dart' as export_size show nativeShortSide;
import 'overlay_renderer.dart';

sealed class ExportState {
  const ExportState();
}

class ExportIdle extends ExportState {
  const ExportIdle();
}

class ExportRunning extends ExportState {
  const ExportRunning(
    this.percent, {
    this.index = 0,
    this.total = 1,
    this.resolution = ExportResolution.original,
  });

  /// Progress of the current export.
  final int percent;

  /// Position of the current export in the batch, from 0.
  final int index;
  final int total;
  final ExportResolution resolution;
}

/// One failed export of a batch.
class ExportFailure {
  const ExportFailure(this.resolution, this.failure);

  final ExportResolution resolution;
  final EngineFailure failure;
}

/// The batch ended with at least one video saved.
class ExportDone extends ExportState {
  const ExportDone(
    this.warnings, {
    this.saved = const [],
    this.failed = const [],
    this.cancelled = false,
  });

  final List<ExportWarning> warnings;

  /// File names of the videos saved, in export order.
  final List<String> saved;
  final List<ExportFailure> failed;

  /// The user cancelled, so the remaining exports were skipped.
  final bool cancelled;
}

class ExportError extends ExportState {
  const ExportError(this.failure);

  final EngineFailure failure;
}

/// Runs the exports of one batch in a single native session (one output per
/// resolution, one after another) and brings the preview back when the last
/// ends.
class ExportController extends Notifier<ExportState> {
  // Batch in progress. Empty while idle or following an export started
  // before the app was reopened.
  var _queue = const <ExportResolution>[];
  var _fileNames = const <String>[];
  var _index = 0;
  var _cancelled = false;
  final _saved = <String>[];
  final _failed = <ExportFailure>[];
  final _warnings = <ExportWarning>[];

  @override
  ExportState build() {
    final subscription = ref
        .read(exportEngineProvider)
        .exportEvents
        .listen(_onEvent);
    ref.onDispose(subscription.cancel);
    return const ExportIdle();
  }

  /// Short side of the project's native output, or null when unknown.
  Future<int?> nativeShortSide(Project project) async {
    try {
      final probe = ref.read(mediaProbeProvider);
      final infos = <String, MediaInfoMessage>{};
      for (final uri in {for (final clip in project.clips) clip.sourceUri}) {
        infos[uri] = await probe.probe(uri);
      }
      return export_size.nativeShortSide(project, infos);
    } on Object catch (error) {
      developer.log('Cannot probe the native size', error: error);
      return null;
    }
  }

  /// Exports [project] once per entry of [resolutions], in the given order,
  /// in one native session. Returns once it is launched; follow [state].
  Future<void> start(
    Project project, {
    List<ExportResolution> resolutions = const [ExportResolution.original],
    DateTime? now,
  }) async {
    if (state is ExportRunning || resolutions.isEmpty) return;
    final stamp = _timestamp(now ?? DateTime.now());
    _queue = resolutions;
    _fileNames = [
      for (final resolution in resolutions)
        'Klipo_$stamp${resolution.fileSuffix}.mp4',
    ];
    _index = 0;
    _cancelled = false;
    _saved.clear();
    _failed.clear();
    _warnings.clear();
    state = ExportRunning(0, total: _queue.length, resolution: _queue.first);
    final List<OverlayMessage> overlays;
    try {
      overlays = await _overlayMessages(project);
    } on Object catch (error) {
      _reset();
      _end(
        ExportError(EngineFailure(EngineFailureKind.exportFailed, '$error')),
      );
      return;
    }
    // Contiguous pieces of one source, placed alike, are a single cut.
    final plan = PlaybackPlan.forExport(project);
    List<ClipMessage> messages(List<PlaybackItem> items) => [
      for (final item in items) item.toMessage(),
    ];
    try {
      await ref
          .read(exportEngineProvider)
          .startExport(
            messages(plan.items),
            audios: messages(plan.audioItems),
            canvasAspectWidth: project.canvas.aspectWidth,
            canvasAspectHeight: project.canvas.aspectHeight,
            overlays: overlays,
            targets: [
              for (var i = 0; i < _queue.length; i++)
                ExportTargetMessage(
                  targetShortSide: _queue[i].shortSide ?? 0,
                  fileName: _fileNames[i],
                ),
            ],
          );
    } on EngineFailure catch (failure) {
      // An export started before the app was reopened is still running:
      // show its progress instead of failing.
      if (failure.kind == EngineFailureKind.exportBusy &&
          await attachToRunning()) {
        return;
      }
      _reset();
      _end(ExportError(failure));
    }
  }

  /// Shows the export already running in the background (e.g. after the
  /// activity was recreated). Returns whether there is one.
  Future<bool> attachToRunning() async {
    if (state is ExportRunning) return true;
    final ExportStatusMessage? status;
    try {
      status = await ref.read(exportEngineProvider).exportStatus();
    } on Object catch (error) {
      developer.log('Cannot query the running export', error: error);
      return false;
    }
    if (status == null || status.targets.isEmpty) return false;
    _queue = [
      for (final target in status.targets)
        ExportResolution.values.firstWhere(
          (r) => (r.shortSide ?? 0) == target.targetShortSide,
          orElse: () => ExportResolution.original,
        ),
    ];
    _fileNames = [for (final target in status.targets) target.fileName];
    _index = status.index.clamp(0, _queue.length - 1);
    _cancelled = false;
    _failed.clear();
    _warnings.clear();
    // Outputs before the current one are assumed saved; the ones that failed
    // while the app was away are not known.
    _saved
      ..clear()
      ..addAll(_fileNames.take(_index));
    state = ExportRunning(
      status.percent,
      index: _index,
      total: _queue.length,
      resolution: _queue[_index],
    );
    return true;
  }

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
  Future<List<OverlayMessage>> _overlayMessages(Project project) async {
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
    final render = ref.read(overlayRendererProvider);
    final messages = <OverlayMessage>[];
    for (final overlay in visible) {
      final placement = overlay.placement;
      final String source;
      final double baseWidth;
      switch (overlay.content) {
        case ImageContent(:final sourceUri, :final baseWidthFraction):
          source = sourceUri;
          baseWidth = baseWidthFraction;
        case TextContent():
          source = await render(overlay, canvasPx);
          baseWidth = await pngWidth(source) / canvasPx.width;
      }
      messages.add(
        OverlayMessage(
          isImage: overlay.content is ImageContent,
          startUs: overlay.startUs,
          durationUs: overlay.durationUs,
          centerX: placement.centerX,
          centerY: placement.centerY,
          widthFraction: baseWidth * placement.scale,
          rotationDegrees: placement.rotationDegrees,
          source: source,
        ),
      );
    }
    return messages;
  }

  /// Cancels the running export and skips the rest of the batch.
  Future<void> cancel() {
    _cancelled = true;
    return ref.read(exportEngineProvider).cancelExport();
  }

  /// Back to idle once the result has been shown.
  void dismiss() {
    if (state is! ExportRunning) state = const ExportIdle();
  }

  void _onEvent(ExportEvent event) {
    final current = state;
    if (current is! ExportRunning) return;
    switch (event) {
      case ExportProgress(:final percent):
        state = ExportRunning(
          percent,
          index: current.index,
          total: current.total,
          resolution: current.resolution,
        );
      case ExportCompleted(:final warnings):
        if (_queue.isEmpty) {
          _end(ExportDone(warnings));
          return;
        }
        _saved.add(_fileNames[_index]);
        for (final warning in warnings) {
          if (!_warnings.contains(warning)) _warnings.add(warning);
        }
        _finishOne(null);
      case ExportFailed(:final failure):
        if (_queue.isEmpty) {
          _end(ExportError(failure));
          return;
        }
        _finishOne(failure);
    }
  }

  /// Records how the current export ended ([failure] null means saved) and
  /// moves to the next one, which the native session starts by itself, or
  /// ends the batch.
  void _finishOne(EngineFailure? failure) {
    if (failure != null) {
      _failed.add(ExportFailure(_queue[_index], failure));
      if (failure.kind == EngineFailureKind.cancelled) _cancelled = true;
    }
    if (!_cancelled && _index + 1 < _queue.length) {
      _index++;
      state = ExportRunning(
        0,
        index: _index,
        total: _queue.length,
        resolution: _queue[_index],
      );
      return;
    }
    final result = _saved.isEmpty
        ? ExportError(
            _cancelled
                ? const EngineFailure(EngineFailureKind.cancelled)
                : _failed.last.failure,
          )
        : ExportDone(
            List.of(_warnings),
            saved: List.of(_saved),
            failed: [
              for (final f in _failed)
                if (f.failure.kind != EngineFailureKind.cancelled) f,
            ],
            cancelled: _cancelled,
          );
    _reset();
    _end(result);
  }

  void _reset() {
    _queue = const [];
    _fileNames = const [];
    _index = 0;
  }

  void _end(ExportState result) {
    state = result;
    if (ref.read(playbackProvider.exists)) {
      ref.read(playbackProvider.notifier).reload();
    }
  }
}

final exportProvider = NotifierProvider<ExportController, ExportState>(
  ExportController.new,
);
