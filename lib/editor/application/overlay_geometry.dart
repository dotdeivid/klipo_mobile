import 'dart:math' as math;
import 'dart:ui';

import '../domain/overlay.dart';
import 'lyrics_layout.dart';
import 'overlay_text_layout.dart';

/// Where an overlay is drawn on a canvas of some size: its [center] in
/// canvas pixels, its displayed [size] (placement scale included) and its
/// clockwise [rotationRadians] around the center.
class OverlayBox {
  const OverlayBox({
    required this.center,
    required this.size,
    required this.rotationRadians,
  });

  final Offset center;
  final Size size;
  final double rotationRadians;

  /// Whether [point] (canvas pixels) is inside the box, which is first
  /// grown by [slop] on every side to make small ones easy to hit.
  bool contains(Offset point, {double slop = 0}) {
    final offset = point - center;
    final cos = math.cos(-rotationRadians);
    final sin = math.sin(-rotationRadians);
    final x = offset.dx * cos - offset.dy * sin;
    final y = offset.dx * sin + offset.dy * cos;
    return x.abs() <= size.width / 2 + slop &&
        y.abs() <= size.height / 2 + slop;
  }
}

/// The box of [overlay] on a canvas of [canvas] pixels, as the export
/// composes it: text and lyrics at `sizeFraction * height * scale` of font
/// size (lyrics in a box that fits their tallest line), a
/// picture `baseWidthFraction * width * scale` wide.
OverlayBox overlayBoxOf(
  Overlay overlay,
  Size canvas, {
  OverlayPlacement? placement,
}) {
  final at = placement ?? overlay.placement;
  final Size size;
  switch (overlay.content) {
    case TextContent content:
      size = OverlayTextLayout.measure(
        content,
        content.sizeFraction * canvas.height * at.scale,
      );
    case LyricsContent content:
      size = LyricsLayout.of(content)
          .sizeAt(content.sizeFraction * canvas.height * at.scale);
    case ImageContent content:
      final width = content.baseWidthFraction * canvas.width * at.scale;
      size = Size(width, width / content.aspectRatio);
  }
  return OverlayBox(
    center: Offset(at.centerX * canvas.width, at.centerY * canvas.height),
    size: size,
    rotationRadians: at.rotationDegrees * math.pi / 180,
  );
}

/// The overlays showing at timeline [positionUs], in draw order (pictures
/// under texts, the topmost last).
List<Overlay> overlaysAt(List<Overlay> overlays, int positionUs) => [
  for (final overlay in inDrawOrder(overlays))
    if (overlay.startUs <= positionUs && positionUs < overlay.endUs) overlay,
];
