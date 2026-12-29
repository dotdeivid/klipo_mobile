import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/features/ui/klipo_feature.dart' show EditorContext;
import '../../core/features/ui/overlay_kind.dart';
import '../application/overlay_text_layout.dart';
import '../domain/overlay.dart';
import 'timeline/thumbnail_tile.dart';
import 'timeline/timeline_constants.dart';
import 'timeline/widgets/repeated_thumbnail.dart';

/// Texts as an overlay kind: the core draws, measures and labels them, so the
/// editor handles them like any kind a feature adds. Saving and exporting are
/// the core's own (`OverlayCodec`, `TextOverlayExporter`).
final textOverlayKind = OverlayKind<TextContent>(
  icon: Icons.title,
  splitMessage: 'Mové el cursor dentro del texto para dividirlo.',
  editorContext: EditorContext.textOverlay,
  editToolId: 'edit_text',
  followsPlayback: false,
  chipLabel: (content) => content.text.replaceAll('\n', ' '),
  measure: (content, canvas, scale, caches) =>
      OverlayTextLayouts.of(caches)
          .measure(content, content.sizeFraction * canvas.height * scale),
  preview: (context, args) => CustomPaint(
    size: args.size,
    painter: OverlayTextPainter(
      args.content,
      args.content.sizeFraction * args.canvas.height * args.scale,
      OverlayTextLayouts.of(args.caches),
    ),
  ),
);

/// Pictures as an overlay kind (see [textOverlayKind]); the timeline chip
/// shows the picture repeated instead of an icon and a label.
final imageOverlayKind = OverlayKind<ImageContent>(
  icon: Icons.image_outlined,
  splitMessage: 'Mové el cursor dentro de la imagen para dividirla.',
  editorContext: EditorContext.imageOverlay,
  followsPlayback: false,
  chipLabel: (content) => 'Imagen',
  chipFill: (context, content) => RepeatedThumbnail(
    uri: content.sourceUri,
    minShortEdgePx:
        (TimelineMetrics.overlayLaneHeight *
                MediaQuery.devicePixelRatioOf(context))
            .ceil(),
  ),
  measure: (content, canvas, scale, caches) {
    final width = content.baseWidthFraction * canvas.width * scale;
    return Size(width, width / content.aspectRatio);
  },
  preview: (context, args) => ThumbnailTile(
    uri: args.content.sourceUri,
    timeUs: 0,
    minShortEdgePx: _previewEdgePx(
      math.min(args.size.width, args.size.height) *
          MediaQuery.devicePixelRatioOf(context),
    ),
    exact: false,
  ),
);

/// The kinds the core itself provides.
final coreOverlayKinds = <OverlayKind>[textOverlayKind, imageOverlayKind];

/// The thumbnail short edge to ask for an overlay drawn [pixels] wide on
/// screen: the next of a few sizes, so zooming an overlay does not request a
/// new picture at every step.
int _previewEdgePx(double pixels) {
  for (final edge in const [256, 512]) {
    if (pixels <= edge) return edge;
  }
  return 1024;
}
