import 'package:klipo_mobile/editor/domain/media_time.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/editor_controller.dart';
import 'package:klipo_mobile/editor/application/playback_controller.dart';
import 'package:klipo_mobile/editor/application/playback_item.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/editor/domain/project_edits.dart';
import 'package:klipo_mobile/engine/engine_providers.dart';
import 'package:klipo_mobile/export/domain/export_failure.dart';

import '../../helpers/clip_faker.dart';
import '../../helpers/fake_video_engine.dart';

/// Counts the calls the preview makes; every call succeeds.
class _FakeEngine implements PlaybackEngine {
  int loads = 0;
  int liveParams = 0;

  @override
  Stream<EnginePlaybackState> get playbackStates => const Stream.empty();
  @override
  Stream<EngineVideoSize> get videoSizes => const Stream.empty();
  @override
  Stream<EngineFailure> get failures => const Stream.empty();
  @override
  Future<int> createPreview() async => 1;
  @override
  Future<void> setClips(
    List<VisualPlaybackItem> clips, {
    List<AudioPlaybackItem> audios = const [],
    int clipIndex = 0,
    TimelineUs positionInClip = TimelineUs.zero,
    required double canvasAspectRatio,
  }) async => loads++;
  @override
  Future<void> setLiveParams(
    List<VisualPlaybackItem> clips, {
    List<AudioPlaybackItem> audios = const [],
    required bool muted,
  }) async => liveParams++;
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seekTo(int clipIndex, TimelineUs positionInClip) async {}
  @override
  Future<void> setScrubbing(bool enabled) async {}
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
        overrides: [
          playbackEngineProvider.overrideWithValue(engine),
          // The preview listens to the export, which needs an engine.
          exportEngineProvider.overrideWithValue(FakeVideoEngine()),
        ],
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

      // Live-only change: one live push, no reload.
      controller.previewProject(project.setFades('a', fadeInUs: 500000));
      await tester.pump();
      expect(engine.liveParams, 1);
      expect(engine.loads, initialLoads);

      // Timing changes: the first reloads at once, the rest wait; latest wins.
      // Each draft keeps the frame that was under the playhead (3 s into
      // 'a'), not the position the previous draft moved it to.
      final position = container.read(playbackPositionProvider.notifier);
      position.set(TimelineUs(3000000));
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

      // The restore dropped the anchor: a new drag anchors to where the
      // playhead is now, not to the frame of the previous one.
      position.set(TimelineUs(1000000));
      controller.previewProject(
        container.read(editorProvider).project.setSpeed('a', 2),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(container.read(playbackPositionProvider), 500000);
    }
  });
}
