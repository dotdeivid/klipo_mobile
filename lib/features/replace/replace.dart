// Optional feature module: swap the file of the selected clip or audio.
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/).
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/failure_messages.dart';
import '../../core/features/ui/klipo_feature.dart';
import '../../editor/application/editor_controller.dart';
import '../../editor/application/playback_controller.dart';
import '../../editor/application/video_import.dart';
import '../../editor/presentation/audio_picker.dart';
import '../../editor/presentation/editor_actions.dart';
import '../../export/domain/export_failure.dart';

final replaceFeature = KlipoFeature(
  id: 'replace',
  editorTools: [
    EditorTool(
      id: 'replace',
      icon: Icons.swap_horiz,
      label: 'Reemplazar',
      placements: const {EditorContext.video: 20, EditorContext.audio: 20},
      onPressed: (context, ref, _) => replaceSelectedClip(context, ref),
    ),
  ],
);

/// Lets the user pick a file that takes the place of the selected clip or
/// audio, keeping its edits: to relink a file that was moved or deleted,
/// or to swap it. A clip takes a video or picture; an audio, a sound file or
/// the sound of a video.
Future<void> replaceSelectedClip(BuildContext context, WidgetRef ref) async {
  await ref.read(playbackProvider.notifier).pause();
  if (!context.mounted) return;
  if (ref.read(editorProvider).audioSelected) {
    final audios = await pickAudios(context, ref);
    if (audios == null || audios.isEmpty) return;
    ref.read(editorProvider.notifier).clips.replaceSelected(audios.first);
    return;
  }
  try {
    final imported = await ref.read(videoImporterProvider).pickOne();
    if (imported == null || imported.clips.isEmpty) return;
    ref
        .read(editorProvider.notifier)
        .clips
        .replaceSelected(imported.clips.first);
  } on EngineFailure catch (failure) {
    if (!context.mounted) return;
    showEditorMessage(context, failureMessage(failure));
  }
}
