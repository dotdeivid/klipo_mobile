import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../application/editor_controller.dart';
import '../../application/playback_controller.dart';
import '../../application/reorder_controller.dart';
import '../../domain/project_edits.dart';
import '../editor_actions.dart';
import 'canvas_format_sheet.dart';
import 'fade_sheet.dart';
import 'speed_sheet.dart';
import 'volume_sheet.dart';

/// Tools for the current selection: project tools with nothing selected,
/// clip tools with a video clip or an audio selected, text and picture
/// tools with an overlay selected.
class EditToolbar extends ConsumerWidget {
  const EditToolbar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final editor = ref.read(editorProvider.notifier);
    final reordering = ref.watch(reorderingProvider);
    final idle =
        !reordering &&
        ref.watch(
          editorProvider.select((s) => s.trim == null && !s.project.isEmpty),
        );
    final selected = ref.watch(editorProvider.select((s) => s.selectedClipId));
    // Pictures have no sound; a silent clip shows the muted speaker.
    final selectedClip = ref.watch(
      editorProvider.select(
        (s) => selected == null ? null : s.project.findClip(selected),
      ),
    );
    final canDelete =
        !reordering && ref.watch(editorProvider.select((s) => s.canDelete));

    final split = _ToolButton(
      icon: Icons.content_cut,
      label: 'Dividir',
      onPressed: idle ? () => _split(context, ref) : null,
    );

    final overlay = ref.watch(editorProvider.select((s) => s.selectedOverlay));

    final tools = overlay != null
        ? [
            if (overlay.content is TextContent)
              _ToolButton(
                icon: Icons.edit_outlined,
                label: 'Editar',
                onPressed: idle ? () => editSelectedText(context, ref) : null,
              ),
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
          ]
        : selected == null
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
            _ToolButton(
              icon: Icons.title,
              label: 'Texto',
              onPressed: idle ? () => addTextOverlay(context, ref) : null,
            ),
            _ToolButton(
              icon: Icons.image_outlined,
              label: 'Imagen',
              onPressed: idle ? () => addImageOverlay(context, ref) : null,
            ),
            _ToolButton(
              icon: Icons.aspect_ratio,
              label: 'Lienzo',
              onPressed: idle
                  ? () => showCanvasFormatSheet(context, ref)
                  : null,
            ),
            split,
          ]
        : [
            split,
            _ToolButton(
              icon: Icons.library_add_outlined,
              label: 'Duplicar',
              onPressed: idle ? editor.duplicateSelected : null,
            ),
            _ToolButton(
              icon: Icons.swap_horiz,
              label: 'Reemplazar',
              onPressed: idle ? () => replaceSelectedClip(context, ref) : null,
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
          ];

    // Spread over the width when the tools fit; scrolls on narrow phones.
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: tools,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _split(BuildContext context, WidgetRef ref) async {
    await ref.read(playbackProvider.notifier).pause();
    if (!context.mounted) return;
    final int positionUs = ref.read(playbackPositionProvider);
    final editorState = ref.read(editorProvider);
    final audio = editorState.audioSelected;
    final overlay = editorState.selectedOverlay;
    final clipSelected =
        editorState.selectedClipId != null && !audio && overlay == null;
    final done = ref.read(editorProvider.notifier).splitAt(positionUs);
    if (!done) {
      showEditorMessage(
        context,
        overlay != null
            ? 'Mové el cursor dentro del ${overlay.content is TextContent ? 'texto' : 'imagen'} para dividirlo.'
            : audio
            ? 'Mové el cursor dentro del audio para dividirlo.'
            : clipSelected
            ? 'Mové el cursor dentro del clip seleccionado para dividirlo.'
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
