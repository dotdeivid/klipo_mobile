import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/features/lyrics/domain/lrc_parser.dart';
import 'package:klipo_mobile/features/lyrics/domain/lyric_line.dart';

void main() {
  test('LRC lines and word times are read', () {
    final cases = <String, (String, List<LyricLine>)>{
      'line times, in order, each ending where the next starts': (
        '[ar:Someone]\n[00:02.50]Second\n[00:01.00]First',
        const [
          LyricLine(startUs: 1000000, endUs: 2500000, text: 'First'),
          LyricLine(startUs: 2500000, text: 'Second'),
        ],
      ),
      'repeated tags repeat the line; an empty line is a pause': (
        '[00:01.0][00:03.000]Chorus\n[00:02]',
        const [
          LyricLine(startUs: 1000000, endUs: 2000000, text: 'Chorus'),
          LyricLine(startUs: 2000000, endUs: 3000000, text: ''),
          LyricLine(startUs: 3000000, text: 'Chorus'),
        ],
      ),
      'word times; a trailing tag ends the last word': (
        '[00:01.00]<00:01.00>Hola <00:01.40>mundo <00:02.00>',
        const [
          LyricLine(
            startUs: 1000000,
            text: 'Hola mundo',
            words: [LyricWord('Hola', 1000000), LyricWord('mundo', 1400000)],
          ),
        ],
      ),
      'words before the first word tag start with the line': (
        '[00:01.00]Hola <00:01.50>mundo',
        const [
          LyricLine(
            startUs: 1000000,
            text: 'Hola mundo',
            words: [LyricWord('Hola', 1000000), LyricWord('mundo', 1500000)],
          ),
        ],
      ),
      'a positive offset moves every time earlier': (
        '[offset:+500]\n[00:01.00]<00:01.20>Hey',
        const [
          LyricLine(
            startUs: 500000,
            text: 'Hey',
            words: [LyricWord('Hey', 700000)],
          ),
        ],
      ),
    };
    for (final MapEntry(key: name, value: (lrc, lines)) in cases.entries) {
      expect(LrcParser.parse(lrc), lines, reason: name);
    }
  });
}
