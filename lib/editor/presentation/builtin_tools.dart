import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/features/ui/feature_registry.dart';
import '../../core/features/ui/klipo_feature.dart';
import '../application/editor_controller.dart';
import '../application/playback_controller.dart';
import 'core_overlay_kinds.dart';
import 'editor_actions.dart';
import 'widgets/size_panel.dart';
import 'widgets/sync_panel.dart';
import 'widgets/overlay_preview_layer.dart';

/// What is part of the editor itself: the add video, split and delete tools
/// and the text and picture overlay kinds. It is registered first in the
/// registry of the app (see main.dart) and is never turned off.
final builtinEditorFeature = KlipoFeature(
  id: 'core',
  overlayKinds: coreOverlayKinds,
  // The core draws every overlay, so it also selects them on a tap, whatever
  // features are on.
  previewLayers: [overlayPreviewLayer],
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
      id: 'size',
      icon: Icons.aspect_ratio,
      label: 'Tamaño',
      // Types the size of the element: a percentage or reference pixels.
      placements: const {
        EditorContext.video: 12,
        EditorContext.textOverlay: 12,
        EditorContext.imageOverlay: 12,
        EditorContext.overlay: 12,
      },
      onPressed: (context, ref, tool) => showSizePanel(
        context,
        ref,
        overlayId: tool.overlay?.id,
        clipId: tool.overlay == null ? tool.clip?.id : null,
      ),
    ),
    EditorTool(
      id: 'sync_linked',
      icon: Icons.sync,
      label: 'Sincronizar',
      // On lyrics or captions (LRC): picks an element with sound and the
      // text, then puts the text over it, locked to it.
      placements: const {EditorContext.overlay: 2},
      visible: (c) => c.overlay?.content.canLinkAudio ?? false,
      onPressed: (context, ref, tool) => showSyncPanel(
        context,
        soundId: tool.overlay?.content.linkedAudioId,
        overlayId: tool.overlay?.id,
      ),
    ),
    EditorTool(
      id: 'lock_linked',
      icon: Icons.lock_open,
      label: 'Bloquear',
      // An audio with its lyrics or captions, or one of those: locked, they
      // move together.
      placements: const {
        EditorContext.audio: 37,
        EditorContext.video: 37,
        EditorContext.textOverlay: 25,
        EditorContext.imageOverlay: 25,
        EditorContext.overlay: 25,
      },
      visible: (c) =>
          c.linkedOverlays.isNotEmpty ||
          c.overlay?.content.linkedAudioId != null,
      iconFor: (c) => _linkedLocked(c) ? Icons.lock : Icons.lock_open,
      labelFor: (c) => _linkedLocked(c) ? 'Desbloquear' : 'Bloquear',
      onPressed: (context, ref, tool) {
        final editor = ref.read(editorProvider.notifier);
        final locked = !_linkedLocked(tool);
        if (tool.overlay case final overlay?) {
          editor.overlays.setLockedToAudio(overlay.id, locked);
        } else if (tool.selectedId case final id?) {
          editor.audios.setLinkedLocked(id, locked);
        }
      },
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
          .clips
          .deleteSelected(playheadUs: ref.read(playbackPositionProvider)),
    ),
  ],
);

/// The selected overlay is locked to its audio, or every overlay of the
/// selected audio is.
bool _linkedLocked(EditorToolContext c) => switch (c.overlay) {
  final overlay? => overlay.content.lockedToAudio,
  null =>
    c.linkedOverlays.isNotEmpty &&
        c.linkedOverlays.every((o) => o.content.lockedToAudio),
};

/// Splits what is selected (or the clip under the playhead) at the playhead.
Future<void> splitAtPlayhead(BuildContext context, WidgetRef ref) async {
  await ref.read(playbackProvider.notifier).pause();
  if (!context.mounted) return;
  final positionUs = ref.read(playbackPositionProvider);
  final editorState = ref.read(editorProvider);
  final audio = editorState.audioSelected;
  final overlay = editorState.selectedOverlay;
  final clipSelected = editorState.selection is VideoSelection;
  final done = ref.read(editorProvider.notifier).clips.splitAt(positionUs);
  if (!done) {
    showEditorMessage(
      context,
      overlay != null
          ? ref
                    .read(featureRegistryProvider)
                    .overlayKinds
                    .of(overlay.content)
                    ?.splitMessage ??
                'Mové el cursor dentro del overlay para dividirlo.'
          : audio
          ? 'Mové el cursor dentro del audio para dividirlo.'
          : clipSelected
          ? 'Mové el cursor dentro del clip seleccionado para dividirlo.'
          : 'Mové el cursor dentro de un clip para dividirlo.',
    );
  }
}
