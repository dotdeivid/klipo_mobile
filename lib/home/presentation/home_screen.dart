import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/failure_messages.dart';
import '../../editor/application/editor_controller.dart';
import '../../editor/presentation/editor_screen.dart';
import '../../engine/engine_failure.dart';
import '../application/new_video_controller.dart';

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
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Klipo', style: Theme.of(context).textTheme.displaySmall),
            const SizedBox(height: 32),
            FilledButton.icon(
              onPressed: isBusy ? null : () => _newVideo(context, ref),
              icon: isBusy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.add),
              label: const Text('Nuevo video'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 16,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _newVideo(BuildContext context, WidgetRef ref) async {
    final created = await ref.read(newVideoProvider.notifier).create();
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
