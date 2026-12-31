import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/features/lyrics/domain/caption_lrc.dart';
import 'package:klipo_mobile/features/lyrics/domain/lrc_parser.dart';

void main() {
  test('captions cut lines at pauses and every 7 words', () {
    // Nine words in a row (0.4 s apart), a pause, then one more.
    final words = <CaptionWord>[
      for (var i = 0; i < 9; i++)
        (text: 'w$i', startUs: i * 400000, endUs: i * 400000 + 300000),
      (text: 'fin', startUs: 6000000, endUs: 6500000),
    ];
    final lines = LrcParser.parse(captionLrc(words)!);

    expect(
      [for (final l in lines) (l.startUs, l.text)],
      [
        (0, 'w0 w1 w2 w3 w4 w5 w6'),
        (2800000, 'w7 w8'),
        (3500000, ''), // the pause clears the screen
        (6000000, 'fin'),
        (6500000, ''),
      ],
    );
    expect([for (final w in lines[1].words) w.startUs], [2800000, 3200000]);
    expect(captionLrc(const [(text: ' ', startUs: 0, endUs: 1)]), isNull);

    // A last word with no length still clears after its line.
    final instant = LrcParser.parse(
      captionLrc(const [(text: 'ya', startUs: 2000000, endUs: 2000000)])!,
    );
    expect(
      [for (final l in instant) (l.startUs, l.text)],
      [(2000000, 'ya'), (2001000, '')],
    );
  });
}
