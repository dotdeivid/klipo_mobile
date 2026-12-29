import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/failure_messages.dart';
import '../../core/features/ui/feature_registry.dart';
import '../../core/features/ui/klipo_feature.dart';
import '../application/audio_import.dart';
import '../domain/clip.dart';
import '../../export/domain/export_failure.dart';
import 'editor_actions.dart';
import 'widgets/editor_panel.dart';

/// The panel's choice of the file picker.
const _fileSource = #file;

/// Opens the file picker for audio files or videos (their sound is used)
/// and returns the chosen audios; null when the user cancels or it fails
/// (the failure is shown). Shared by the features that bring audio in.
///
/// With [extraSources], the sources features contribute (e.g. recording) are
/// offered first in a panel next to the file picker; one of them adds its
/// audio on its own, so the result is null.
Future<List<AudioClip>?> pickAudios(
  BuildContext context,
  WidgetRef ref, {
  bool extraSources = false,
}) async {
  final extras = extraSources
      ? ref.read(featureRegistryProvider).audioSources
      : const <AudioSourceOption>[];
  // Without other sources the file picker opens right away.
  if (extras.isNotEmpty) {
    final source = await showEditorPanel<Object>(
      context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.library_music_outlined),
              title: const Text('Importar audio'),
              subtitle: const Text('Música, sonidos o el audio de un video'),
              onTap: () => Navigator.pop(context, _fileSource),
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
  }
  final importer = ref.read(audioImporterProvider);
  try {
    return await importer.pickFiles();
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
