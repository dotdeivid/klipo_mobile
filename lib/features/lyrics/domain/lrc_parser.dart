import 'lyric_line.dart';

/// Reads LRC lyrics: `[mm:ss.xx]` before each line (several tags repeat the
/// line) and, in the extended format, `<mm:ss.xx>` before each word. An
/// `[offset:±ms]` tag moves every time (positive = earlier). Other tags and
/// lines without a time are ignored.
/// `mm:ss.xxx` of [us] (never negative), as [LrcParser] reads it.
String lrcTime(int us) {
  final ms = (us < 0 ? 0 : us) ~/ 1000;
  final minutes = ms ~/ 60000;
  final seconds = (ms % 60000) / 1000;
  return '${minutes.toString().padLeft(2, '0')}:'
      '${seconds.toStringAsFixed(3).padLeft(6, '0')}';
}

abstract final class LrcParser {
  static final _lineTag = RegExp(r'^\[(\d+):(\d{1,2})(?:[.:](\d{1,3}))?\]');
  static final _wordTag = RegExp(r'<(\d+):(\d{1,2})(?:[.:](\d{1,3}))?>');
  static final _offsetTag = RegExp(
    r'^\[offset:\s*([+-]?\d+)\s*\]',
    caseSensitive: false,
  );

  static List<LyricLine> parse(String lrc) {
    var offsetUs = 0;
    final timed = <(int, String)>[];
    for (final raw in lrc.split(RegExp(r'\r?\n'))) {
      var rest = raw.trim();
      final offset = _offsetTag.firstMatch(rest);
      if (offset != null) {
        offsetUs = int.parse(offset.group(1)!) * 1000;
        continue;
      }
      final starts = <int>[];
      for (
        var tag = _lineTag.firstMatch(rest);
        tag != null;
        tag = _lineTag.firstMatch(rest)
      ) {
        starts.add(_us(tag));
        rest = rest.substring(tag.end);
      }
      for (final start in starts) {
        timed.add((start, rest.trim()));
      }
    }
    timed.sort((a, b) => a.$1.compareTo(b.$1));
    return [
      for (var i = 0; i < timed.length; i++)
        _line(
          timed[i].$1 - offsetUs,
          i + 1 < timed.length ? timed[i + 1].$1 - offsetUs : null,
          timed[i].$2,
          offsetUs,
        ),
    ];
  }

  static LyricLine _line(int startUs, int? endUs, String body, int offsetUs) {
    final tags = _wordTag.allMatches(body).toList();
    if (tags.isEmpty) {
      return LyricLine(startUs: startUs, endUs: endUs, text: body);
    }
    // Words before the first word tag start with the line.
    final words = <LyricWord>[
      for (final word in _split(body.substring(0, tags.first.start)))
        LyricWord(word, startUs),
    ];
    for (var i = 0; i < tags.length; i++) {
      final end = i + 1 < tags.length ? tags[i + 1].start : body.length;
      // A trailing tag marks the end of the last word: no word of its own.
      final wordStartUs = _us(tags[i]) - offsetUs;
      for (final word in _split(body.substring(tags[i].end, end))) {
        words.add(LyricWord(word, wordStartUs));
      }
    }
    return LyricLine(
      startUs: startUs,
      endUs: endUs,
      text: words.map((word) => word.text).join(' '),
      words: words,
    );
  }

  static Iterable<String> _split(String text) =>
      text.split(RegExp(r'\s+')).where((word) => word.isNotEmpty);

  /// Time of an `mm:ss.xx` match; the fraction may have 1 to 3 digits.
  static int _us(RegExpMatch tag) {
    final fraction = tag.group(3) ?? '0';
    final ms = int.parse(fraction.padRight(3, '0'));
    return ((int.parse(tag.group(1)!) * 60 + int.parse(tag.group(2)!)) * 1000 +
            ms) *
        1000;
  }
}
