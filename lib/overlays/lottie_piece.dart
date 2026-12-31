/// A scene piece that is an animated Lottie asset instead of a PNG file: the
/// export names it as `lottie:<width>x<height>:<asset path>` where the size is
/// the piece's natural size in pixels, and the engine draws the animation's
/// frame for each presentation time (see LottiePiece.kt). [offsetUs], when
/// not 0, follows as `@<offsetUs>`: where in its loop the animation starts.
String lottiePieceRef(
  String assetPath,
  int width,
  int height, {
  int offsetUs = 0,
}) => 'lottie:${width}x$height:$assetPath${offsetUs == 0 ? '' : '@$offsetUs'}';
