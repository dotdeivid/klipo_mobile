import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../application/editor_controller.dart';
import '../../application/playback_controller.dart';
import '../../domain/project_edits.dart';
import '../editor_actions.dart';
import 'fade_sheet.dart';
import 'speed_sheet.dart';
import 'volume_sheet.dart';

/// Tools for the current selection: project tools with nothing selected,
/// clip tools with a video clip or an audio selected.
class EditToolbar extends ConsumerWidget {
  const EditToolbar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final editor = ref.read(editorProvider.notifier);
    final idle = ref.watch(
      editorProvider.select((s) => s.trim == null && !s.project.isEmpty),
    );
    final selected = ref.watch(editorProvider.select((s) => s.selectedClipId));
    // Pictures have no sound; a silent clip shows the muted speaker.
    final selectedClip = ref.watch(
      editorProvider.select(
        (s) => selected == null ? null : s.project.findClip(selected),
      ),
    );
    final canDelete = ref.watch(editorProvider.select((s) => s.canDelete));
    final canUndo = ref.watch(editorProvider.select((s) => s.canUndo));
    final canRedo = ref.watch(editorProvider.select((s) => s.canRedo));

    final split = _ToolButton(
      icon: Icons.content_cut,
      label: 'Dividir',
      onPressed: idle ? () => _split(context, ref) : null,
    );
    final undo = _ToolButton(
      icon: Icons.undo,
      label: 'Deshacer',
      onPressed: canUndo ? editor.undo : null,
    );
    final redo = _ToolButton(
      icon: Icons.redo,
      label: 'Rehacer',
      onPressed: canRedo ? editor.redo : null,
    );

    final tools = selected == null
        ? [
            _ToolButton(
              icon: Icons.video_library_outlined,
              label: 'Agregar',
              onPressed: idle ? () => addVideos(context, ref) : null,
            ),
            _ToolButton(
              icon: Icons.music_note_outlined,
              label: 'Audio',
              onPressed: idle ? () => addAudio(context, ref) : null,
            ),
            _ToolButton(
              icon: Icons.speed,
              label: 'Velocidad',
              onPressed: idle ? () => showSpeedSheet(context, ref, null) : null,
            ),
            split,
            undo,
            redo,
          ]
        : [
            split,
            _ToolButton(
              icon: Icons.library_add_outlined,
              label: 'Duplicar',
              onPressed: idle ? editor.duplicateSelected : null,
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
            if (selectedClip?.isImage != true)
              _ToolButton(
                icon: selectedClip?.volume == 0
                    ? Icons.volume_off_outlined
                    : Icons.volume_up_outlined,
                label: 'Volumen',
                onPressed: idle
                    ? () => showVolumeSheet(context, ref, selected)
                    : null,
              ),
            // Only videos have a speed: pictures last what they are given.
            if (selectedClip != null &&
                !selectedClip.isImage &&
                !ref.read(editorProvider).audioSelected)
              _ToolButton(
                icon: Icons.speed,
                label: 'Velocidad',
                onPressed: idle
                    ? () => showSpeedSheet(context, ref, selected)
                    : null,
              ),
            _ToolButton(
              icon: Icons.gradient,
              label: 'Efectos',
              onPressed: idle
                  ? () => showFadeSheet(context, ref, selected)
                  : null,
            ),
            undo,
            redo,
          ];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: tools,
      ),
    );
  }

  Future<void> _split(BuildContext context, WidgetRef ref) async {
    await ref.read(playbackProvider.notifier).pause();
    if (!context.mounted) return;
    final int positionUs = ref.read(playbackPositionProvider);
    final audio = ref.read(editorProvider).audioSelected;
    final done = ref.read(editorProvider.notifier).splitAt(positionUs);
    if (!done) {
      showEditorMessage(
        context,
        audio
            ? 'Mové el cursor dentro del audio para dividirlo.'
            : 'Mové el cursor dentro de un clip para dividirlo.',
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
