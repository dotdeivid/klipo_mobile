import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/failure_messages.dart';
import '../../../engine/engine_failure.dart';
import '../../application/editor_controller.dart';
import '../../application/video_import.dart';
import '../../application/playback_controller.dart';

/// Add videos, split, delete, undo and redo.
class EditToolbar extends ConsumerWidget {
  const EditToolbar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final editor = ref.read(editorProvider.notifier);
    final canSplit = ref.watch(
      editorProvider.select((s) => s.trim == null && !s.project.isEmpty),
    );
    final canDelete = ref.watch(editorProvider.select((s) => s.canDelete));
    final canUndo = ref.watch(editorProvider.select((s) => s.canUndo));
    final canRedo = ref.watch(editorProvider.select((s) => s.canRedo));

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _ToolButton(
            icon: Icons.video_library_outlined,
            label: 'Agregar',
            onPressed: canSplit ? () => _add(context, ref) : null,
          ),
          _ToolButton(
            icon: Icons.content_cut,
            label: 'Dividir',
            onPressed: canSplit ? () => _split(context, ref) : null,
          ),
          _ToolButton(
            icon: Icons.delete_outline,
            label: 'Eliminar',
            onPressed: canDelete
                ? () => editor.deleteSelected(
                    playheadUs: ref.read(playbackPositionProvider),
                  )
                : null,
          ),
          _ToolButton(
            icon: Icons.undo,
            label: 'Deshacer',
            onPressed: canUndo ? editor.undo : null,
          ),
          _ToolButton(
            icon: Icons.redo,
            label: 'Rehacer',
            onPressed: canRedo ? editor.redo : null,
          ),
        ],
      ),
    );
  }

  /// Picks videos and adds them at the end of the timeline.
  Future<void> _add(BuildContext context, WidgetRef ref) async {
    await ref.read(playbackProvider.notifier).pause();
    try {
      final imported = await ref.read(videoImporterProvider).pickMany();
      if (imported == null) return;
      ref.read(editorProvider.notifier).append(imported.clips);
    } on EngineFailure catch (failure) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(failureMessage(failure))));
    }
  }

  Future<void> _split(BuildContext context, WidgetRef ref) async {
    await ref.read(playbackProvider.notifier).pause();
    if (!context.mounted) return;
    final int positionUs = ref.read(playbackPositionProvider);
    final done = ref.read(editorProvider.notifier).splitAt(positionUs);
    if (!done) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Mové el cursor dentro de un clip para dividirlo.'),
          ),
        );
    }
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [Icon(icon), const SizedBox(height: 4), Text(label)],
      ),
    );
  }
}
