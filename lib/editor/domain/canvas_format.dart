/// Shape of the frame the project is composed on.
enum CanvasFormat {
  /// Follows the shape of the video, so it can be exported without
  /// re-encoding.
  original(0, 0),
  portrait9x16(9, 16),
  landscape16x9(16, 9),
  square(1, 1),
  portrait4x5(4, 5),
  portrait3x4(3, 4),
  landscape4x3(4, 3);

  const CanvasFormat(this.aspectWidth, this.aspectHeight);

  /// Proportions of the frame; both 0 for [original].
  final int aspectWidth;
  final int aspectHeight;

  /// Width / height, or null when it follows the video.
  double? get aspectRatio =>
      this == original ? null : aspectWidth / aspectHeight;
}
