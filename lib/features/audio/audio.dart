// Optional feature module: import audio or take the sound of a video (toolbar button, side shortcut and the audio row of the timeline).
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/).
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/features/ui/klipo_feature.dart';
import '../../editor/application/editor_controller.dart';
import '../../editor/application/playback_controller.dart';
import '../../editor/presentation/audio_picker.dart';

final audioFeature = KlipoFeature(
  id: 'audio',
  editorTools: [
    EditorTool(
      id: 'audio',
      icon: Icons.music_note_outlined,
      label: 'Audio',
      placements: const {EditorContext.idle: 10},
      sideShortcutLabel: 'Audio',
      onPressed: (context, ref, _) => addAudio(context, ref),
    ),
  ],
  timelineRows: [
    TimelineRow(
      id: 'audio',
      order: 10,
      kind: TimelineRowKind.audio,
      icon: Icons.music_note_outlined,
      addLabel: 'Agregar audio',
      onAdd: addAudio,
    ),
  ],
);

/// Lets the user import audio files or take the sound of a video, and adds
/// them after the last audio.
Future<void> addAudio(BuildContext context, WidgetRef ref) async {
  await ref.read(playbackProvider.notifier).pause();
  if (!context.mounted) return;
  final audios = await pickAudios(context, ref, extraSources: true);
  if (audios == null) return;
  ref.read(editorProvider.notifier).audios.appendAudios(audios);
}
