import 'clip.dart';
import 'overlay_motion.dart';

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

/// How heavy an overlay text is drawn, with its CSS-like weight.
enum OverlayWeight {
  regular(400),
  bold(700),
  black(900);

  const OverlayWeight(this.value);

  final int value;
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
  montserrat('Montserrat', OverlayFontGroup.modern),
  anton('Anton', OverlayFontGroup.modern),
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
  lilitaOne('Lilita One', OverlayFontGroup.comic),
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

/// Names of the timeline rows the built-in content lives in. A feature's
/// content may name its own row kind or reuse one of these.
abstract final class OverlayRows {
  static const text = 'text';
  static const image = 'image';
}

/// What an [Overlay] shows. Text and pictures are built in; features add
/// their own kinds (see OverlayKind in lib/core/features/), and the data of a
/// kind nobody registered is kept as an [UnknownContent].
abstract class OverlayContent {
  const OverlayContent();

  /// Paint order group: overlays of a lower layer are painted (and exported)
  /// below those of a higher one; inside a layer the project's list order
  /// rules. Pictures sit on layer 0, so texts and anything else go over them.
  int get drawLayer => 1;

  /// The timeline row this content lives in (see [OverlayRows]): overlays of
  /// the same row kind share its lanes. Defaults to the text row.
  String get rowKind => OverlayRows.text;

  /// Files (picked URIs or private paths) this content needs; a project's
  /// files stay readable while any overlay lists them.
  Iterable<String> get referencedUris => const [];

  /// The content of a part that starts [delta] later in the timeline than
  /// this one (after a split or a start trim). Only time-based content
  /// changes: it stays with its source.
  OverlayContent advancedBy(TimelineUs delta) => this;

  /// The content of [overlay] once audio [removedId] is gone from [audios]
  /// (the project's audios before the removal); content synced to an audio
  /// keeps its sync here.
  OverlayContent withAudioRemoved(
    Overlay overlay,
    String removedId,
    List<AudioClip> audios,
  ) => this;

  /// The audio this content belongs to (the song of some lyrics, the voice
  /// of its captions), or null. The core keeps the two together through it
  /// without knowing the kind.
  String? get linkedAudioId => null;

  /// Whether this content moves with its [linkedAudioId] (and the audio with
  /// it). Never true without a linked audio.
  bool get lockedToAudio => false;

  /// This content [locked] to its linked audio or not; unchanged when it
  /// has none.
  OverlayContent withLockedToAudio(bool locked) => this;

  /// Whether this content can follow a sound (see [withLinkedAudio]).
  bool get canLinkAudio => false;

  /// This content following sound [id] (an audio or a video clip) instead,
  /// locked as it was; unchanged when it cannot follow one.
  OverlayContent withLinkedAudio(String id) => this;
}

/// Content of a kind no enabled feature knows (its feature is off). The
/// project keeps its raw JSON [fields] (including `type`) and saves it back
/// untouched; the overlay is neither drawn nor exported.
class UnknownContent extends OverlayContent {
  const UnknownContent({required this.type, required this.fields});

  /// The persisted kind name.
  final String type;

  /// The content's own JSON fields, without the placement and timing ones.
  final Map<String, Object?> fields;

  @override
  bool operator ==(Object other) =>
      other is UnknownContent &&
      other.type == type &&
      _jsonEquals(other.fields, fields);

  @override
  int get hashCode => Object.hash(type, _jsonHash(fields));

  /// Deep equality of two JSON values: maps whatever the order of their
  /// keys, lists in order, the rest by `==`.
  static bool _jsonEquals(Object? a, Object? b) {
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final key in a.keys) {
        if (!b.containsKey(key) || !_jsonEquals(a[key], b[key])) return false;
      }
      return true;
    }
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_jsonEquals(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }

  /// A hash that agrees with [_jsonEquals]: the entries of a map add up, so
  /// their order does not matter.
  static int _jsonHash(Object? value) => switch (value) {
    Map() => value.entries.fold(
      value.length,
      (sum, e) => sum + Object.hash(e.key, _jsonHash(e.value)),
    ),
    List() => Object.hashAll(value.map(_jsonHash)),
    _ => value.hashCode,
  };
}

/// Text (emojis are plain text). [sizeFraction] is the font size as a
/// fraction of the canvas height; [color] and [background] are ARGB ints, the
/// background box is optional.
class TextContent extends OverlayContent {
  const TextContent({
    required this.text,
    this.font = OverlayFont.sansSerif,
    this.weight = OverlayWeight.regular,
    this.sizeFraction = defaultSizeFraction,
    this.color = 0xFFFFFFFF,
    this.background,
  });

  static const defaultSizeFraction = 0.06;

  final String text;
  final OverlayFont font;
  final OverlayWeight weight;
  final double sizeFraction;
  final int color;
  final int? background;

  TextContent copyWith({
    String? text,
    OverlayFont? font,
    OverlayWeight? weight,
    double? sizeFraction,
    int? color,
    int? background,
    bool clearBackground = false,
  }) => TextContent(
    text: text ?? this.text,
    font: font ?? this.font,
    weight: weight ?? this.weight,
    sizeFraction: sizeFraction ?? this.sizeFraction,
    color: color ?? this.color,
    background: clearBackground ? null : background ?? this.background,
  );

  @override
  bool operator ==(Object other) =>
      other is TextContent &&
      other.text == text &&
      other.font == font &&
      other.weight == weight &&
      other.sizeFraction == sizeFraction &&
      other.color == color &&
      other.background == background;

  @override
  int get hashCode =>
      Object.hash(text, font, weight, sizeFraction, color, background);
}

/// A still picture (a sticker) read from [sourceUri].
class ImageContent extends OverlayContent {
  const ImageContent({required this.sourceUri, required this.aspectRatio});

  final String sourceUri;

  @override
  Iterable<String> get referencedUris => [sourceUri];

  @override
  int get drawLayer => 0;

  @override
  String get rowKind => OverlayRows.image;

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

/// A text, picture or other content drawn over the video from [startUs] for [durationUs] of
/// the timeline. Overlays may overlap in time; the project's list order is
/// the draw order (later on top). Immutable.
class Overlay {
  Overlay({
    required this.id,
    required this.content,
    required this.startUs,
    required this.durationUs,
    this.placement = const OverlayPlacement(),
    this.motion = OverlayMotion.none,
  }) {
    if (startUs.isNegative || !durationUs.isPositive) {
      throw ArgumentError('Invalid overlay range $startUs + $durationUs');
    }
  }

  final String id;
  final OverlayContent content;
  final TimelineUs startUs;
  final TimelineUs durationUs;
  final OverlayPlacement placement;

  /// How it enters and leaves; none by default.
  final OverlayMotion motion;

  TimelineUs get endUs => startUs + durationUs;

  Overlay copyWith({
    String? id,
    OverlayContent? content,
    TimelineUs? startUs,
    TimelineUs? durationUs,
    OverlayPlacement? placement,
    OverlayMotion? motion,
  }) => Overlay(
    id: id ?? this.id,
    content: content ?? this.content,
    startUs: startUs ?? this.startUs,
    durationUs: durationUs ?? this.durationUs,
    placement: placement ?? this.placement,
    motion: motion ?? this.motion,
  );

  @override
  bool operator ==(Object other) =>
      other is Overlay &&
      other.id == id &&
      other.content == content &&
      other.startUs == startUs &&
      other.durationUs == durationUs &&
      other.placement == placement &&
      other.motion == motion;

  @override
  int get hashCode =>
      Object.hash(id, content, startUs, durationUs, placement, motion);
}

/// [overlays] in the order they are painted, hit-tested (last = topmost) and
/// exported: by [OverlayContent.drawLayer] (pictures below texts), each layer
/// keeping the list order.
List<Overlay> inDrawOrder(List<Overlay> overlays) {
  final layers = {for (final o in overlays) o.content.drawLayer}.toList()
    ..sort();
  return [
    for (final layer in layers)
      for (final overlay in overlays)
        if (overlay.content.drawLayer == layer) overlay,
  ];
}
