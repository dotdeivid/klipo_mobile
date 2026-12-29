import 'dart:math' as math;
import 'dart:ui';

import '../../core/cache/cache_scope.dart';
import '../../core/features/overlay_kind.dart';
import '../domain/overlay.dart';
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
/// composes it: text at `sizeFraction * height * scale` of font size, a
/// picture `baseWidthFraction * width * scale` wide, and any other content as
/// its kind in [kinds] measures it (empty when nobody registered it). Text
/// layouts come from [caches].
OverlayBox overlayBoxOf(
  Overlay overlay,
  Size canvas,
  CacheScope caches, {
  OverlayPlacement? placement,
  OverlayKinds kinds = OverlayKinds.none,
}) {
  final at = placement ?? overlay.placement;
  final Size size;
  switch (overlay.content) {
    case TextContent content:
      size = OverlayTextLayouts.of(caches)
          .measure(content, content.sizeFraction * canvas.height * at.scale);
    case ImageContent content:
      final width = content.baseWidthFraction * canvas.width * at.scale;
      size = Size(width, width / content.aspectRatio);
    case final content:
      size =
          kinds.of(content)?.sizeOf(content, canvas, at.scale, caches) ??
          Size.zero;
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
