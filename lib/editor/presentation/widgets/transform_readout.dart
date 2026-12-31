import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../application/reference_canvas.dart';

/// What a gesture changed, for the readout: when the scale moved from
/// [baseScale], the size as a percentage of the element's own size and its
/// [size] in reference pixels (see [ReferenceCanvas]); the angle in degrees
/// (-180 to 180) when the rotation moved from [baseDegrees]. Empty while
/// the element only moves.
List<String> transformReadoutLines({
  required double baseScale,
  required double baseDegrees,
  required double scale,
  required double degrees,
  required Size size,
}) => [
  if (scale != baseScale) ...[
    '${(scale * 100).round()}%',
    ReferenceCanvas.label(size),
  ],
  if (degrees != baseDegrees) '${_signedDegrees(degrees).round()}°',
];

double _signedDegrees(double degrees) {
  final turned = degrees % 360;
  return turned > 180 ? turned - 360 : turned;
}

/// The upright box around a box of [size] centered at [center] and turned
/// by [radians].
Rect turnedBounds(Offset center, Size size, double radians) {
  final cos = math.cos(radians).abs();
  final sin = math.sin(radians).abs();
  final halfWidth = (size.width * cos + size.height * sin) / 2;
  final halfHeight = (size.width * sin + size.height * cos) / 2;
  return Rect.fromCenter(
    center: center,
    width: halfWidth * 2,
    height: halfHeight * 2,
  );
}

/// A small label with [lines] at the top left corner of [bounds] (an
/// element on the preview canvas), kept inside the canvas. Shows nothing
/// without lines.
class TransformReadout extends StatelessWidget {
  const TransformReadout({
    required this.bounds,
    required this.lines,
    super.key,
  });

  final Rect bounds;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    if (lines.isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      child: CustomSingleChildLayout(
        delegate: _CornerLayout(bounds),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            child: Text(
              lines.join('  '),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: Colors.white,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Puts the label just above the top left corner of the element, or just
/// inside it when there is no room above, never past the canvas edges.
class _CornerLayout extends SingleChildLayoutDelegate {
  const _CornerLayout(this.bounds);

  final Rect bounds;

  static const _gap = 4.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final above = bounds.top - childSize.height - _gap;
    final top = above >= 0 ? above : bounds.top + _gap;
    return Offset(
      bounds.left.clamp(0, math.max(0, size.width - childSize.width)),
      top.clamp(0, math.max(0, size.height - childSize.height)),
    );
  }

  @override
  bool shouldRelayout(_CornerLayout old) => old.bounds != bounds;
}
