import '../../../editor/domain/clip.dart';
import '../../../editor/domain/overlay.dart';
import 'lrc_parser.dart';
import 'lyric_line.dart';
import 'lyrics_clock.dart';
import 'lyrics_style.dart';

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
