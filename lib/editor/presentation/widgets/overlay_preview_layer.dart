// Shared by the text and picture overlay features: a tap on the preview selects
// the overlay under the finger (and opens a text's editor). Both declare it with
// the same id, so it runs once. The overlays themselves are drawn by the core
// (OverlayLayer), so a project's overlays still show with neither feature.

import 'package:material_ui/material_ui.dart';

import '../../../core/cache/cache_providers.dart';
import '../../../core/features/ui/klipo_feature.dart';
import '../../application/editor_controller.dart';
import '../../application/overlay_geometry.dart';
import '../../application/playback_controller.dart';
import '../../../core/features/ui/feature_registry.dart';

final overlayPreviewLayer = PreviewLayer(
  id: 'overlays',
  order: 10,
  builder: (context, ref, canvas) => const SizedBox.shrink(),
  onTap: (context, ref, point, canvas) {
    final editor = ref.read(editorProvider);
    final shown = overlaysAt(
      editor.project.overlays,
      ref.read(playbackPositionProvider),
    );
    for (final overlay in shown.reversed) {
      if (!overlayBoxOf(
        overlay,
        canvas,
        ref.read(cacheScopeProvider),
        kinds: ref.read(featureRegistryProvider).overlayKinds,
      ).contains(point, slop: 12)) {
        continue;
      }
      if (editor.selectedClipId != overlay.id) {
        ref.read(editorProvider.notifier).toggleSelection(overlay.id);
      }
      // An overlay with an edit tool (a text) opens its editor right away, like in other editors, if the
      // text feature is there to edit it.
      final registry = ref.read(featureRegistryProvider);
      final kind = registry.overlayKinds.of(overlay.content);
      if (kind?.editToolId case final toolId?) {
        registry
            .toolById(toolId)
            ?.onPressed(
              context,
              ref,
              EditorToolContext(
                kind: kind!.editorContext,
                idle: true,
                canDelete: true,
                selectedId: overlay.id,
                overlay: overlay,
              ),
            );
      }
      return true;
    }
    return false;
  },
);
