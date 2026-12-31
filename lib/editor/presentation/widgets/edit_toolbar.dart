import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/features/ui/feature_registry.dart';
import '../../../core/features/ui/klipo_feature.dart';
import '../../application/editor_controller.dart';
import '../../application/reorder_controller.dart';
import '../../domain/project_edits.dart';
import 'editor_panel.dart';

/// Tools for the current selection: project tools with nothing selected,
/// clip tools with a video clip or an audio selected, text and picture
/// tools with an overlay selected.
class EditToolbar extends ConsumerWidget {
  const EditToolbar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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

    final overlay = ref.watch(editorProvider.select((s) => s.selectedOverlay));
    final audio = ref.watch(editorProvider.select((s) => s.audioSelected));
    // Only while an audio is selected: the list changes with any edit.
    final project = ref.watch(
      editorProvider.select((s) => audio ? s.project : null),
    );
    final selection = EditorToolContext(
      kind: overlay != null
          ? ref
                    .watch(featureRegistryProvider)
                    .overlayKinds
                    .of(overlay.content)
                    ?.editorContext ??
                EditorContext.overlay
          : selected == null
          ? EditorContext.idle
          : audio
          ? EditorContext.audio
          : EditorContext.video,
      idle: idle,
      canDelete: canDelete,
      selectedId: selected,
      clip: selectedClip,
      overlay: overlay,
      linkedOverlays: project == null || selected == null
          ? const []
          : project.linkedTo(selected).toList(),
      linkedInSync:
          project == null ||
          selected == null ||
          identical(project.syncLinkedOverlays(selected), project),
    );
    final tools = [
      for (final tool in ref.watch(featureRegistryProvider).toolsFor(selection))
        _ToolButton(
          icon: tool.iconFor?.call(selection) ?? tool.icon,
          label: tool.labelFor?.call(selection) ?? tool.label,
          onPressed: (tool.enabled?.call(selection) ?? selection.idle)
              ? () => pressTool(context, ref, tool, selection)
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
