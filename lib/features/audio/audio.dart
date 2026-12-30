// Optional feature module: import audio or take the sound of a video (toolbar button, side shortcut and the audio row of the timeline).
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/).
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/features/ui/klipo_feature.dart';
import '../../editor/application/editor_controller.dart';
import '../../editor/domain/clip.dart';
import '../../export/presentation/export_dialog.dart';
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
    EditorTool(
      id: 'export_audio',
      icon: Icons.file_download_outlined,
      label: 'Exportar',
      placements: const {EditorContext.audio: 70},
      visible: (tool) => tool.clip is AudioClip,
      enabled: (tool) => tool.clip is AudioClip,
      onPressed: (context, ref, tool) => exportAudio(context, ref, tool),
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

/// Saves the selected audio, with its trim, volume, fades and speed, as an
/// .m4a in Music.
Future<void> exportAudio(
  BuildContext context,
  WidgetRef ref,
  EditorToolContext tool,
) async {
  final audio = tool.clip;
  if (audio is! AudioClip) return;
  await ref.read(playbackProvider.notifier).pause();
  if (!context.mounted) return;
  await showAudioExportDialog(context, ref, audio);
}
