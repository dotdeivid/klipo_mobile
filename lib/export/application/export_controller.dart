import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../editor/application/playback_controller.dart';
import '../../editor/application/playback_plan.dart';
import '../../editor/domain/project.dart';
import '../../engine/engine_failure.dart';
import '../../engine/engine_providers.dart';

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
          );
    } on EngineFailure catch (failure) {
      // An export started before the app was reopened is still running:
      // show its progress instead of failing.
      if (failure.kind == EngineFailureKind.exportBusy) return;
      _end(ExportError(failure));
    }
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
