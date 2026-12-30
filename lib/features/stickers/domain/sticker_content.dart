import '../../../editor/domain/overlay.dart';

/// An animated Noto emoji sticker, named by its [codepoint] (the file name in
/// assets/stickers/noto, e.g. `1f600`). Its box is square.
class StickerContent extends OverlayContent {
  const StickerContent(this.codepoint);

  /// Width, as a fraction of the canvas width, a sticker has at scale 1.
  static const baseWidthFraction = 0.3;

  final String codepoint;

  /// The Lottie file of the sticker.
  String get asset => 'assets/stickers/noto/$codepoint.json';

  @override
  String get rowKind => OverlayRows.image;

  @override
  bool operator ==(Object other) =>
      other is StickerContent && other.codepoint == codepoint;

  @override
  int get hashCode => codepoint.hashCode;
}
