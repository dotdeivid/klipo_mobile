import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/features/lyrics/application/lyrics_caches.dart';
import 'package:klipo_mobile/features/lyrics/application/lyrics_layout.dart';
import 'package:klipo_mobile/features/lyrics/domain/lyrics_content.dart';

import '../../../helpers/cache_faker.dart';

void main() {
  test('block rows mix a few sizes, stay inside the box, and repeat', () {
    const long =
        '[00:01.00] Loca vos no entendés nada del amor, tengo ganas locas '
        'de volver como flores que volvieron a crecer';
    final cases = {
      'words wrap into rows': long,
      'a word wider than the box wraps too': '[00:01.00] ${'la' * 40}',
    };
    LyricsLayout layoutOf(String lrc) =>
        LyricsCaches.of(testCaches()).layoutOf(LyricsContent(lrc: lrc));
    for (final MapEntry(key: name, value: lrc) in cases.entries) {
      final layout = layoutOf(lrc);
      final rects = layout.unitRects(0).expand((unit) => unit).toList();
      // Unit rects are grown by a tenth of an em (of the largest size at
      // most) beyond the glyphs.
      final slack =
          0.1 * LyricsLayout.blockSizes.last / 11 + 1e-6; // Block is 11 em
      expect(
        rects.every((r) => r.left >= -slack && r.right <= 1 + slack),
        isTrue,
        reason: name,
      );
      expect(rects.length, greaterThan(1), reason: name);
      // Laid out again, a line takes the same sizes.
      expect(layoutOf(lrc).unitRects(0), layout.unitRects(0), reason: name);
    }

    // A word's band follows its size: a long line uses more than one, and
    // never more than there are.
    // (No accents, commas or Q: their room would add heights of its own.)
    const plain =
        '[00:01.00] Loca vos no sabes nada del amor tengo ganas locas de '
        'volver como flores tan locas de crecer';
    final heights = {
      for (final r in layoutOf(plain).unitRects(0).expand((unit) => unit))
        (r.height * layoutOf(plain).pieceSize(0).height).round(),
    };
    expect(heights.length, inInclusiveRange(2, LyricsLayout.blockSizes.length));
  });
}
