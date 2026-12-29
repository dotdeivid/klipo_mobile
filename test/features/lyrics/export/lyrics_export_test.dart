import 'package:klipo_mobile/editor/domain/media_time.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/overlay.dart';
import 'package:klipo_mobile/features/lyrics/application/lyrics_piece.dart';
import 'package:klipo_mobile/features/lyrics/domain/lyrics_content.dart';
import 'package:klipo_mobile/features/lyrics/domain/lyrics_style.dart';
import 'package:klipo_mobile/features/lyrics/export/lyrics_export.dart';

import '../../../helpers/cache_faker.dart';

void main() {
  test('the lyrics scene is sent in timeline time', () async {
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
      startUs: TimelineUs(4000000),
      durationUs: TimelineUs(4000000),
    );
    final rendered = <int>[];
    final scene = (await lyricsSceneExport(testCaches(), overlay, content, 40, (
      c,
      piece,
      fontSize,
      png,
    ) async {
      rendered.add(piece);
      return 'piece_$piece.png';
    }, const []))!;

    expect(
      [for (final s in scene.shots) (s.startUs, s.endUs)],
      [
        (4000000, 4500000),
        (4500000, 6000000),
        (6000000, 7000000),
        (7500000, 8000000),
      ],
      reason: 'cut to the overlay; the pause is left out',
    );
    expect(rendered, [0, 1, 2, 4], reason: 'each piece rendered once');
    expect(scene.pieces[scene.shots[1].sprites.first.piece], 'piece_1.png');
    expect(
      [for (final s in scene.shots[1].sprites) s.keyTimes],
      [
        [4500000, 4600000],
        [4600000, 4720000],
      ],
      reason: 'word by word, fading as the preview does',
    );
    for (final sprite in [for (final s in scene.shots) ...s.sprites]) {
      expect(sprite.keys.length, sprite.keyTimes.length * 6);
      expect(sprite.clip.length % 4, 0);
    }

    // A typewriter cursor blinks; nothing in range sends no scene.
    final typed = await lyricsSceneExport(
      testCaches(),
      overlay,
      content.copyWith(style: LyricsStyle.typewriter),
      40,
      (c, piece, f, png) async => '$piece',
      const [],
    );
    expect(typed!.shots.first.sprites.last.blinkPeriodUs, greaterThan(0));
    expect(typed.pieces, contains('${LyricsPiece.cursor}'));
    final empty = await lyricsSceneExport(
      testCaches(),
      overlay,
      content.copyWith(lrc: '[00:01.00]\n'),
      40,
      (c, piece, f, png) async => '$piece',
      const [],
    );
    expect(empty, isNull);
  });
}
