import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/editor_controller.dart';
import 'package:klipo_mobile/editor/application/playback_controller.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/editor/domain/project_edits.dart';
import 'package:klipo_mobile/engine/engine_providers.dart';
import 'package:klipo_mobile/export/domain/export_failure.dart';

import '../../helpers/clip_faker.dart';

/// Counts the calls the preview makes; every call succeeds.
class _FakeEngine implements PlaybackEngine {
  int loads = 0;
  int fades = 0;

  @override
  Stream<PlaybackStateMessage> get playbackStates => const Stream.empty();
  @override
  Stream<VideoSizeMessage> get videoSizes => const Stream.empty();
  @override
  Stream<EngineFailure> get failures => const Stream.empty();
  @override
  Future<int> createPreview() async => 1;
  @override
  Future<void> setClips(
    List<ClipMessage> clips, {
    List<ClipMessage> audios = const [],
    int clipIndex = 0,
    int positionInClipUs = 0,
    required double canvasAspectRatio,
  }) async => loads++;
  @override
  Future<void> setFades(List<int> fadeInsUs, List<int> fadeOutsUs) async =>
      fades++;
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seekTo(int clipIndex, int positionInClipUs) async {}
  @override
  Future<void> setScrubbing(bool enabled) async {}
  @override
  Future<void> setVolumes(
    List<double> volumes, {
    List<double> audioVolumes = const [],
    required bool muted,
  }) async {}
  @override
  Future<void> setFilters(List<String?> lutAssets) async {}
  @override
  Future<void> setAdjusts(List<AdjustMessage> adjusts) async {}
  @override
  Future<void> setTransitionSpans(
    List<int> zoomInsUs,
    List<int> zoomOutsUs,
    List<int> blurInsUs,
    List<int> blurOutsUs,
  ) async {}
  @override
  Future<void> disposePreview() async {}
}

void main() {
  testWidgets('previewProject pushes live changes, throttles reloads', (
    tester,
  ) async {
    {
      final engine = _FakeEngine();
      final container = ProviderContainer(
        overrides: [playbackEngineProvider.overrideWithValue(engine)],
      );
      addTearDown(container.dispose);
      container
          .read(editorProvider.notifier)
          .open(Project([fakeClip(id: 'a'), fakeClip(id: 'b')]));
      container.listen(playbackProvider, (_, _) {});
      container.listen(playbackPositionProvider, (_, _) {});
      final controller = container.read(playbackProvider.notifier);
      await tester.pump();
      final project = container.read(editorProvider).project;
      final initialLoads = engine.loads;

      // Live-only change: setter called, no reload.
      controller.previewProject(project.setFades('a', fadeInUs: 500000));
      await tester.pump();
      expect(engine.fades, 1);
      expect(engine.loads, initialLoads);

      // Timing changes: the first reloads at once, the rest wait; latest wins.
      // Each draft keeps the frame that was under the playhead (3 s into
      // 'a'), not the position the previous draft moved it to.
      final position = container.read(playbackPositionProvider.notifier);
      position.set(3000000);
      controller.previewProject(project.setSpeed('a', 2));
      controller.previewProject(project.setSpeed('a', 4));
      controller.previewProject(project.setSpeed('a', 0.5));
      await tester.pump();
      expect(engine.loads, initialLoads + 1);
      expect(container.read(playbackPositionProvider), 1500000);
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        engine.loads,
        initialLoads + 2,
        reason: 'one reload, latest draft',
      );
      expect(container.read(playbackPositionProvider), 6000000);

      // Restoring the editor's project reloads it back.
      controller.restorePreview();
      await tester.pump(const Duration(milliseconds: 300));
      expect(engine.loads, initialLoads + 3);
    }
  });
}
