import '../../../editor/domain/clip.dart';
import '../../../editor/domain/overlay.dart';

/// An animated Noto emoji sticker, named by its [codepoint] (the file name in
/// assets/stickers/noto, e.g. `1f600`). Its box is square.
class StickerContent extends OverlayContent {
  const StickerContent(this.codepoint, {this.offsetUs = 0});

  /// Width, as a fraction of the canvas width, a sticker has at scale 1.
  static const baseWidthFraction = 0.3;

  final String codepoint;

  /// How far into its loop the animation is when the overlay starts: a split
  /// or start-trimmed part continues the loop where the cut left it.
  final int offsetUs;

  /// The Lottie file of the sticker.
  String get asset => 'assets/stickers/noto/$codepoint.json';

  @override
  StickerContent advancedBy(TimelineUs delta) =>
      StickerContent(codepoint, offsetUs: offsetUs + delta.us);

  @override
  String get rowKind => OverlayRows.image;

  /// With the pictures, below the texts.
  @override
  int get drawLayer => 0;

  @override
  bool operator ==(Object other) =>
      other is StickerContent &&
      other.codepoint == codepoint &&
      other.offsetUs == offsetUs;

  @override
  int get hashCode => Object.hash(codepoint, offsetUs);
}
