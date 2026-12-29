/// A word of a lyric line, sung from [startUs] (song time).
class LyricWord {
  const LyricWord(this.text, this.startUs);

  final String text;
  final int startUs;

  @override
  bool operator ==(Object other) =>
      other is LyricWord && other.text == text && other.startUs == startUs;

  @override
  int get hashCode => Object.hash(text, startUs);
}

/// A line of lyrics sung from [startUs] until [endUs] (song time; null for
/// the last line, which lasts as long as it is shown). [words] carries their
/// own times when the source has them, otherwise it is empty. An empty
/// [text] is a pause: nothing is shown.
class LyricLine {
  const LyricLine({
    required this.startUs,
    required this.text,
    this.endUs,
    this.words = const [],
  });

  final int startUs;
  final int? endUs;
  final String text;
  final List<LyricWord> words;

  bool get hasWordTiming => words.isNotEmpty;

  @override
  bool operator ==(Object other) =>
      other is LyricLine &&
      other.startUs == startUs &&
      other.endUs == endUs &&
      other.text == text &&
      _sameWords(other.words, words);

  @override
  int get hashCode => Object.hash(startUs, endUs, text, Object.hashAll(words));

  static bool _sameWords(List<LyricWord> a, List<LyricWord> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
