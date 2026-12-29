import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/lyrics_layout.dart';
import 'package:klipo_mobile/editor/domain/overlay.dart';

void main() {
  test('lyrics rows stay inside the box', () {
    final cases = {
      'words wrap into rows': '[00:01.00] Loca vos no entendés nada de vivir',
      'a word wider than the box wraps too': '[00:01.00] ${'la' * 40}',
    };
    for (final MapEntry(key: name, value: lrc) in cases.entries) {
      final layout = LyricsLayout.of(LyricsContent(lrc: lrc));
      final rects = layout.unitRects(0).expand((unit) => unit);
      // Unit rects are grown by a tenth of an em (of an emphasized row at
      // most) beyond the glyphs.
      const slack =
          0.1 * LyricsLayout.emphasisScale / 11 + 1e-6; // Block is 11 em wide
      expect(
        rects.every((r) => r.left >= -slack && r.right <= 1 + slack),
        isTrue,
        reason: name,
      );
      expect(rects.length, greaterThan(1), reason: name);
    }
  });
}
