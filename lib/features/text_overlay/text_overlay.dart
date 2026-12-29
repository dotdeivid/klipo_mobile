// Optional feature module: text over the video (add and edit buttons, side shortcut, timeline row).
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/).
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/features/ui/klipo_feature.dart';
import '../../editor/application/editor_controller.dart';
import '../../editor/domain/media_time.dart';
import '../../editor/application/playback_controller.dart';
import '../../editor/application/text_draft_controller.dart';
import '../../editor/domain/overlay.dart';
import '../../editor/presentation/widgets/overlay_preview_layer.dart';
import 'text_overlay_sheet.dart';

final textOverlayFeature = KlipoFeature(
  id: 'text_overlay',
  editorTools: [
    EditorTool(
      id: 'text',
      icon: Icons.title,
      label: 'Texto',
      placements: const {EditorContext.idle: 30},
      sideShortcutLabel: 'Texto',
      onPressed: (context, ref, _) => addTextOverlay(context, ref),
    ),
    EditorTool(
      id: 'edit_text',
      icon: Icons.edit_outlined,
      label: 'Editar',
      placements: const {EditorContext.textOverlay: 0},
      onPressed: (context, ref, _) => editSelectedText(context, ref),
    ),
  ],
  timelineRows: [
    TimelineRow(
      id: 'text',
      order: 20,
      kind: TimelineRowKind.text,
      icon: Icons.title,
      addLabel: 'Agregar texto',
      onAdd: addTextOverlay,
    ),
  ],
  previewLayers: [overlayPreviewLayer],
  textCreators: [TextCreator(id: 'text', add: addTextOverlay)],
);

/// Asks for a text and adds it, centered, at [startUs] (the playhead by
/// default) for the default overlay length.
Future<void> addTextOverlay(
  BuildContext context,
  WidgetRef ref, {
  TimelineUs? startUs,
}) async {
  await ref.read(playbackProvider.notifier).pause();
  if (!context.mounted) return;
  final draft = ref.read(textDraftProvider.notifier);
  final TextContent? content;
  try {
    content = await showTextOverlaySheet(
      context,
      onChanged: (c) => draft.show(TextDraft(null, c)),
    );
  } finally {
    draft.clear();
  }
  if (content == null) return;
  ref
      .read(editorProvider.notifier)
      .overlays
      .addOverlay(
        content,
        startUs: startUs ?? ref.read(playbackPositionProvider),
      );
}

/// Reopens the text sheet on the selected text and applies the change as one
/// history step.
Future<void> editSelectedText(BuildContext context, WidgetRef ref) async {
  final overlay = ref.read(editorProvider).selectedOverlay;
  final content = overlay?.content;
  if (overlay == null || content is! TextContent) return;
  await ref.read(playbackProvider.notifier).pause();
  if (!context.mounted) return;
  final draft = ref.read(textDraftProvider.notifier);
  final TextContent? edited;
  try {
    edited = await showTextOverlaySheet(
      context,
      initial: content,
      onChanged: (c) => draft.show(TextDraft(overlay.id, c)),
    );
  } finally {
    draft.clear();
  }
  if (edited == null) return;
  ref
      .read(editorProvider.notifier)
      .overlays
      .updateOverlay(overlay.id, (o) => o.copyWith(content: edited));
}
