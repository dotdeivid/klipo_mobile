import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/overlay.dart';
import 'package:klipo_mobile/features/lyrics/domain/lyrics_content.dart';
import 'package:klipo_mobile/features/lyrics/domain/lyrics_style.dart';

void main() {
  test('a new animation takes its defaults but keeps what the user chose', () {
    const lrc = '[00:01.00]Loca';
    final defaults = LyricsContent(lrc: lrc);
    final chosen = LyricsContent(
      lrc: lrc,
      font: OverlayFont.montserrat,
      weight: OverlayWeight.regular,
      sizeFraction: 0.1,
      color: 0xFFFFD60A,
      background: 0xB3000000,
    );
    for (final (name, from, font, weight, size) in [
      (
        'defaults follow',
        defaults,
        OverlayFont.shareTechMono,
        OverlayWeight.bold,
        0.03,
      ),
      (
        'choices stay',
        chosen,
        OverlayFont.montserrat,
        OverlayWeight.regular,
        0.1,
      ),
    ]) {
      final typed = from.withStyle(LyricsStyle.typewriter);
      expect(
        (typed.style, typed.font, typed.weight, typed.sizeFraction),
        (LyricsStyle.typewriter, font, weight, size),
        reason: name,
      );
      expect(
        (typed.color, typed.background, typed.lrc),
        (from.color, from.background, from.lrc),
        reason: name,
      );
    }
  });
}
