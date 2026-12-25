/// Generic font families an overlay text can use: every one exists on
/// Android and can be drawn by Flutter, so preview and export match.
enum OverlayFont {
  sansSerif('sans-serif'),
  serif('serif'),
  monospace('monospace'),
  cursive('cursive');

  const OverlayFont(this.family);

  /// Family name understood by the platform's font matcher.
  final String family;
}

/// What an [Overlay] shows.
sealed class OverlayContent {
  const OverlayContent();
}

/// Text (emojis are plain text). [sizeFraction] is the font size as a
/// fraction of the canvas height; [color] and [background] are ARGB ints, the
/// background box is optional.
class TextContent extends OverlayContent {
  const TextContent({
    required this.text,
    this.font = OverlayFont.sansSerif,
    this.sizeFraction = defaultSizeFraction,
    this.color = 0xFFFFFFFF,
    this.background,
  });

  static const defaultSizeFraction = 0.06;

  final String text;
  final OverlayFont font;
  final double sizeFraction;
  final int color;
  final int? background;

  TextContent copyWith({
    String? text,
    OverlayFont? font,
    double? sizeFraction,
    int? color,
    int? background,
    bool clearBackground = false,
  }) => TextContent(
    text: text ?? this.text,
    font: font ?? this.font,
    sizeFraction: sizeFraction ?? this.sizeFraction,
    color: color ?? this.color,
    background: clearBackground ? null : background ?? this.background,
  );

  @override
  bool operator ==(Object other) =>
      other is TextContent &&
      other.text == text &&
      other.font == font &&
      other.sizeFraction == sizeFraction &&
      other.color == color &&
      other.background == background;

  @override
  int get hashCode => Object.hash(text, font, sizeFraction, color, background);
}

/// A still picture (a sticker) read from [sourceUri].
class ImageContent extends OverlayContent {
  const ImageContent({required this.sourceUri, required this.aspectRatio});

  final String sourceUri;

  /// Width / height of the picture as displayed.
  final double aspectRatio;

  /// Width, as a fraction of the canvas width, a picture has at scale 1: its
  /// long side measures [baseLongSideFraction] of the canvas width.
  double get baseWidthFraction => aspectRatio >= 1
      ? baseLongSideFraction
      : baseLongSideFraction * aspectRatio;

  static const baseLongSideFraction = 0.4;

  @override
  bool operator ==(Object other) =>
      other is ImageContent &&
      other.sourceUri == sourceUri &&
      other.aspectRatio == aspectRatio;

  @override
  int get hashCode => Object.hash(sourceUri, aspectRatio);
}

/// Where an overlay sits on the canvas: its center as fractions of the canvas
/// width (x) and height (y), measured from the top left; [scale] over its
/// natural size; clockwise [rotationDegrees] around its center.
class OverlayPlacement {
  const OverlayPlacement({
    this.centerX = 0.5,
    this.centerY = 0.5,
    this.scale = 1,
    this.rotationDegrees = 0,
  });

  final double centerX;
  final double centerY;
  final double scale;
  final double rotationDegrees;

  OverlayPlacement copyWith({
    double? centerX,
    double? centerY,
    double? scale,
    double? rotationDegrees,
  }) => OverlayPlacement(
    centerX: centerX ?? this.centerX,
    centerY: centerY ?? this.centerY,
    scale: scale ?? this.scale,
    rotationDegrees: rotationDegrees ?? this.rotationDegrees,
  );

  @override
  bool operator ==(Object other) =>
      other is OverlayPlacement &&
      other.centerX == centerX &&
      other.centerY == centerY &&
      other.scale == scale &&
      other.rotationDegrees == rotationDegrees;

  @override
  int get hashCode => Object.hash(centerX, centerY, scale, rotationDegrees);
}

/// A text or picture drawn over the video from [startUs] for [durationUs] of
/// the timeline. Overlays may overlap in time; the project's list order is
/// the draw order (later on top). Immutable.
class Overlay {
  Overlay({
    required this.id,
    required this.content,
    required this.startUs,
    required this.durationUs,
    this.placement = const OverlayPlacement(),
  }) {
    if (startUs < 0 || durationUs <= 0) {
      throw ArgumentError('Invalid overlay range $startUs + $durationUs');
    }
  }

  final String id;
  final OverlayContent content;
  final int startUs;
  final int durationUs;
  final OverlayPlacement placement;

  int get endUs => startUs + durationUs;

  Overlay copyWith({
    String? id,
    OverlayContent? content,
    int? startUs,
    int? durationUs,
    OverlayPlacement? placement,
  }) => Overlay(
    id: id ?? this.id,
    content: content ?? this.content,
    startUs: startUs ?? this.startUs,
    durationUs: durationUs ?? this.durationUs,
    placement: placement ?? this.placement,
  );

  @override
  bool operator ==(Object other) =>
      other is Overlay &&
      other.id == id &&
      other.content == content &&
      other.startUs == startUs &&
      other.durationUs == durationUs &&
      other.placement == placement;

  @override
  int get hashCode => Object.hash(id, content, startUs, durationUs, placement);
}

/// Whether [overlay] is a picture (otherwise a text).
bool isImageOverlay(Overlay overlay) => overlay.content is ImageContent;

/// [overlays] in the order they are painted, hit-tested (last = topmost) and
/// exported: pictures first, then texts, each group keeping the list order.
/// Texts therefore always sit over pictures.
List<Overlay> inDrawOrder(List<Overlay> overlays) => [
  for (final overlay in overlays)
    if (isImageOverlay(overlay)) overlay,
  for (final overlay in overlays)
    if (!isImageOverlay(overlay)) overlay,
];
