import '../../../editor/domain/clip.dart';
import '../../../editor/domain/overlay.dart';
import 'lrc_parser.dart';
import 'lyric_line.dart';
import 'lyrics_clock.dart';
import 'lyrics_style.dart';

/// Lyrics read from [lrc], animated by [style], in sync with audio
/// [audioId] or, without it, showing song time [songOffsetUs] at the
/// overlay's start (see [LyricsClock]). Text is drawn with [font] at
/// [weight] (the style's by default, see [weightFor]), [sizeFraction] of
/// the canvas height and [color] (ARGB), each word over a [background] box
/// when there is one; the style sets its case,
/// alignment and box (see LyricsLayout).
class LyricsContent extends OverlayContent {
  LyricsContent({
    required this.lrc,
    this.style = LyricsStyle.block,
    this.font = OverlayFont.sansSerif,
    OverlayWeight? weight,
    this.sizeFraction = defaultSizeFraction,
    this.color = 0xFFFFFFFF,
    this.background,
    this.songOffsetUs = 0,
    this.audioId,
    this.alignedLrc,
    bool lockedToAudio = false,
  }) : weight = weight ?? weightFor(style),
       _locked = lockedToAudio;

  /// A copy that reuses the already parsed [lines] of the same [lrc].
  LyricsContent._sameLrc(
    LyricsContent from, {
    required this.style,
    required this.font,
    required this.weight,
    required this.sizeFraction,
    required this.color,
    required this.background,
    required this.songOffsetUs,
    required this.audioId,
    required bool lockedToAudio,
  }) : _locked = lockedToAudio,
       lrc = from.lrc,
       alignedLrc = from.alignedLrc,
       _parsed = from.lines;

  static const defaultSizeFraction = 0.045;

  /// The font [style] starts with: Typewriter's is monospace (bundled, so
  /// every letter takes the same cell).
  static OverlayFont fontFor(LyricsStyle style) =>
      style == LyricsStyle.typewriter
      ? OverlayFont.shareTechMono
      : OverlayFont.sansSerif;

  /// The weight [style] starts with: Block's heaviest, as in the reels it
  /// follows; the rest bold.
  static OverlayWeight weightFor(LyricsStyle style) =>
      style == LyricsStyle.block ? OverlayWeight.black : OverlayWeight.bold;

  /// The size [style] starts with: Typewriter fits a page of rows, so its
  /// letters are smaller.
  static double sizeFor(LyricsStyle style) =>
      style == LyricsStyle.typewriter ? 0.03 : defaultSizeFraction;

  final String lrc;
  final LyricsStyle style;
  final OverlayFont font;
  final OverlayWeight weight;
  final double sizeFraction;
  final int color;
  final int? background;
  final int songOffsetUs;

  /// The audio of the song: the lyrics follow it (see [LyricsClock]).
  final String? audioId;

  final bool _locked;

  @override
  String? get linkedAudioId => audioId;

  /// Whether the lyrics move with their song on the timeline (and it with
  /// them); only while they follow one.
  @override
  bool get lockedToAudio => _locked && audioId != null;

  @override
  LyricsContent withLockedToAudio(bool locked) =>
      copyWith(lockedToAudio: locked);

  @override
  // Only timed (LRC) lyrics can follow a song: without times there is
  // nothing to sync.
  bool get canLinkAudio => lines.isNotEmpty;

  @override
  LyricsContent withLinkedAudio(String id) => copyWith(audioId: id);

  /// [lrc] with a time for each word, found by listening to the song (see
  /// `alignLyrics`); null until then. [lrc] stays as the user gave it, and
  /// changing it drops this.
  final String? alignedLrc;

  /// The lyrics as shown: [alignedLrc] when there is one, else [lrc].
  String get timedLrc => alignedLrc ?? lrc;

  List<LyricLine>? _parsed;

  /// The lines of [timedLrc], in time order; parsed once and shared by
  /// copies.
  List<LyricLine> get lines => _parsed ??= LrcParser.parse(timedLrc);

  /// These lyrics with each word timed by [aligned] (extended LRC of the
  /// same [lrc]).
  LyricsContent withAlignment(String aligned) => LyricsContent(
    lrc: lrc,
    style: style,
    font: font,
    weight: weight,
    sizeFraction: sizeFraction,
    color: color,
    background: background,
    songOffsetUs: songOffsetUs,
    audioId: audioId,
    alignedLrc: aligned,
    lockedToAudio: _locked,
  );

  @override
  LyricsContent advancedBy(TimelineUs delta) =>
      copyWith(songOffsetUs: songOffsetUs + delta.us);

  /// Keeps the sync when audio [removedId] goes: the lyrics follow a part
  /// split from it if one is left, otherwise they keep the song time they
  /// were at.
  @override
  LyricsContent withAudioRemoved(
    Overlay overlay,
    String removedId,
    List<AudioClip> audios,
  ) {
    if (audioId != removedId) return this;
    final clock = LyricsClock.of(overlay, this, audios);
    final part = clock.parts.where((p) => p.id != removedId).firstOrNull;
    return part != null
        ? copyWith(audioId: part.id)
        : unlinked(clock.songAt(overlay.startUs));
  }

  /// These lyrics no longer following an audio, starting at song time
  /// [songOffsetUs] where the overlay starts.
  LyricsContent unlinked(int songOffsetUs) => LyricsContent._sameLrc(
    this,
    style: style,
    font: font,
    weight: weight,
    sizeFraction: sizeFraction,
    color: color,
    background: background,
    songOffsetUs: songOffsetUs,
    audioId: null,
    lockedToAudio: false,
  );

  /// These lyrics animated by [next]: what was [style]'s default (font,
  /// weight, size) takes [next]'s; what the user chose stays.
  LyricsContent withStyle(LyricsStyle next) => copyWith(
    style: next,
    font: font == fontFor(style) ? fontFor(next) : font,
    weight: weight == weightFor(style) ? weightFor(next) : weight,
    sizeFraction: sizeFraction == sizeFor(style) ? sizeFor(next) : sizeFraction,
  );

  LyricsContent copyWith({
    String? lrc,
    LyricsStyle? style,
    OverlayFont? font,
    OverlayWeight? weight,
    double? sizeFraction,
    int? color,
    int? background,
    bool clearBackground = false,
    int? songOffsetUs,
    String? audioId,
    bool? lockedToAudio,
  }) => lrc != null && lrc != this.lrc
      ? LyricsContent(
          lrc: lrc,
          style: style ?? this.style,
          font: font ?? this.font,
          weight: weight ?? this.weight,
          sizeFraction: sizeFraction ?? this.sizeFraction,
          color: color ?? this.color,
          background: clearBackground ? null : background ?? this.background,
          songOffsetUs: songOffsetUs ?? this.songOffsetUs,
          audioId: audioId ?? this.audioId,
          lockedToAudio: lockedToAudio ?? _locked,
        )
      : LyricsContent._sameLrc(
          this,
          style: style ?? this.style,
          font: font ?? this.font,
          weight: weight ?? this.weight,
          sizeFraction: sizeFraction ?? this.sizeFraction,
          color: color ?? this.color,
          background: clearBackground ? null : background ?? this.background,
          songOffsetUs: songOffsetUs ?? this.songOffsetUs,
          audioId: audioId ?? this.audioId,
          lockedToAudio: lockedToAudio ?? _locked,
        );

  @override
  bool operator ==(Object other) =>
      other is LyricsContent &&
      other.lrc == lrc &&
      other.alignedLrc == alignedLrc &&
      other.style == style &&
      other.font == font &&
      other.weight == weight &&
      other.sizeFraction == sizeFraction &&
      other.color == color &&
      other.background == background &&
      other.songOffsetUs == songOffsetUs &&
      other.audioId == audioId &&
      other._locked == _locked;

  @override
  int get hashCode => Object.hash(
    lrc,
    alignedLrc,
    style,
    font,
    weight,
    sizeFraction,
    color,
    background,
    songOffsetUs,
    audioId,
    _locked,
  );
}
