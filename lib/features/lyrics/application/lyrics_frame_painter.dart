import 'package:flutter/rendering.dart';

import '../../../overlays/sprite_scene.dart';
import '../domain/lyrics_content.dart';
import 'lyrics_caches.dart';
import 'lyrics_layout.dart';

/// Paints [frame] of a lyrics overlay at [fontSize] into its box; repaints
/// only when what is shown changes.
class LyricsOverlayPainter extends CustomPainter {
  const LyricsOverlayPainter(
    this.content,
    this.frame,
    this.fontSize,
    this.caches,
  );

  final LyricsContent content;
  final LyricsCaches caches;
  final SpriteFrame? frame;
  final double fontSize;

  @override
  void paint(Canvas canvas, Size size) {
    final shown = frame;
    if (shown == null) return;
    paintLyricsFrame(canvas, caches.layoutOf(content), shown, fontSize);
  }

  @override
  bool shouldRepaint(LyricsOverlayPainter old) =>
      old.frame != frame ||
      old.content != content ||
      old.fontSize != fontSize ||
      old.caches != caches;
}

/// Paints [frame] at [fontSize] with the box's top left at the origin,
/// clipped to the box (the export's bitmap is the box). The native
/// compositor draws the same poses (SpriteBitmapOverlay.kt).
void paintLyricsFrame(
  Canvas canvas,
  LyricsLayout layout,
  SpriteFrame frame,
  double fontSize,
) {
  final box = layout.size;
  canvas.save();
  canvas.scale(fontSize / LyricsLayout.referenceFontSize);
  canvas.clipRect(Offset.zero & box);
  for (final sprite in frame.sprites) {
    final piece = layout.pieceSize(sprite.piece);
    final pose = sprite.pose;
    canvas.save();
    canvas.translate(pose.cx * box.width, pose.cy * box.height);
    canvas.scale(pose.sx, pose.sy);
    canvas.translate(-piece.width / 2, -piece.height / 2);
    var bounds = Offset.zero & piece;
    if (sprite.clip.isNotEmpty) {
      final clip = Path();
      for (final r in sprite.clip) {
        clip.addRect(
          Rect.fromLTRB(
            r.left * piece.width,
            r.top * piece.height,
            r.right * piece.width,
            r.bottom * piece.height,
          ),
        );
      }
      canvas.clipPath(clip);
      bounds = bounds.intersect(clip.getBounds());
    }
    // The fading layer covers only what shows (e.g. one word of a line).
    if (pose.alpha < 1) {
      canvas.saveLayer(
        bounds,
        Paint()..color = Color.fromRGBO(0, 0, 0, pose.alpha),
      );
    }
    layout.paintPiece(canvas, sprite.piece);
    if (pose.alpha < 1) canvas.restore();
    canvas.restore();
  }
  canvas.restore();
}
