import 'dart:async';
import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../editor/application/playback_controller.dart';
import '../../editor/application/playback_plan.dart';
import '../../editor/domain/overlay.dart';
import '../../editor/domain/project.dart';
import '../../engine/engine_failure.dart';
import '../../engine/engine_providers.dart';
import 'overlay_renderer.dart';

sealed class ExportState {
  const ExportState();
}

class ExportIdle extends ExportState {
  const ExportIdle();
}

class ExportRunning extends ExportState {
  const ExportRunning(this.percent);

  final int percent;
}

class ExportDone extends ExportState {
  const ExportDone(this.warnings);

  final List<ExportWarning> warnings;
}

class ExportError extends ExportState {
  const ExportError(this.failure);

  final EngineFailure failure;
}

/// Runs one export at a time and brings the preview back when it ends.
class ExportController extends Notifier<ExportState> {
  @override
  ExportState build() {
    final subscription = ref
        .read(exportEngineProvider)
        .exportEvents
        .listen(_onEvent);
    ref.onDispose(subscription.cancel);
    return const ExportIdle();
  }

  Future<void> start(Project project) async {
    if (state is ExportRunning) return;
    state = const ExportRunning(0);
    final List<OverlayMessage> overlays;
    try {
      overlays = await _overlayMessages(project);
    } on Object catch (error) {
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
          );
    } on EngineFailure catch (failure) {
      // An export started before the app was reopened is still running:
      // show its progress instead of failing.
      if (failure.kind == EngineFailureKind.exportBusy) return;
      _end(ExportError(failure));
    }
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

  Future<void> cancel() => ref.read(exportEngineProvider).cancelExport();

  /// Back to idle once the result has been shown.
  void dismiss() {
    if (state is! ExportRunning) state = const ExportIdle();
  }

  void _onEvent(ExportEvent event) {
    if (state is! ExportRunning) return;
    switch (event) {
      case ExportProgress(:final percent):
        state = ExportRunning(percent);
      case ExportCompleted(:final warnings):
        _end(ExportDone(warnings));
      case ExportFailed(:final failure):
        _end(ExportError(failure));
    }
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
