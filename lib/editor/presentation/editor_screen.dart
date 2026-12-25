import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/failure_messages.dart';
import '../../export/presentation/export_dialog.dart';
import '../application/editor_controller.dart';
import '../application/playback_controller.dart';
import '../application/reorder_controller.dart';
import 'timeline/timeline_view.dart';
import 'widgets/edit_toolbar.dart';
import 'widgets/preview_view.dart';
import 'widgets/transport_bar.dart';

class EditorScreen extends ConsumerStatefulWidget {
  const EditorScreen({super.key});

  @override
  ConsumerState<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends ConsumerState<EditorScreen> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Stop playback and save when the app leaves the foreground.
    _lifecycle = AppLifecycleListener(
      onHide: () {
        ref.read(playbackProvider.notifier).pause();
        _save();
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _save() {
    // The app-wide messenger outlives this screen when going back.
    final messenger = ScaffoldMessenger.of(context);
    ref.read(editorProvider.notifier).saveIfChanged().catchError((Object _) {
      messenger.showSnackBar(
        const SnackBar(content: Text('No se pudo guardar el proyecto')),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(playbackProvider.select((state) => state.failure), (_, failure) {
      if (failure == null) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(failureMessage(failure))));
    });

    return PopScope(
      // Going back to home saves the project.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _save();
      },
      child: Scaffold(
        appBar: AppBar(
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(
                // Waits while a clip is trimmed or being moved.
                onPressed:
                    ref.watch(reorderingProvider) ||
                        ref.watch(editorProvider.select((s) => s.trim != null))
                    ? null
                    : () {
                        ref.read(playbackProvider.notifier).pause();
                        showExportDialog(context, ref);
                      },
                child: const Text('Exportar'),
              ),
            ),
          ],
        ),
        body: const SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(child: PreviewView()),
              TransportBar(),
              TimelineView(),
              EditToolbar(),
            ],
          ),
        ),
      ),
    );
  }
}
