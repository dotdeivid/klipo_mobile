import 'package:material_ui/material_ui.dart';

import '../../core/features/contracts/overlay_content_codec.dart';
import '../../core/features/contracts/overlay_export.dart';
import '../../core/features/ui/klipo_feature.dart' show EditorContext;
import '../../core/features/ui/overlay_kind.dart';
import '../../editor/application/overlay_text_layout.dart' show overlayPngScale;
import '../../editor/presentation/timeline/timeline_constants.dart';
import '../../overlays/lottie_piece.dart';
import '../../overlays/overlay_motion_export.dart';
import 'domain/sticker_content.dart';
import 'sticker_chip_fill.dart';
import 'sticker_view.dart';

/// How [StickerContent] is saved: the `type: sticker` overlays of the
/// project files.
final _codepointPattern = RegExp(r'^[0-9a-f]+(_[0-9a-f]+)*$');

final stickerCodec = OverlayContentCodec<StickerContent>(
  type: 'sticker',
  decode: (json) {
    final codepoint = json['codepoint'] as String;
    // Only a file name of the catalog: hex code points joined by '_'.
    if (!_codepointPattern.hasMatch(codepoint)) {
      throw FormatException('Invalid sticker codepoint', codepoint);
    }
    return StickerContent(codepoint, offsetUs: json['offsetUs'] as int? ?? 0);
  },
  // The offset is saved only once a cut sets it: older projects stay as is.
  encode: (content) => {
    'codepoint': content.codepoint,
    if (content.offsetUs != 0) 'offsetUs': content.offsetUs,
  },
);

/// What the core needs to save, measure, draw, label and export a sticker.
/// It acts as a picture of the editor (same tools), over its own piece.
final stickerOverlayKind = OverlayKind<StickerContent>(
  codec: stickerCodec,
  icon: Icons.emoji_emotions_outlined,
  splitMessage: 'Mové el cursor dentro del sticker para dividirlo.',
  editorContext: EditorContext.imageOverlay,
  chipLabel: (content) => 'Sticker',
  chipFill: (context, content) => StickerChipFill(
    content: content,
    sidePx:
        (TimelineMetrics.overlayLaneHeight *
                MediaQuery.devicePixelRatioOf(context))
            .ceil(),
  ),
  measure: (content, canvas, scale, caches) {
    final width = StickerContent.baseWidthFraction * canvas.width * scale;
    return Size(width, width);
  },
  preview: (context, args) => StickerView(
    content: args.content,
    elapsedUs:
        (args.positionUs - args.overlay.startUs).us + args.content.offsetUs,
  ),
  exporter: (ref) => FunctionOverlayExporter<StickerContent>(_export),
);

/// A sticker is the animated piece of a scene (its entry and exit effects
/// move it, see `motionOverlayExport`); without effects it is a scene of one
/// still sprite. Drawn as large as it shows when enlarged, at most 3x its box.
Future<OverlayExport?> _export(OverlayExportArgs<StickerContent> args) {
  final enlarge = args.overlay.placement.scale.clamp(1.0, 3.0);
  var side = StickerContent.baseWidthFraction * args.canvasPx.width * enlarge;
  side *= overlayPngScale(Size(side, side));
  final pixels = side.ceil().clamp(1, 1 << 14);
  return motionOverlayExport(
    overlay: args.overlay,
    pieceSize: Size(pixels.toDouble(), pixels.toDouble()),
    pieceWidthFraction: StickerContent.baseWidthFraction,
    renderPiece: () async {
      return lottiePieceRef(
        args.content.asset,
        pixels,
        pixels,
        offsetUs: args.content.offsetUs,
      );
    },
  );
}
