import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/features/lyrics/application/lyrics_caches.dart';
import 'package:klipo_mobile/features/lyrics/application/lyrics_layout.dart';
import 'package:klipo_mobile/features/lyrics/application/lyrics_piece.dart';
import 'package:klipo_mobile/features/lyrics/application/styles/lyrics_styles.dart';
import 'package:klipo_mobile/features/lyrics/domain/lyrics_content.dart';
import 'package:klipo_mobile/features/lyrics/domain/lyrics_style.dart';
import 'package:klipo_mobile/overlays/sprite_scene.dart';

import '../../../helpers/cache_faker.dart';

void main() {
  late LyricsCaches caches;
  setUp(() => caches = LyricsCaches.of(testCaches()));

  // Two word-timed lines, then one with only a line time.
  const lrc =
      '[00:01.00]<00:01.00>Uno <00:01.40>dos\n'
      '[00:03.00]<00:03.00>Tres <00:03.20>cuatro\n'
      '[00:05.00]Cinco seis\n';

  SpriteFrame frame(LyricsStyle style, int songUs) => lyricsSceneOf(
    caches,
    LyricsContent(lrc: lrc, style: style),
    0,
  ).frameAt(songUs)!;
  List<int> pieces(SpriteFrame f) => [for (final s in f.sprites) s.piece];
  SpritePose poseOf(SpriteFrame f, int piece) =>
      f.sprites.firstWhere((s) => s.piece == piece).pose;

  test('typewriter types letters down the page behind a blinking cursor', () {
    const style = LyricsStyle.typewriter;
    final cases = <String, (int, List<int>)>{
      'the dots first, cursor after them': (
        500000,
        [LyricsPiece.waiting, LyricsPiece.cursor],
      ),
      'letters of "uno" spread until "dos" (0.4 s)': (
        1150000,
        [LyricsPiece.waiting, 0, 0, LyricsPiece.cursor],
      ),
      'the cursor blinks off at the end of each second': (
        1900000,
        [LyricsPiece.waiting, 0, 0, 0, 0, 0, 0],
      ),
      'earlier lines stay whole; the next is typed below, "tres" in 0.2 s': (
        3050000,
        [LyricsPiece.waiting, 0, 1, 1, LyricsPiece.cursor],
      ),
      'without word times the line shows whole': (
        5100000,
        [LyricsPiece.waiting, 0, 1, 2, LyricsPiece.cursor],
      ),
    };
    for (final MapEntry(key: name, value: (songUs, expected))
        in cases.entries) {
      expect(pieces(frame(style, songUs)), expected, reason: name);
    }
    final typing = frame(style, 3050000);
    expect(
      poseOf(typing, 1).cy,
      greaterThan(poseOf(typing, 0).cy),
      reason: 'line 1 below line 0',
    );

    // Words sharing a start type one after another, never at once.
    final shared = lyricsSceneOf(
      caches,
      LyricsContent(
        lrc: '[00:01.00]<00:01.00>ab <00:01.00>cd <00:02.00>x',
        style: style,
      ),
      null,
    );
    expect(
      [
        for (final songUs in [1050000, 1200000, 1400000])
          pieces(shared.frameAt(songUs)!).where((p) => p == 0).length,
      ],
      [1, 2, 3],
      reason: '"ab" then "cd", 0.17 s per letter',
    );

    // A line that does not fit the page clears it.
    final long = [
      for (var i = 0; i < LyricsLayout.typewriterRows + 1; i++)
        '[00:${(i + 1).toString().padLeft(2, '0')}.00]Fila $i',
    ].join('\n');
    final paged = lyricsSceneOf(
      caches,
      LyricsContent(lrc: long, style: style),
      null,
    ).frameAt((LyricsLayout.typewriterRows + 1) * 1000000 + 500000)!;
    expect(pieces(paged), [LyricsLayout.typewriterRows, LyricsPiece.cursor]);
  });

  test('teleprompter and wheel move whole lines around the current one', () {
    // Teleprompter at rest on line 1: line 0 above and line 2 below, dim
    // and smaller; mid-change the list is between both places.
    final rest = frame(LyricsStyle.teleprompter, 4000000);
    expect(pieces(rest), [0, 1, 2]);
    expect(poseOf(rest, 1), const SpritePose());
    expect(poseOf(rest, 0).cy, lessThan(0.5));
    expect(poseOf(rest, 2).cy, greaterThan(0.5));
    expect([poseOf(rest, 0).alpha, poseOf(rest, 0).sx], [0.5, 0.85]);
    final moving = frame(LyricsStyle.teleprompter, 4900000);
    expect(poseOf(moving, 2).cy, inExclusiveRange(0.5, poseOf(rest, 2).cy));

    // Wheel: one line, rising while sung; mid-turn both lines are flat and
    // half faded.
    final first = frame(LyricsStyle.wheel, 1000000);
    final later = frame(LyricsStyle.wheel, 2000000);
    expect(pieces(later), [0]);
    expect(poseOf(later, 0).cy, lessThan(poseOf(first, 0).cy));
    final turning = frame(LyricsStyle.wheel, 3000000);
    expect(pieces(turning), [0, 1]);
    for (final sprite in turning.sprites) {
      expect(sprite.pose.alpha, closeTo(0.5, 0.1));
      expect(sprite.pose.sy, lessThan(1));
    }
  });
}
