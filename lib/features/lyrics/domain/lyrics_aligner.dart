import 'dart:typed_data';

import 'lyric_line.dart';

/// A word recognized in the song, heard from [startUs] (song time).
typedef HeardWord = ({String text, int startUs});

/// Gives each word of line-timed lyrics its own time, from the words
/// recognized in the song, as extended LRC (`<mm:ss.xxx>` before each word).
///
/// Line times stay as they are: LRC sites start lines a little early on
/// purpose, so the recognized times shift by how much later than its line
/// the first word is usually heard. Words stay inside their line; those not
/// heard take a time between their neighbours. A line with fewer than half
/// of its words heard (a loud chorus the recognizer misses) gets estimated
/// times, its words spread from the line's start at a singing pace, and
/// lines that already had word times keep them. Null when no word of the
/// song matched the lyrics: the lyrics stay as they are.
String? alignLyrics(List<LyricLine> lines, List<HeardWord> heard) {
  final words = <_LyricWord>[];
  for (var line = 0; line < lines.length; line++) {
    if (lines[line].hasWordTiming) continue;
    for (final text in lines[line].text.split(_space)) {
      if (text.isNotEmpty) words.add(_LyricWord(text, line));
    }
  }
  if (words.isEmpty || heard.isEmpty) return null;
  // A heard word may only pair with a lyric word whose line is near in time:
  // a chorus sung several times must not take the times of another round.
  bool near(int i, int j) {
    final line = lines[words[i].line];
    final us = heard[j].startUs;
    final endUs = line.endUs;
    return us >= line.startUs - _nearBeforeUs &&
        (endUs == null || us <= endUs + _nearAfterUs);
  }

  final pairs = _align(
    [for (final w in words) _norm(w.text)],
    [for (final w in heard) _norm(w.text)],
    near,
  );
  if (pairs.isEmpty) return null;
  for (final MapEntry(key: i, value: j) in pairs.entries) {
    words[i].heardUs = heard[j].startUs;
  }

  // How late the first word of a line is heard after the line's own time.
  final lags = <int>[];
  for (var i = 0; i < words.length; i++) {
    final first = i == 0 || words[i - 1].line != words[i].line;
    final heardUs = words[i].heardUs;
    if (first && heardUs != null) {
      lags.add(heardUs - lines[words[i].line].startUs);
    }
  }
  lags.sort();
  final lag = lags.isEmpty ? 0 : lags[lags.length ~/ 2].clamp(0, _maxLagUs);

  final timed = <int, List<LyricWord>>{};
  var start = 0;
  while (start < words.length) {
    var end = start;
    while (end < words.length && words[end].line == words[start].line) {
      end++;
    }
    final line = lines[words[start].line];
    timed[words[start].line] = _placeLine(words.sublist(start, end), line, lag);
    start = end;
  }

  final out = StringBuffer();
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final lineWords = line.hasWordTiming ? line.words : timed[i];
    out.write('[${_time(line.startUs)}]');
    if (lineWords == null) {
      out.writeln(line.text);
    } else {
      out.writeln(
        [for (final w in lineWords) '<${_time(w.startUs)}>${w.text}'].join(' '),
      );
    }
  }
  return out.toString();
}

const _maxLagUs = 1000000;
const _minLineShare = 0.5;
const _slackUs = 1000000;

// How far before its line, and after it (LRC sites start lines early), a
// word may be heard and still pair with it.
const _nearBeforeUs = 2000000;
const _nearAfterUs = 3000000;
final _space = RegExp(r'\s+');

class _LyricWord {
  _LyricWord(this.text, this.line);

  final String text;
  final int line;
  int? heardUs;
}

/// The times of one line's words. The first word starts with the line; the
/// rest keep their order inside the line. A word heard well outside its line
/// was paired by mistake: not heard. With too few heard, all are estimated.
List<LyricWord> _placeLine(List<_LyricWord> words, LyricLine line, int lag) {
  final endUs = line.endUs;
  int? near(int? heardUs) {
    if (heardUs == null) return null;
    final us = heardUs - lag;
    final outside =
        us < line.startUs - _slackUs ||
        (endUs != null && us > endUs + _slackUs);
    return outside ? null : us;
  }

  var heard = [for (final w in words) near(w.heardUs)];
  if (heard.nonNulls.length < words.length * _minLineShare) {
    heard = List.filled(words.length, null);
  }
  int inLine(int us) {
    final upper = endUs == null ? us : endUs - 1;
    return us.clamp(line.startUs, upper < line.startUs ? line.startUs : upper);
  }

  final times = List<int?>.generate(
    words.length,
    (i) =>
        i == 0 ? line.startUs : (heard[i] == null ? null : inLine(heard[i]!)),
  );
  // Never earlier than the word before: a heard word placed too early counts
  // as not heard.
  for (var i = 1; i < times.length; i++) {
    final previous = _lastKnown(times, i);
    if (times[i] != null && times[i]! < previous) times[i] = null;
  }
  for (var i = 1; i < times.length; i++) {
    if (times[i] != null) continue;
    final before = i - 1; // already known: filled left to right
    var after = i + 1;
    while (after < times.length && times[after] == null) {
      after++;
    }
    final from = times[before]!;
    // Words after the last known one go at most at a singing pace: a line
    // may last until a long instrumental ends.
    final paced = from + (after - before) * _wordGuessUs;
    final to = after < times.length
        ? times[after]!
        : (endUs == null || endUs > paced ? paced : endUs);
    final share = (i - before) / (after - before);
    times[i] = inLine(from + ((to - from) * share).round());
  }
  return [
    for (var i = 0; i < words.length; i++) LyricWord(words[i].text, times[i]!),
  ];
}

/// Spacing of trailing words not heard in the last line, which has no end.
const _wordGuessUs = 500000; // a sung word, when nothing else tells

int _lastKnown(List<int?> times, int before) {
  for (var i = before - 1; i >= 0; i--) {
    if (times[i] != null) return times[i]!;
  }
  return times.first!;
}

/// Needleman-Wunsch over words with fuzzy match scores: lyric index to heard
/// index, for the pairs that look alike and are [near] in time.
Map<int, int> _align(
  List<String> lyric,
  List<String> heard,
  bool Function(int lyric, int heard) near,
) {
  double alike(int i, int j) =>
      near(i, j) ? _similarity(lyric[i], heard[j]) : 0;
  const gap = -0.4;
  final n = lyric.length, m = heard.length;
  final moves = Uint8List(
    (n + 1) * (m + 1),
  ); // 0 pair, 1 skip lyric, 2 skip heard
  var previous = Float64List(m + 1);
  var current = Float64List(m + 1);
  for (var j = 1; j <= m; j++) {
    previous[j] = j * gap;
    moves[j] = 2;
  }
  for (var i = 1; i <= n; i++) {
    current[0] = i * gap;
    moves[i * (m + 1)] = 1;
    for (var j = 1; j <= m; j++) {
      final pair = previous[j - 1] + alike(i - 1, j - 1) * 2 - 1;
      final skipLyric = previous[j] + gap;
      final skipHeard = current[j - 1] + gap;
      var best = pair, move = 0;
      if (skipLyric > best) (best, move) = (skipLyric, 1);
      if (skipHeard > best) (best, move) = (skipHeard, 2);
      current[j] = best;
      moves[i * (m + 1) + j] = move;
    }
    (previous, current) = (current, previous);
  }
  final pairs = <int, int>{};
  var i = n, j = m;
  while (i > 0 || j > 0) {
    switch (moves[i * (m + 1) + j]) {
      case 0:
        if (alike(i - 1, j - 1) >= _minSimilarity) {
          pairs[i - 1] = j - 1;
        }
        i--;
        j--;
      case 1:
        i--;
      default:
        j--;
    }
  }
  return pairs;
}

const _minSimilarity = 0.6;

/// How alike two words are, 0 to 1: twice their longest common subsequence
/// over their total length.
double _similarity(String a, String b) {
  if (a == b) return a.isEmpty ? 0 : 1;
  if (a.isEmpty || b.isEmpty) return 0;
  var row = List<int>.filled(b.length + 1, 0);
  for (var i = 1; i <= a.length; i++) {
    final next = List<int>.filled(b.length + 1, 0);
    for (var j = 1; j <= b.length; j++) {
      next[j] = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1)
          ? row[j - 1] + 1
          : (row[j] > next[j - 1] ? row[j] : next[j - 1]);
    }
    row = next;
  }
  return 2 * row[b.length] / (a.length + b.length);
}

/// Lower case, without accents or punctuation: "¡Entendés!" -> "entendes".
String _norm(String word) {
  final lower = word.toLowerCase();
  final out = StringBuffer();
  for (final rune in lower.runes) {
    final char = String.fromCharCode(rune);
    final folded = _accents[char] ?? char;
    if (_letterOrDigit.hasMatch(folded)) out.write(folded);
  }
  return out.toString();
}

final _letterOrDigit = RegExp(r'^[\p{L}\p{N}]+$', unicode: true);

const _accents = {
  'á': 'a', 'à': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', 'ā': 'a', //
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', //
  'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i', 'ī': 'i', //
  'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o', 'ø': 'o', 'ō': 'o', //
  'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ū': 'u', //
  'ñ': 'n', 'ç': 'c', 'ß': 'ss', 'ý': 'y', 'ÿ': 'y', //
};

/// `mm:ss.xxx`, as the LRC parser reads it.
String _time(int us) {
  final ms = (us < 0 ? 0 : us) ~/ 1000;
  final minutes = ms ~/ 60000;
  final seconds = (ms % 60000) / 1000;
  return '${minutes.toString().padLeft(2, '0')}:'
      '${seconds.toStringAsFixed(3).padLeft(6, '0')}';
}
