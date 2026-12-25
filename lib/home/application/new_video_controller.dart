import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../editor/domain/clip.dart';
import '../../editor/domain/project.dart';
import '../../engine/engine_failure.dart';
import '../../engine/video_engine.dart';

/// Creates a project from a video picked by the user.
class NewVideoController extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  /// Returns the new project and whether its video has sound, or null when
  /// the user cancels or it fails (the failure is then exposed in the state).
  Future<({Project project, bool hasAudio})?> create() async {
    state = const AsyncLoading();
    final engine = ref.read(videoEngineProvider);
    try {
      final uri = await engine.pickVideo();
      if (uri == null) {
        state = const AsyncData(null);
        return null;
      }
      final info = await engine.probe(uri);
      state = const AsyncData(null);
      final project = Project([
        Clip.full(
          id: newClipId(),
          sourceUri: info.uri,
          sourceDurationUs: info.durationUs,
        ),
      ]);
      return (project: project, hasAudio: info.hasAudio);
    } on EngineFailure catch (failure, stackTrace) {
      state = AsyncError(failure, stackTrace);
      return null;
    }
  }
}

final newVideoProvider = NotifierProvider<NewVideoController, AsyncValue<void>>(
  NewVideoController.new,
);
