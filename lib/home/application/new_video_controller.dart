import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../editor/application/video_import.dart';
import '../../editor/domain/canvas_format.dart';
import '../../editor/domain/project.dart';
import '../../export/domain/export_failure.dart';

/// Creates a project from a video picked by the user.
class NewVideoController extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  /// Returns the new project and whether its video has sound, or null when
  /// the user cancels or it fails (the failure is then exposed in the state).
  Future<({Project project, bool hasAudio})?> create(
    CanvasFormat canvas,
  ) async {
    state = const AsyncLoading();
    try {
      final imported = await ref.read(videoImporterProvider).pickOne();
      state = const AsyncData(null);
      if (imported == null) return null;
      return (
        project: Project(imported.clips, canvas),
        hasAudio: imported.allHaveAudio,
      );
    } on EngineFailure catch (failure, stackTrace) {
      state = AsyncError(failure, stackTrace);
      return null;
    } on Object catch (error, stackTrace) {
      // Shown as a generic failure instead of loading forever.
      state = AsyncError(
        EngineFailure(EngineFailureKind.unknown, '$error'),
        stackTrace,
      );
      return null;
    }
  }
}

final newVideoProvider = NotifierProvider<NewVideoController, AsyncValue<void>>(
  NewVideoController.new,
);
