import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/editor_controller.dart';
import 'package:klipo_mobile/editor/domain/project.dart';

import '../../helpers/clip_faker.dart';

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
      editor.deleteSelected(playheadUs: playheadUs);

      final state = container.read(editorProvider);
      expect(state.project.clips.map((c) => c.id), ['a', 'c'], reason: name);
      expect(state.focusUs, expectedUs, reason: name);
    }
  });

  test('a selected audio is split and deleted instead of a clip', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final editor = container.read(editorProvider.notifier);
    editor.open(Project([fakeClip(id: 'v')]));
    editor.appendAudios([fakeClip(id: 'm', sourceDurationUs: 6000000)]);
    editor.toggleSelection('m');

    expect(editor.splitAt(2000000), isTrue);
    var project = container.read(editorProvider).project;
    expect(project.clips.single.id, 'v', reason: 'the video is not split');
    expect(project.audios.map((a) => a.durationUs), [2000000, 4000000]);

    editor.deleteSelected(playheadUs: 3000000);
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

    expect(editor.splitAt(4000000), isFalse, reason: 'the cursor is on a');
    expect(container.read(editorProvider).project.clips.length, 2);
    expect(editor.splitAt(14000000), isTrue);
    expect(
      container.read(editorProvider).project.clips.map((c) => c.durationUs),
      [10000000, 4000000, 6000000],
    );
  });
}
