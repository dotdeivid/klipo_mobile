// Optional feature module: import audio or take the sound of a video (toolbar button, side shortcut and the audio row of the timeline).
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/).
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/failure_messages.dart';
import '../../core/features/ui/klipo_feature.dart';
import '../../editor/application/audio_import.dart';
import '../../editor/application/editor_controller.dart';
import '../../editor/domain/clip.dart';
import '../../export/presentation/export_dialog.dart';
import '../../editor/application/playback_controller.dart';
import '../../editor/presentation/audio_picker.dart';
import '../../editor/presentation/editor_actions.dart';
import '../../export/domain/export_failure.dart';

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
      id: 'extract_audio',
      icon: Icons.graphic_eq,
      label: 'Extraer audio',
      // The clip stays as it is: its own volume still mutes it.
      placements: const {EditorContext.video: 45},
      visible: (tool) => switch (tool.clip) {
        final VisualClip clip => !clip.isImage,
        _ => false,
      },
      onPressed: (context, ref, tool) => extractAudio(context, ref, tool),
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

/// Adds the sound of the selected video clip to the audio row, where the
/// clip starts (an audio in the way moves it, see [AudioEdits.addAudioAt]).
Future<void> extractAudio(
  BuildContext context,
  WidgetRef ref,
  EditorToolContext tool,
) async {
  final clip = tool.clip;
  if (clip is! VisualClip) return;
  final AudioClip audio;
  try {
    audio = await ref.read(audioImporterProvider).audioOfClip(clip);
  } on EngineFailure catch (failure) {
    if (context.mounted) {
      showEditorMessage(
        context,
        failure.kind == EngineFailureKind.noAudio
            ? 'Ese clip no tiene sonido.'
            : failureMessage(failure),
      );
    }
    return;
  }
  final project = ref.read(editorProvider).project;
  final index = project.indexOfClip(clip.id);
  if (index < 0) return;
  ref
      .read(editorProvider.notifier)
      .audios
      .addAudioAt(audio, project.clipStartUs(index));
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
