import 'dart:math' as math;

import 'lrc_parser.dart';

/// A word heard in a recording, at its times in the file.
typedef CaptionWord = ({String text, int startUs, int endUs});

/// Captions of a voice recording as word-timed LRC: a line starts after a
/// pause of [pauseUs] or more, or once a line has [maxWords] words; after a
/// pause, and after the last word, an empty line clears the screen. Null
/// when nothing was heard.
String? captionLrc(
  List<CaptionWord> words, {
  int maxWords = 7,
  int pauseUs = 700000,
}) {
  final heard = [
    for (final w in words)
      if (w.text.trim().isNotEmpty) w,
  ];
  if (heard.isEmpty) return null;
  final out = StringBuffer();
  var line = <CaptionWord>[];
  void flush({required bool clear}) {
    if (line.isEmpty) return;
    out.writeln(
      '[${lrcTime(line.first.startUs)}]'
      '${[for (final w in line) '<${lrcTime(w.startUs)}>${w.text.trim()}'].join(' ')}'
      '<${lrcTime(line.last.endUs)}>',
    );
    // Strictly after the line starts, so it always sorts after it.
    if (clear) {
      final clearUs = math.max(line.last.endUs, line.first.startUs + 1000);
      out.writeln('[${lrcTime(clearUs)}]');
    }
    line = [];
  }

  for (final word in heard) {
    if (line.isNotEmpty) {
      final pause = word.startUs - line.last.endUs >= pauseUs;
      if (pause || line.length >= maxWords) flush(clear: pause);
    }
    line.add(word);
  }
  flush(clear: true);
  return out.toString();
}
