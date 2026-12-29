import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/features/lyrics/application/lyrics_layout.dart';
import 'package:klipo_mobile/features/lyrics/application/styles/lyrics_styles.dart';
import 'package:klipo_mobile/features/lyrics/domain/lyrics_content.dart';
import 'package:klipo_mobile/features/lyrics/domain/lyrics_style.dart';
import 'package:klipo_mobile/features/lyrics/lyrics_text_sheet.dart';

void main() {
  test('the panel preview shows the first sung line whole, in every style', () {
    // Metadata and a pause before the first line; word-timed or not.
    const songs = {
      'word-timed':
          '[ar:Tan Biónica]\n'
          '[00:00.50]\n'
          '[00:01.00]<00:01.00>Loca, <00:01.40>vos <00:01.70>no '
          '<00:02.00>entendés <00:02.60>nada\n'
          '[00:04.00]<00:04.00>Se <00:04.30>fueron\n',
      'line-timed':
          '[00:01.00]Loca, vos no entendés nada\n'
          '[00:04.00]Se fueron\n',
    };
    for (final MapEntry(key: name, value: lrc) in songs.entries) {
      final opening = LyricsPanelPreview.openingOf(lrc);
      for (final style in LyricsStyle.values) {
        final content = LyricsContent(lrc: opening, style: style);
        final line = content.lines.singleWhere((l) => l.text.isNotEmpty);
        expect(line.text, 'Loca, vos no entendés nada', reason: name);

        final layout = LyricsLayout(content);
        final frame = lyricsSceneFor(
          layout,
          line.startUs,
        ).frameAt(LyricsPanelPreview.wholeAt(line));
        final lineIndex = content.lines.indexOf(line);
        // Some styles draw each word as its own sprite of the line.
        final sprites = [...?frame?.sprites.where((s) => s.piece == lineIndex)];
        final reason = '$name, $style';
        expect(sprites, isNotEmpty, reason: reason);
        expect([for (final s in sprites) s.pose.alpha], everyElement(1));
        // Every word (or letter) of the line shows.
        final units = layout.unitRects(lineIndex).expand((u) => u).toList();
        if (sprites.every((s) => s.clip.isNotEmpty)) {
          expect(
            [for (final s in sprites) ...s.clip],
            containsAll(units),
            reason: reason,
          );
        }
        expect(inkOf(layout, frame!).isEmpty, isFalse, reason: reason);
        layout.dispose();
      }
    }
  });
}
