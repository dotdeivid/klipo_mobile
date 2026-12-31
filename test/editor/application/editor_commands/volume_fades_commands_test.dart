import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/editor_commands/audio_commands.dart';
import 'package:klipo_mobile/editor/application/editor_commands/clip_commands.dart';
import 'package:klipo_mobile/editor/application/editor_commands/edit_commands.dart';
import 'package:klipo_mobile/editor/application/editor_state.dart';
import 'package:klipo_mobile/editor/domain/canvas_format.dart';
import 'package:klipo_mobile/editor/domain/history.dart';
import 'package:klipo_mobile/editor/domain/project.dart';

import '../../../helpers/clip_faker.dart';

void main() {
  test('volume and fades go through the group that owns the id', () {
    var state = EditorState(
      history: History(
        Project(
          [fakeClip(id: 'v')],
          CanvasFormat.original,
          false,
          [fakeAudio(id: 'm')],
        ),
      ),
    );
    final store = EditorStore(() => state, (s) => state = s);
    final clips = ClipCommands(store);
    final audios = AudioCommands(store);

    clips.setVolume('m', 0.5);
    clips.setFades('m', fadeInUs: 1000000);
    expect(state.history.canUndo, isFalse, reason: 'clips ignore audio ids');

    audios.setVolume('v', 0.5);
    audios.clearEdgeEffects('v', atStart: true);
    expect(state.history.canUndo, isFalse, reason: 'audios ignore clip ids');

    audios.setVolume('m', 0.5);
    audios.setFades('m', fadeInUs: 1000000);
    expect(state.project.audios.single.volume, 0.5);
    expect(state.project.audios.single.fades.inUs, 1000000);
    audios.clearEdgeEffects('m', atStart: true);
    expect(state.project.audios.single.fades.inUs, 0);

    clips.setVolume('v', 0.5);
    expect(state.project.clips.single.volume, 0.5);
  });
}
