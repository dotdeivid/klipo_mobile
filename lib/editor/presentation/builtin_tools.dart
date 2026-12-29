import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/features/feature_registry.dart';
import '../../core/features/klipo_feature.dart';
import '../application/editor_controller.dart';
import '../application/playback_controller.dart';
import '../domain/overlay.dart';
import 'editor_actions.dart';

/// The tools that are part of the editor itself: add video, split and
/// delete. They are not features, so they are never turned off.
final builtinEditorFeature = KlipoFeature(
  id: 'core',
  editorTools: [
    EditorTool(
      id: 'add_video',
      icon: Icons.video_library_outlined,
      label: 'Agregar',
      placements: const {EditorContext.idle: 0},
      sideShortcutLabel: 'Agregar video o foto',
      onPressed: (context, ref, _) => addVideos(context, ref),
    ),
    EditorTool(
      id: 'split',
      icon: Icons.content_cut,
      label: 'Dividir',
      placements: const {
        EditorContext.idle: 60,
        EditorContext.video: 0,
        EditorContext.audio: 0,
        EditorContext.textOverlay: 10,
        EditorContext.imageOverlay: 10,
        EditorContext.overlay: 10,
      },
      onPressed: (context, ref, _) => splitAtPlayhead(context, ref),
    ),
    EditorTool(
      id: 'delete',
      icon: Icons.delete_outline,
      label: 'Eliminar',
      placements: const {
        EditorContext.video: 30,
        EditorContext.audio: 30,
        EditorContext.textOverlay: 30,
        EditorContext.imageOverlay: 30,
        EditorContext.overlay: 30,
      },
      enabled: (c) => c.canDelete,
      onPressed: (context, ref, _) => ref
          .read(editorProvider.notifier)
          .deleteSelected(playheadUs: ref.read(playbackPositionProvider)),
    ),
  ],
);

/// The enabled features plus the editor's own tools.
FeatureRegistry editorRegistry(WidgetRef ref) => FeatureRegistry([
  builtinEditorFeature,
  ...ref.watch(featureRegistryProvider).features,
]);

/// Splits what is selected (or the clip under the playhead) at the playhead.
Future<void> splitAtPlayhead(BuildContext context, WidgetRef ref) async {
  await ref.read(playbackProvider.notifier).pause();
  if (!context.mounted) return;
  final int positionUs = ref.read(playbackPositionProvider);
  final editorState = ref.read(editorProvider);
  final audio = editorState.audioSelected;
  final overlay = editorState.selectedOverlay;
  final clipSelected = editorState.selection is VideoSelection;
  final done = ref.read(editorProvider.notifier).splitAt(positionUs);
  if (!done) {
    showEditorMessage(
      context,
      overlay != null
          ? switch (overlay.content) {
              TextContent() =>
                'Mové el cursor dentro del texto para dividirlo.',
              ImageContent() =>
                'Mové el cursor dentro de la imagen para dividirla.',
              final content =>
                ref
                        .read(featureRegistryProvider)
                        .overlayKinds
                        .of(content)
                        ?.splitMessage ??
                    'Mové el cursor dentro del overlay para dividirlo.',
            }
          : audio
          ? 'Mové el cursor dentro del audio para dividirlo.'
          : clipSelected
          ? 'Mové el cursor dentro del clip seleccionado para dividirlo.'
          : 'Mové el cursor dentro de un clip para dividirlo.',
    );
  }
}
