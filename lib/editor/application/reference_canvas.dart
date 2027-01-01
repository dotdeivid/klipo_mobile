import 'dart:math' as math;
import 'dart:ui';

/// Pixels sizes are told in: the canvas counts [shortSidePx] on its short
/// side, whatever size it is drawn or exported at. A reference to compare
/// and repeat sizes; it does not change the export.
abstract final class ReferenceCanvas {
  static const shortSidePx = 1080;

  /// [size] on a canvas drawn at [canvas] pixels, in reference pixels.
  static Size of(Size size, Size canvas) {
    final shortSide = math.min(canvas.width, canvas.height);
    if (shortSide <= 0) return Size.zero;
    return size * (shortSidePx / shortSide);
  }

  /// The canvas of [aspectRatio] (width / height) in reference pixels.
  static Size sized(double aspectRatio) => aspectRatio >= 1
      ? Size(shortSidePx * aspectRatio, shortSidePx.toDouble())
      : Size(shortSidePx.toDouble(), shortSidePx / aspectRatio);

  /// A clip of [aspectRatio] (width / height, as displayed) fitted inside
  /// [canvas], as the preview and the export place it before its transform.
  static Size fit(double aspectRatio, Size canvas) =>
      canvas.aspectRatio > aspectRatio
      ? Size(canvas.height * aspectRatio, canvas.height)
      : Size(canvas.width, canvas.width / aspectRatio);

  /// `W×H px`, rounded.
  static String label(Size size) =>
      '${size.width.round()}×${size.height.round()} px';
}
