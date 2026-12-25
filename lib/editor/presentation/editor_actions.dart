import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/failure_messages.dart';
import '../../engine/engine_failure.dart';
import '../application/audio_import.dart';
import '../application/editor_controller.dart';
import '../application/playback_controller.dart';
import '../application/video_import.dart';

/// Picks videos and adds them at the end of the timeline.
Future<void> addVideos(BuildContext context, WidgetRef ref) async {
  await ref.read(playbackProvider.notifier).pause();
  try {
    final imported = await ref.read(videoImporterProvider).pickMany();
    if (imported == null) return;
    ref.read(editorProvider.notifier).append(imported.clips);
  } on EngineFailure catch (failure) {
    if (!context.mounted) return;
    showEditorMessage(context, failureMessage(failure));
  }
}

enum _AudioSource { file, video }

/// Lets the user import audio files or take the sound of a video, and adds
/// them after the last audio.
Future<void> addAudio(BuildContext context, WidgetRef ref) async {
  await ref.read(playbackProvider.notifier).pause();
  if (!context.mounted) return;
  final source = await showModalBottomSheet<_AudioSource>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.library_music_outlined),
            title: const Text('Importar audio'),
            subtitle: const Text('Música o sonidos de tus archivos'),
            onTap: () => Navigator.pop(context, _AudioSource.file),
          ),
          ListTile(
            leading: const Icon(Icons.movie_outlined),
            title: const Text('Extraer de un video'),
            subtitle: const Text('Usá solo el sonido de un video'),
            onTap: () => Navigator.pop(context, _AudioSource.video),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (source == null) return;
  final importer = ref.read(audioImporterProvider);
  try {
    final audios = switch (source) {
      _AudioSource.file => await importer.pickFiles(),
      _AudioSource.video => switch (await importer.extractFromVideo()) {
        final audio? => [audio],
        null => null,
      },
    };
    if (audios == null) return;
    ref.read(editorProvider.notifier).appendAudios(audios);
  } on EngineFailure catch (failure) {
    if (!context.mounted) return;
    showEditorMessage(
      context,
      failure.kind == EngineFailureKind.noAudio
          ? 'Ese archivo no tiene sonido.'
          : failureMessage(failure),
    );
  }
}

/// Replaces the current snack bar with [message].
void showEditorMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
