import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/features/lyrics/domain/lrc_parser.dart';
import 'package:klipo_mobile/features/lyrics/domain/lyrics_aligner.dart';

const _s = 1000000;

HeardWord _w(String text, double seconds) =>
    (text: text, startUs: (seconds * _s).round());

/// Word start times of [lrc] aligned to [heard], line by line (null: whole).
List<List<int>?> _wordTimes(String lrc, List<HeardWord> heard) {
  final aligned = alignLyrics(LrcParser.parse(lrc), heard);
  expect(aligned, isNotNull);
  return [
    for (final line in LrcParser.parse(aligned!))
      line.hasWordTiming ? [for (final w in line.words) w.startUs] : null,
  ];
}

void main() {
  test('lyric words take the times heard, inside their line', () {
    // Heard 0.3 s after each line time (the LRC leads): the shift is removed,
    // and the first word starts with its line.
    expect(
      _wordTimes('[00:01.00]Loca vos no entendés\n[00:04.00]Se fueron', [
        _w('loca', 1.3),
        _w('vos', 1.8),
        _w('no', 2.3),
        _w('entendes', 2.6),
        _w('se', 4.3),
        _w('fueron', 4.9),
      ]),
      [
        [1 * _s, 1500000, 2 * _s, 2300000],
        [4 * _s, 4600000],
      ],
    );
    // A word not heard sits between its neighbours; one heard misspelt still
    // counts ("septembre" ~ "septiembre").
    expect(
      _wordTimes('[00:01.00]con septiembre tus ganas\n[00:05.00]x', [
        _w('con', 1.0),
        _w('septembre', 2.0),
        _w('ganas', 4.0),
      ]),
      [
        [1 * _s, 2 * _s, 3 * _s, 4 * _s],
        null,
      ],
    );
    // A line mostly not heard stays whole; one with word times keeps them.
    expect(
      _wordTimes(
        '[00:01.00]hola mundo\n[00:03.00]uh ah oh yeah\n'
        '[00:06.00]<00:06.00>ya <00:06.70>estaba',
        [_w('hola', 1.0), _w('mundo', 2.0), _w('uh', 3.0), _w('ya', 9.0)],
      ),
      [
        [1 * _s, 2 * _s],
        null,
        [6 * _s, 6700000],
      ],
    );
    // Nothing heard: nothing to add.
    expect(alignLyrics(LrcParser.parse('[00:01.00]hola'), const []), isNull);
  });
}
