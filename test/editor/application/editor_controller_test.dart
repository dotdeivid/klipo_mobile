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
}
