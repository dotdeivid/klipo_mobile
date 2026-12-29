import '../domain/lyrics_style.dart';

/// Letter case a style sets its text in.
enum LyricsCase { upper, lower, asIs }

/// How each style sets its text: box width, case, alignment and sizes.
class LyricsLook {
  const LyricsLook({
    required this.widthEms,
    required this.textCase,
    this.italic = false,
    this.center = false,
    this.mixedSizes = false,
    this.byChar = false,
    this.waiting = '…',
  });

  /// Width of the overlay's box in font sizes.
  final double widthEms;
  final LyricsCase textCase;
  final bool italic;
  final bool center;

  /// Runs of words in random sizes, a row per size (Block).
  final bool mixedSizes;

  /// Units are letters instead of words (Typewriter).
  final bool byChar;
  final String waiting;

  static LyricsLook of(LyricsStyle style) => switch (style) {
    LyricsStyle.block => const LyricsLook(
      widthEms: 11,
      textCase: LyricsCase.upper,
      mixedSizes: true,
      waiting: '•••',
    ),
    LyricsStyle.typewriter => const LyricsLook(
      widthEms: 16,
      textCase: LyricsCase.lower,
      byChar: true,
    ),
    LyricsStyle.teleprompter => const LyricsLook(
      widthEms: 11,
      textCase: LyricsCase.asIs,
      center: true,
    ),
    LyricsStyle.wheel => const LyricsLook(
      widthEms: 11,
      textCase: LyricsCase.asIs,
      italic: true,
      center: true,
    ),
  };
}
