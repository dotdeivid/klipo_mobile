import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/editor_controller.dart';
import 'package:klipo_mobile/editor/domain/clip.dart';
import 'package:klipo_mobile/editor/domain/clip_transform.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/editor/domain/project_edits.dart';

import '../../helpers/clip_faker.dart';
import '../../helpers/overlay_faker.dart';

void main() {
  test('deleteSelected keeps the playhead on the frame it shows', () {
    // Three 10 s clips: a [0, 10s), b [10s, 20s), c [20s, 30s); b is deleted.
    final cases = <String, (int, int)>{
      'before the clip stays': (4000000, 4000000),
      'inside the clip goes to where it started': (15000000, 10000000),
      'on its first frame goes to where it started': (10000000, 10000000),
      'after the clip follows its frame': (26000000, 16000000),
    };
    for (final MapEntry(key: name, value: (playheadUs, expectedUs))
        in cases.entries) {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final editor = container.read(editorProvider.notifier);
      editor.open(
        Project([fakeClip(id: 'a'), fakeClip(id: 'b'), fakeClip(id: 'c')]),
      );
      editor.toggleSelection('b');
      editor.clips.deleteSelected(playheadUs: TimelineUs(playheadUs));

      final state = container.read(editorProvider);
      expect(state.project.clips.map((c) => c.id), ['a', 'c'], reason: name);
      expect(state.focusUs, expectedUs, reason: name);
    }
  });

  test('an amendment does not send the playhead back to the last focus', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final editor = container.read(editorProvider.notifier);
    editor.open(Project([fakeClip(id: 'a'), fakeClip(id: 'b')]));
    editor.toggleSelection('b');
    editor.clips.deleteSelected(playheadUs: TimelineUs(15000000));
    expect(container.read(editorProvider).focusUs, isNotNull);

    // A background result (e.g. lyrics word times) lands later.
    expect(editor.amend((project) => project.copyWith()), isTrue);
    final state = container.read(editorProvider);
    expect(state.focusUs, isNull);
    expect(state.canUndo, isTrue, reason: 'the delete stays undoable');
  });

  test('an audio and its overlay are added together, one undo step', () {
    final cases = <String, (int, (int, int))>{
      'the overlay covers the audio': (2000000, (2000000, 4000000)),
      'past the video end it keeps the audio length': (
        8000000,
        (8000000, 4000000),
      ),
    };
    for (final MapEntry(key: name, value: (atUs, expected)) in cases.entries) {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final editor = container.read(editorProvider.notifier);
      editor.open(Project([fakeClip(id: 'v')])); // 10 s
      final id = editor.audios.addAudioWithOverlay(
        fakeAudio(id: 'song', sourceDurationUs: 4000000),
        const TextContent(text: 'Hola'),
        startUs: TimelineUs(atUs),
      );
      var state = container.read(editorProvider);
      final overlay = state.project.overlays.single;
      expect(state.project.audios.single.timelineStartUs, atUs, reason: name);
      expect((overlay.startUs, overlay.durationUs), expected, reason: name);
      expect(state.selectedClipId, id, reason: name);

      editor.undo();
      state = container.read(editorProvider);
      expect(
        state.project.audios.length + state.project.overlays.length,
        0,
        reason: '$name: one undo removes both',
      );
    }
  });

  test('a selected audio is split and deleted instead of a clip', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final editor = container.read(editorProvider.notifier);
    editor.open(Project([fakeClip(id: 'v')]));
    editor.audios.appendAudios([fakeAudio(id: 'm', sourceDurationUs: 6000000)]);
    editor.toggleSelection('m');

    expect(editor.clips.splitAt(TimelineUs(2000000)), isTrue);
    var project = container.read(editorProvider).project;
    expect(project.clips.single.id, 'v', reason: 'the video is not split');
    expect(project.audios.map((a) => a.durationUs), [2000000, 4000000]);

    editor.clips.deleteSelected(playheadUs: TimelineUs(3000000));
    final state = container.read(editorProvider);
    project = state.project;
    expect(project.audios.map((a) => a.durationUs), [4000000]);
    expect(state.focusUs, isNull, reason: 'the playhead stays');
    expect(project.clips.single.id, 'v');
  });

  test('Dividir only splits the selected clip', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final editor = container.read(editorProvider.notifier);
    editor.open(Project([fakeClip(id: 'a'), fakeClip(id: 'b')]));
    editor.toggleSelection('b');

    expect(
      editor.clips.splitAt(TimelineUs(4000000)),
      isFalse,
      reason: 'the cursor is on a',
    );
    expect(container.read(editorProvider).project.clips.length, 2);
    expect(editor.clips.splitAt(TimelineUs(14000000)), isTrue);
    expect(
      container.read(editorProvider).project.clips.map((c) => c.durationUs),
      [10000000, 4000000, 6000000],
    );
  });

  test('setAdjust is one undo step for one clip or for all', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final editor = container.read(editorProvider.notifier);
    final original = Project([fakeClip(id: 'a'), fakeClip(id: 'b')]);
    editor.open(original);
    List<ClipAdjust> adjusts() => [
      for (final c in container.read(editorProvider).project.clips) c.adjust,
    ];
    const first = ClipAdjust(brightness: 10);
    const second = ClipAdjust(saturation: -50, vignette: 60);

    editor.clips.setAdjust('a', first);
    expect(adjusts(), [first, ClipAdjust.neutral]);
    editor.clips.setAdjust(null, second);
    expect(adjusts(), [second, second]);
    editor.undo();
    expect(adjusts(), [first, ClipAdjust.neutral]);
    editor.undo();
    expect(container.read(editorProvider).project, original);
  });

  test('freezeFrame holds the frame at a source point as a 3 s picture', () {
    const frame = 'file:///frames/f.jpg';
    // "a" shows [2s, 8s] of its source at 2x (3 s on the timeline), with a
    // look and a transition into "b".
    final a = fakeClip(id: 'a', startUs: 2000000, endUs: 8000000).copyWith(
      speed: const ClipSpeed(base: 2),
      filter: 'warm',
      adjust: const ClipAdjust(contrast: 25),
      transform: const ClipTransform(scale: 1.5),
      transition: const ClipTransition.fadeBlack(500000),
    );
    // Source time -> where the picture goes among [a, b] and who keeps the
    // transition. 1.5 s into the clip is 2 s + 1.5 s * 2 = 5 s of source.
    final cases = <String, (int, int, int, int)>{
      // (sourceUs, clips after, picture index, transition index)
      'middle of a sped-up clip': (5000000, 4, 1, 2),
      'start of the clip': (2000000, 3, 0, 1),
      'end of the clip': (8000000, 3, 1, 1),
    };
    for (final MapEntry(
          key: name,
          value: (sourceUs, count, index, withTransition),
        )
        in cases.entries) {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final editor = container.read(editorProvider.notifier);
      final original = Project([a, fakeClip(id: 'b')]);
      editor.open(original);

      expect(
        editor.clips.freezeFrame(SourcePoint('a', SourceUs(sourceUs)), frame),
        isTrue,
      );
      var state = container.read(editorProvider);
      final clips = state.project.clips;
      expect(clips, hasLength(count), reason: name);
      expect(clips.where((c) => c.isImage), hasLength(1), reason: name);
      final still = clips[index];
      expect(still.isImage, isTrue, reason: name);
      expect(still.sourceUri, frame, reason: name);
      expect(still.durationUs, defaultImageDuration.us, reason: name);
      expect(still.filter, 'warm', reason: name);
      expect(still.adjust, const ClipAdjust(contrast: 25), reason: name);
      expect(still.transform, const ClipTransform(scale: 1.5), reason: name);
      expect(
        [for (final c in clips) c.transition != null],
        [for (var i = 0; i < count; i++) i == withTransition],
        reason: '$name: the transition stays on the clip handing over to b',
      );
      expect(
        state.project.durationUs,
        original.durationUs + TimelineUs(defaultImageDuration.us),
        reason: name,
      );
      if (count == 4) {
        expect((clips[0].endUs, clips[2].startUs), (sourceUs, sourceUs));
      }
      expect(state.selectedClipId, still.id, reason: name);
      expect(state.focusUs, state.project.clipStartUs(index), reason: name);

      editor.undo();
      state = container.read(editorProvider);
      expect(state.project, original, reason: '$name: one undo restores it');
    }

    final container = ProviderContainer();
    addTearDown(container.dispose);
    final editor = container.read(editorProvider.notifier);
    editor.open(Project([fakeClip(id: 'p', isImage: true)]));
    expect(
      editor.clips.freezeFrame(const SourcePoint('p', SourceUs(0)), frame),
      isFalse,
    );
  });

  test('trimming a clip keeps lyrics locked to the next one on it', () {
    // Two 10 s clips; lyrics locked to the second over its span.
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final editor = container.read(editorProvider.notifier);
    editor.open(
      Project([fakeClip(id: 'a'), fakeClip(id: 'b')]).copyWith(
        overlays: [
          fakeOverlay(
            id: 'lyr',
            content: const FakeLinkedContent('b', locked: true),
            startUs: 10000000,
            durationUs: 10000000,
          ),
        ],
      ),
    );
    int lyricsStartUs() =>
        container.read(editorProvider).project.findOverlay('lyr')!.startUs.us;

    editor.trims.beginTrim('a', TrimEdge.end);
    editor.trims.updateTrim(const SourceUs(6000000));
    expect(lyricsStartUs(), 6000000, reason: 'they follow during the drag');
    editor.trims.endTrim();
    expect(lyricsStartUs(), 6000000, reason: 'and stay on release');
  });
}
