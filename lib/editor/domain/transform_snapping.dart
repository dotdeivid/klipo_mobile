import 'dart:math' as math;

import 'clip_transform.dart';

/// A transform after snapping, and which guides it locked onto.
class SnappedTransform {
  const SnappedTransform(
    this.transform, {
    required this.rightAngle,
    required this.centeredHorizontally,
    required this.centeredVertically,
  });

  final ClipTransform transform;

  /// Rotation locked on a multiple of 90°.
  final bool rightAngle;

  /// Centered from left to right (on the vertical center line).
  final bool centeredHorizontally;

  /// Centered from top to bottom (on the horizontal center line).
  final bool centeredVertically;
}

/// Locks [raw] onto right angles and the canvas center when it is close.
/// Distances to the center are measured in canvas pixels, so the pull feels
/// the same on any canvas size.
SnappedTransform snapTransform(
  ClipTransform raw, {
  required double canvasWidth,
  required double canvasHeight,
  double angleThresholdDegrees = 4,
  double centerThresholdPx = 10,
}) {
  final quarter = (raw.rotationDegrees / 90).round() * 90.0;
  final rightAngle =
      (raw.rotationDegrees - quarter).abs() <= angleThresholdDegrees;
  final centeredHorizontally =
      (raw.offsetX * canvasWidth).abs() <= centerThresholdPx;
  final centeredVertically =
      (raw.offsetY * canvasHeight).abs() <= centerThresholdPx;
  return SnappedTransform(
    raw.copyWith(
      rotationDegrees: normalizeDegrees(
        rightAngle ? quarter : raw.rotationDegrees,
      ),
      offsetX: centeredHorizontally ? 0 : raw.offsetX,
      offsetY: centeredVertically ? 0 : raw.offsetY,
    ),
    rightAngle: rightAngle,
    centeredHorizontally: centeredHorizontally,
    centeredVertically: centeredVertically,
  );
}

/// Same angle in (-180°, 180°].
double normalizeDegrees(double degrees) {
  final turned = degrees % 360;
  return turned > 180 ? turned - 360 : turned;
}

/// Radians of [degrees], for drawing.
double degreesToRadians(double degrees) => degrees * math.pi / 180;
