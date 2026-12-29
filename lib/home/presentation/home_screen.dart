import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/failure_messages.dart';
import '../../core/features/ui/feature_registry.dart';
import '../../editor/application/editor_controller.dart';
import '../../editor/presentation/editor_screen.dart';
import '../../editor/domain/canvas_format.dart';
import '../application/new_video_controller.dart';
import '../../projects/domain/saved_project.dart';
import 'canvas_picker_screen.dart';
import 'widgets/projects_row.dart';
import '../../export/domain/export_failure.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(newVideoProvider, (_, next) {
      if (next case AsyncError(error: final EngineFailure failure)) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(failureMessage(failure))));
      }
    });
    final isBusy = ref.watch(newVideoProvider).isLoading;

    return Scaffold(
      appBar: AppBar(
        actions: [
          for (final action in ref.watch(featureRegistryProvider).homeActions)
            action.builder(context, ref),
          const SizedBox(width: 8),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Klipo', style: Theme.of(context).textTheme.displaySmall),
              const SizedBox(height: 32),
              FilledButton.icon(
                onPressed: isBusy ? null : () => _newProject(context, ref),
                icon: isBusy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add),
                label: const Text('Nuevo proyecto'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 28,
                    vertical: 16,
                  ),
                ),
              ),
              const SizedBox(height: 40),
              ProjectsRow(onOpen: (saved) => _open(context, ref, saved)),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _open(
    BuildContext context,
    WidgetRef ref,
    SavedProject saved,
  ) async {
    ref.read(editorProvider.notifier).open(saved.project, id: saved.id);
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const EditorScreen()));
  }

  Future<void> _newProject(BuildContext context, WidgetRef ref) async {
    final canvas = await Navigator.of(context).push<CanvasFormat>(
      MaterialPageRoute(builder: (_) => const CanvasPickerScreen()),
    );
    if (canvas == null || !context.mounted) return;
    final created = await ref.read(newVideoProvider.notifier).create(canvas);
    if (created == null || !context.mounted) return;
    ref.read(editorProvider.notifier).open(created.project);
    if (!created.hasAudio) {
      // Not an error: the video is edited and exported without sound.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            failureMessage(const EngineFailure(EngineFailureKind.noAudio)),
          ),
        ),
      );
    }
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const EditorScreen()));
  }
}
