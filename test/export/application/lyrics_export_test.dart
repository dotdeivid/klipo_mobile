import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/overlay.dart';
import 'package:klipo_mobile/export/application/lyrics_export.dart';

void main() {
  test('lyrics lines are sent in timeline time with their units', () async {
    // Song 1 s .. 5 s shown at timeline 4 s .. 8 s.
    final content = LyricsContent(
      lrc:
          '[00:00.00]Antes\n'
          '[00:01.50]<00:01.50>Uno <00:01.60>dos\n'
          '[00:03.00]Sin palabras\n'
          '[00:04.00]\n'
          '[00:04.50]Final',
      songOffsetUs: 1000000,
    );
    final overlay = Overlay(
      id: 'l',
      content: content,
      startUs: 4000000,
      durationUs: 4000000,
    );
    final rendered = <int>[];
    final lines = await lyricsLineMessages(overlay, content, 40, (
      c,
      index,
      fontSize,
    ) async {
      rendered.add(index);
      return 'line_$index.png';
    }, const []);

    expect(
      [for (final l in lines) (l.png, l.startUs, l.endUs)],
      [
        ('line_0.png', 4000000, 4500000),
        ('line_1.png', 4500000, 6000000),
        ('line_2.png', 6000000, 7000000),
        ('line_4.png', 7500000, 8000000),
      ],
      reason: 'cut to the overlay; the pause is left out',
    );
    expect(rendered, [0, 1, 2, 4]);
    expect(
      [for (final u in lines[1].units) (u.startUs, u.fadeUs)],
      [(4500000, 100000), (4600000, 120000)],
      reason: 'word by word, fading as the preview does',
    );
    expect(lines[2].units.length, 1, reason: 'no word times: one unit');
    for (final unit in [for (final l in lines) ...l.units]) {
      expect(unit.rects.length % 4, 0);
      expect(unit.rects.every((v) => v > -0.1 && v < 1.1), isTrue);
    }
  });
}
