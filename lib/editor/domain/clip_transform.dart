/// How a clip is placed on the canvas, on top of being fitted and centered.
///
/// Offsets are fractions of the canvas size (0.5 moves it half the canvas
/// width to the right); positive [rotationDegrees] turn it clockwise.
class ClipTransform {
  const ClipTransform({
    this.scale = 1,
    this.rotationDegrees = 0,
    this.offsetX = 0,
    this.offsetY = 0,
  });

  static const identity = ClipTransform();

  final double scale;
  final double rotationDegrees;
  final double offsetX;
  final double offsetY;

  bool get isIdentity => this == identity;

  ClipTransform copyWith({
    double? scale,
    double? rotationDegrees,
    double? offsetX,
    double? offsetY,
  }) => ClipTransform(
    scale: scale ?? this.scale,
    rotationDegrees: rotationDegrees ?? this.rotationDegrees,
    offsetX: offsetX ?? this.offsetX,
    offsetY: offsetY ?? this.offsetY,
  );

  @override
  bool operator ==(Object other) =>
      other is ClipTransform &&
      other.scale == scale &&
      other.rotationDegrees == rotationDegrees &&
      other.offsetX == offsetX &&
      other.offsetY == offsetY;

  @override
  int get hashCode => Object.hash(scale, rotationDegrees, offsetX, offsetY);

  @override
  String toString() =>
      'ClipTransform(x$scale, $rotationDegrees°, $offsetX, $offsetY)';
}
