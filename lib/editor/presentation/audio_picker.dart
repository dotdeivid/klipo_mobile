import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/failure_messages.dart';
import '../../core/features/feature_registry.dart';
import '../../core/features/klipo_feature.dart';
import '../application/audio_import.dart';
import '../domain/clip.dart';
import '../../export/domain/export_failure.dart';
import 'editor_actions.dart';
import 'widgets/editor_panel.dart';

enum _AudioSource { file, video }

/// Asks whether to import audio files or take the sound of a video, and
/// returns the chosen audios; null when the user cancels or it fails (the
/// failure is shown). Shared by the features that bring audio in.
///
/// With [extraSources], the sources features contribute (e.g. recording) are
/// offered too; one of them adds its audio on its own, so the result is null.
Future<List<Clip>?> pickAudios(
  BuildContext context,
  WidgetRef ref, {
  bool extraSources = false,
}) async {
  final extras = extraSources
      ? ref.read(featureRegistryProvider).audioSources
      : const <AudioSourceOption>[];
  final source = await showEditorPanel<Object>(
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
          for (final extra in extras)
            ListTile(
              leading: Icon(extra.icon),
              title: Text(extra.title),
              subtitle: Text(extra.subtitle),
              onTap: () => Navigator.pop(context, extra),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (source == null) return null;
  if (source is AudioSourceOption) {
    if (context.mounted) await source.onSelected(context, ref);
    return null;
  }
  final importer = ref.read(audioImporterProvider);
  try {
    return switch (source as _AudioSource) {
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
