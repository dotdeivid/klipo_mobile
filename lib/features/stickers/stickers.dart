// Optional feature module: animated Noto emoji stickers over the video (a
// library to pick from, looping for as long as the overlay lasts).
//
// The core only knows the `KlipoFeature` contributions (lib/core/features/).
// To remove this module: delete this folder and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=<id>.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../editor/application/editor_controller.dart';
import '../../editor/application/playback_controller.dart';
import 'domain/sticker_content.dart';
import 'sticker_picker.dart';
import 'stickers_overlay_kind.dart';

import '../../core/features/ui/klipo_feature.dart';

final stickersFeature = KlipoFeature(
  id: 'stickers',
  overlayKinds: [stickerOverlayKind],
  editorTools: [
    EditorTool(
      id: 'stickers',
      icon: Icons.emoji_emotions_outlined,
      label: 'Stickers',
      placements: const {EditorContext.idle: 45},
      sideShortcutLabel: 'Stickers',
      onPressed: (context, ref, _) => addSticker(context, ref),
    ),
  ],
  // Stickers live in the picture row: declared here too (the picture
  // feature's wins when both are on), so they show without it.
  timelineRows: [
    TimelineRow(
      id: 'image',
      order: 30,
      kind: TimelineRowKind.image,
      icon: Icons.emoji_emotions_outlined,
      addLabel: 'Agregar sticker',
      onAdd: addSticker,
    ),
  ],
);

/// Opens the library and adds the chosen sticker, centered, at the playhead.
Future<void> addSticker(BuildContext context, WidgetRef ref) async {
  await ref.read(playbackProvider.notifier).pause();
  if (!context.mounted) return;
  final codepoint = await showStickerPicker(context);
  if (codepoint == null) return;
  ref
      .read(editorProvider.notifier)
      .overlays
      .addOverlay(
        StickerContent(codepoint),
        startUs: ref.read(playbackPositionProvider),
      );
}
