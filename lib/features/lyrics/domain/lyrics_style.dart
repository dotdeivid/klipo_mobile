import 'lyric_line.dart';

/// What a lyrics animation reveals at a time: each word, or each whole line.
enum LyricsGranularity { word, line }

/// How lyrics are animated. Each style reveals by its own [granularity].
enum LyricsStyle {
  /// Each line is a block of left-aligned rows; its words fade in.
  block(LyricsGranularity.word),

  /// Lines typed letter by letter down a page, with a blinking cursor.
  typewriter(LyricsGranularity.word),

  /// A centered list of the previous, current and next line that rises.
  teleprompter(LyricsGranularity.line),

  /// One line that turns away like a wheel when the next comes.
  wheel(LyricsGranularity.line);

  const LyricsStyle(this.granularity);

  final LyricsGranularity granularity;

  /// What is revealed of [line]: the coarser of the style's granularity and
  /// what the line's timing allows. Word times are never invented, so a line
  /// without them is revealed whole.
  LyricsGranularity shownFor(LyricLine line) =>
      granularity == LyricsGranularity.word && line.hasWordTiming
      ? LyricsGranularity.word
      : LyricsGranularity.line;
}
