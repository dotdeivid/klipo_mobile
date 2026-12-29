import 'lrc_parser.dart';
import 'lyrics.dart';

/// Families of [OverlayFont], for browsing them.
enum OverlayFontGroup {
  basic,
  modern,
  futuristic,
  comic,
  elegant,
  handwriting,
  retro,
}

/// Fonts an overlay text can use. The basic ones are Android's generic
/// families; the rest ship with the app (open licenses, in assets/fonts), so
/// Flutter draws the same glyphs in the preview and in the exported PNG.
enum OverlayFont {
  sansSerif('sans-serif', OverlayFontGroup.basic),
  serif('serif', OverlayFontGroup.basic),
  monospace('monospace', OverlayFontGroup.basic),
  cursive('cursive', OverlayFontGroup.basic),
  poppins('Poppins', OverlayFontGroup.modern),
  bebasNeue('Bebas Neue', OverlayFontGroup.modern),
  archivoBlack('Archivo Black', OverlayFontGroup.modern),
  oswald('Oswald', OverlayFontGroup.modern),
  orbitron('Orbitron', OverlayFontGroup.futuristic),
  audiowide('Audiowide', OverlayFontGroup.futuristic),
  pressStart2P('Press Start 2P', OverlayFontGroup.futuristic),
  monoton('Monoton', OverlayFontGroup.futuristic),
  rubikGlitch('Rubik Glitch', OverlayFontGroup.futuristic),
  shareTechMono('Share Tech Mono', OverlayFontGroup.futuristic),
  bangers('Bangers', OverlayFontGroup.comic),
  luckiestGuy('Luckiest Guy', OverlayFontGroup.comic),
  comicNeue('Comic Neue', OverlayFontGroup.comic),
  bungee('Bungee', OverlayFontGroup.comic),
  playfairDisplay('Playfair Display', OverlayFontGroup.elegant),
  cinzel('Cinzel', OverlayFontGroup.elegant),
  abrilFatface('Abril Fatface', OverlayFontGroup.elegant),
  pacifico('Pacifico', OverlayFontGroup.handwriting),
  dancingScript('Dancing Script', OverlayFontGroup.handwriting),
  permanentMarker('Permanent Marker', OverlayFontGroup.handwriting),
  caveat('Caveat', OverlayFontGroup.handwriting),
  lobster('Lobster', OverlayFontGroup.handwriting),
  rye('Rye', OverlayFontGroup.retro),
  bevan('Bevan', OverlayFontGroup.retro);

  const OverlayFont(this.family, this.group);

  /// Flutter font family: a generic platform name or a bundled font.
  final String family;

  /// Kind of font, to group them in the picker.
  final OverlayFontGroup group;
}

/// What an [Overlay] shows.
sealed class OverlayContent {
  const OverlayContent();

  /// The content of a part that starts [deltaUs] later in the timeline than
  /// this one (after a split or a start trim). Only time-based content
  /// changes: lyrics stay with their song.
  OverlayContent advancedBy(int deltaUs) => this;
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

/// Lyrics read from [lrc], animated by [style], in sync with audio
/// [audioId] or, without it, showing song time [songOffsetUs] at the
/// overlay's start (see [LyricsClock]). Text is drawn bold with [font],
/// [sizeFraction] of the canvas height and [color] (ARGB); the style sets
/// its case, alignment and box (see LyricsLayout).
class LyricsContent extends OverlayContent {
  LyricsContent({
    required this.lrc,
    this.style = LyricsStyle.block,
    this.font = OverlayFont.sansSerif,
    this.sizeFraction = defaultSizeFraction,
    this.color = 0xFFFFFFFF,
    this.songOffsetUs = 0,
    this.audioId,
  });

  /// A copy that reuses the already parsed [lines] of the same [lrc].
  LyricsContent._sameLrc(
    LyricsContent from, {
    required this.style,
    required this.font,
    required this.sizeFraction,
    required this.color,
    required this.songOffsetUs,
    required this.audioId,
  }) : lrc = from.lrc,
       _parsed = from.lines;

  static const defaultSizeFraction = 0.045;

  /// The font [style] starts with: Typewriter's is monospace (bundled, so
  /// every letter takes the same cell).
  static OverlayFont fontFor(LyricsStyle style) =>
      style == LyricsStyle.typewriter
      ? OverlayFont.shareTechMono
      : OverlayFont.sansSerif;

  /// The size [style] starts with: Typewriter fits a page of rows, so its
  /// letters are smaller.
  static double sizeFor(LyricsStyle style) =>
      style == LyricsStyle.typewriter ? 0.03 : defaultSizeFraction;

  final String lrc;
  final LyricsStyle style;
  final OverlayFont font;
  final double sizeFraction;
  final int color;
  final int songOffsetUs;

  /// The audio of the song: the lyrics follow it (see [LyricsClock]).
  final String? audioId;

  List<LyricLine>? _parsed;

  /// The lines of [lrc], in time order; parsed once and shared by copies.
  List<LyricLine> get lines => _parsed ??= LrcParser.parse(lrc);

  @override
  LyricsContent advancedBy(int deltaUs) =>
      copyWith(songOffsetUs: songOffsetUs + deltaUs);

  /// These lyrics no longer following an audio, starting at song time
  /// [songOffsetUs] where the overlay starts.
  LyricsContent unlinked(int songOffsetUs) => LyricsContent._sameLrc(
    this,
    style: style,
    font: font,
    sizeFraction: sizeFraction,
    color: color,
    songOffsetUs: songOffsetUs,
    audioId: null,
  );

  LyricsContent copyWith({
    String? lrc,
    LyricsStyle? style,
    OverlayFont? font,
    double? sizeFraction,
    int? color,
    int? songOffsetUs,
    String? audioId,
  }) => lrc != null && lrc != this.lrc
      ? LyricsContent(
          lrc: lrc,
          style: style ?? this.style,
          font: font ?? this.font,
          sizeFraction: sizeFraction ?? this.sizeFraction,
          color: color ?? this.color,
          songOffsetUs: songOffsetUs ?? this.songOffsetUs,
          audioId: audioId ?? this.audioId,
        )
      : LyricsContent._sameLrc(
          this,
          style: style ?? this.style,
          font: font ?? this.font,
          sizeFraction: sizeFraction ?? this.sizeFraction,
          color: color ?? this.color,
          songOffsetUs: songOffsetUs ?? this.songOffsetUs,
          audioId: audioId ?? this.audioId,
        );

  @override
  bool operator ==(Object other) =>
      other is LyricsContent &&
      other.lrc == lrc &&
      other.style == style &&
      other.font == font &&
      other.sizeFraction == sizeFraction &&
      other.color == color &&
      other.songOffsetUs == songOffsetUs &&
      other.audioId == audioId;

  @override
  int get hashCode =>
      Object.hash(lrc, style, font, sizeFraction, color, songOffsetUs, audioId);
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

/// A text, lyrics or picture drawn over the video from [startUs] for [durationUs] of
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

/// Whether [overlay] is a picture (otherwise text: plain text or lyrics).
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
