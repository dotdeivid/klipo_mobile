import 'dart:ui' show Rect, Size;

import '../core/features/contracts/overlay_export.dart';
import '../editor/application/overlay_text_layout.dart';
import '../editor/domain/overlay.dart';
import 'overlay_motion_scene.dart';
import 'sprite_export.dart';

/// The export of a still overlay with a motion: the scene the preview draws,
/// over one rendered piece. [pieceSize] is the piece's size in pixels,
/// [pieceWidthFraction] its width at scale 1 as a fraction of the canvas
/// width, [letters] its reveal rectangles (for the letters effect) and
/// [renderPiece] writes the piece and returns its path. The scene's bitmap is
/// the piece's box grown to hold slides and zooms, so the overlay's width
/// grows with it. Null when nothing shows.
Future<OverlayExport?> motionOverlayExport({
  required Overlay overlay,
  required Size pieceSize,
  required double pieceWidthFraction,
  required Future<String> Function() renderPiece,
  List<Rect> letters = const [],
}) async {
  OverlayMotionScene build(double pieceScale) => overlayMotionScene(
    motion: overlay.motion,
    durationUs: overlay.durationUs.us,
    letters: letters,
    pieceScale: pieceScale,
  );
  var built = build(1);
  // The bitmap is capped like any overlay PNG: the piece is drawn smaller
  // inside it instead, so the geometry matches the preview.
  final shrink = overlayPngScale(built.boxOf(pieceSize));
  if (shrink < 1) built = build(shrink);
  final box = built.boxOf(pieceSize) * shrink;
  final scene = await spriteSceneExport(
    scene: built.scene,
    overlayStartUs: overlay.startUs.us,
    overlayEndUs: overlay.endUs.us,
    timelineAt: (elapsedUs) => overlay.startUs.us + elapsedUs,
    size: Size(box.width.ceilToDouble(), box.height.ceilToDouble()),
    renderPiece: (_) => renderPiece(),
  );
  if (scene == null) return null;
  return OverlayExport(
    scene: scene,
    baseWidthFraction:
        pieceWidthFraction * scene.width / (pieceSize.width * shrink),
  );
}
