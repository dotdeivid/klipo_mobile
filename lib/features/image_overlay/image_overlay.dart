// Optional feature module: pictures over the video (add button, side shortcut, timeline row).
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/).
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/failure_messages.dart';
import '../../core/features/ui/klipo_feature.dart';
import '../../editor/application/editor_controller.dart';
import '../../editor/application/playback_controller.dart';
import '../../editor/application/video_import.dart';
import '../../editor/domain/overlay.dart';
import '../../editor/presentation/editor_actions.dart';
import '../../export/domain/export_failure.dart';
import '../../editor/presentation/widgets/overlay_preview_layer.dart';

final imageOverlayFeature = KlipoFeature(
  id: 'image_overlay',
  editorTools: [
    EditorTool(
      id: 'image',
      icon: Icons.image_outlined,
      label: 'Imagen',
      placements: const {EditorContext.idle: 40},
      sideShortcutLabel: 'Imagen',
      onPressed: (context, ref, _) => addImageOverlay(context, ref),
    ),
  ],
  timelineRows: [
    TimelineRow(
      id: 'image',
      order: 30,
      kind: TimelineRowKind.image,
      icon: Icons.image_outlined,
      addLabel: 'Agregar imagen',
      onAdd: addImageOverlay,
    ),
  ],
  previewLayers: [overlayPreviewLayer],
);

/// Picks a picture and adds it, centered, at the playhead.
Future<void> addImageOverlay(BuildContext context, WidgetRef ref) async {
  await ref.read(playbackProvider.notifier).pause();
  try {
    final imported = await ref.read(videoImporterProvider).pickOne();
    if (imported == null || imported.clips.isEmpty) return;
    final picture = imported.clips.first;
    if (!picture.isImage) {
      if (!context.mounted) return;
      showEditorMessage(context, 'Elegí una imagen, no un video.');
      return;
    }
    ref
        .read(editorProvider.notifier)
        .overlays
        .addOverlay(
          ImageContent(
            sourceUri: picture.sourceUri,
            aspectRatio: picture.sourceAspectRatio,
          ),
          startUs: ref.read(playbackPositionProvider),
        );
  } on EngineFailure catch (failure) {
    if (!context.mounted) return;
    showEditorMessage(context, failureMessage(failure));
  }
}
