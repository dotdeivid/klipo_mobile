import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/failure_messages.dart';
import '../application/audio_import.dart';
import '../domain/clip.dart';
import '../../export/domain/export_failure.dart';
import 'editor_actions.dart';
import 'widgets/editor_panel.dart';

enum _AudioSource { file, video }

/// Asks whether to import audio files or take the sound of a video, and
/// returns the chosen audios; null when the user cancels or it fails (the
/// failure is shown). Shared by the features that bring audio in.
Future<List<Clip>?> pickAudios(BuildContext context, WidgetRef ref) async {
  final source = await showEditorPanel<_AudioSource>(
    context,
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
  if (source == null) return null;
  final importer = ref.read(audioImporterProvider);
  try {
    return switch (source) {
      _AudioSource.file => await importer.pickFiles(),
      _AudioSource.video => switch (await importer.extractFromVideo()) {
        final audio? => [audio],
        null => null,
      },
    };
  } on EngineFailure catch (failure) {
    if (!context.mounted) return null;
    showEditorMessage(
      context,
      failure.kind == EngineFailureKind.noAudio
          ? 'Ese archivo no tiene sonido.'
          : failureMessage(failure),
    );
    return null;
  }
}
