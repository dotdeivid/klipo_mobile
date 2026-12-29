import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/editor_controller.dart';
import 'package:klipo_mobile/editor/application/playback_controller.dart';
import 'package:klipo_mobile/editor/domain/clip.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/editor/domain/project_edits.dart';
import 'package:klipo_mobile/features/adjust/adjust_sheet.dart';
import 'package:klipo_mobile/features/effects/fade_sheet.dart';
import 'package:klipo_mobile/features/speed/speed_sheet.dart';
import 'package:klipo_mobile/features/transitions/transition_sheet.dart';
import 'package:klipo_mobile/features/volume/volume_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/clip_faker.dart';

/// What the sheets asked the preview to play.
class _PreviewLog {
  int previews = 0;
  int restores = 0;
}

/// A playback that only records the drafts the sheets play and restore.
class _FakePlayback extends PlaybackController {
  _FakePlayback(this.log);

  final _PreviewLog log;

  @override
  PlaybackViewState build() => const PlaybackViewState();

  @override
  void previewProject(Project edited) => log.previews++;

  @override
  void restorePreview() => log.restores++;
}

typedef _Show = Future<void> Function(BuildContext, WidgetRef);

void main() {
  // Every sheet that plays a draft while a slider is dragged, with a project
  // where its slider is on screen.
  final cases = <(String, _Show, Project Function(Project))>[
    ('volume', (c, r) => showVolumeSheet(c, r, 'a'), (p) => p),
    ('adjust', (c, r) => showAdjustSheet(c, r, 'a'), (p) => p),
    ('speed', (c, r) => showSpeedSheet(c, r, 'a'), (p) => p),
    (
      'fade',
      (c, r) => showFadeSheet(c, r, 'a'),
      (p) => p.setFades('a', fadeInUs: 1000000),
    ),
    (
      'transition',
      (c, r) => showTransitionSheet(c, r, 'a'),
      (p) => p.setTransition(
        'a',
        const ClipTransition(type: TransitionType.zoom, durationUs: 500000),
      ),
    ),
  ];

  for (final (name, show, prepare) in cases) {
    testWidgets('closing the $name sheet mid-drag restores the preview', (
      tester,
    ) async {
      final log = _PreviewLog();
      final container = ProviderContainer(
        overrides: [playbackProvider.overrideWith(() => _FakePlayback(log))],
      );
      addTearDown(container.dispose);
      container
          .read(editorProvider.notifier)
          .open(prepare(Project([fakeClip(id: 'a'), fakeClip(id: 'b')])));
      container.listen(playbackProvider, (_, _) {});
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => show(context, ref),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final before = container.read(editorProvider).project;

      final drag = await tester.startGesture(
        tester.getCenter(find.byType(Slider).first),
      );
      await drag.moveBy(const Offset(40, 0));
      await drag.moveBy(const Offset(40, 0));
      await tester.pump();
      expect(log.previews, greaterThan(0), reason: 'the drag was previewed');
      expect(log.restores, 0, reason: 'nothing to restore while dragging');

      // Dismissed with the finger still down. The slider may still report the
      // end of the drag while it is torn down (the edit is then committed);
      // otherwise the panel must restore. Either way the preview plays what
      // the project has, never a stale draft.
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      await drag.up();

      final committed = container.read(editorProvider).project != before;
      expect(
        committed ? log.restores == 0 : log.restores == 1,
        isTrue,
        reason: 'committed: $committed, restores: ${log.restores}',
      );
    });
  }
}
