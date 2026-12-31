import 'package:klipo_mobile/editor/domain/media_time.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/clip_speed.dart';
import 'package:klipo_mobile/editor/domain/overlay.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/editor/domain/structure_edits.dart';
import 'package:klipo_mobile/features/lyrics/application/lyrics_caches.dart';
import 'package:klipo_mobile/features/lyrics/application/lyrics_frame.dart';
import 'package:klipo_mobile/features/lyrics/application/lyrics_piece.dart';
import 'package:klipo_mobile/features/lyrics/application/styles/lyrics_styles.dart';
import 'package:klipo_mobile/features/lyrics/domain/lyrics_content.dart';
import 'package:klipo_mobile/overlays/sprite_scene.dart';

import '../../../helpers/cache_faker.dart';
import '../../../helpers/clip_faker.dart';

void main() {
  late LyricsCaches caches;
  setUp(() => caches = LyricsCaches.of(testCaches()));

  test('lyrics frames reveal by the coarser granularity and fade in', () {
    // Line 0 has word times (words 0.1 s apart), line 1 only a line time,
    // then a pause.
    final content = LyricsContent(
      lrc:
          '[00:01.00]<00:01.00>Uno <00:01.10>dos <00:01.50>tres\n'
          '[00:03.00]Sin palabras\n'
          '[00:05.00]',
    );
    // What shows: each drawn piece with its opacity.
    List<(int, double)>? shown(SpriteFrame? frame) =>
        frame?.sprites.map((s) => (s.piece, s.pose.alpha)).toList();
    List<(int, double)>? at(int songUs, {int? fragmentStartUs}) =>
        shown(lyricsSceneOf(caches, content, fragmentStartUs).frameAt(songUs));

    final cases = <String, (int, List<(int, double)>?)>{
      'before the first line nothing shows': (900000, null),
      'a word fades over the time to the next word (0.1 s)': (
        1050000,
        [(0, 0.5)],
      ),
      'otherwise by its length: "tres" over 0.16 s': (
        1580000,
        [(0, 1), (0, 1), (0, 0.5)],
      ),
      'settled until the line ends': (2900000, [(0, 1), (0, 1), (0, 1)]),
      'a line without word times is revealed whole': (3075000, [(1, 0.5)]),
      'a pause shows nothing': (5500000, null),
    };
    for (final MapEntry(key: name, value: (songUs, expected))
        in cases.entries) {
      expect(at(songUs), expected, reason: name);
    }
    expect(
      [
        for (final songUs in [400000, 900000, 1000000, 3500000])
          at(songUs, fragmentStartUs: 500000),
      ],
      [
        null,
        [(LyricsPiece.waiting, 1.0)],
        null,
        [(1, 1.0)],
      ],
      reason: 'dots from the fragment start until the first line only',
    );
    expect(
      at(6000000, fragmentStartUs: 5500000),
      isNull,
      reason: 'no dots when no line is sung after the fragment start',
    );

    // The overlay's song offset and start map the timeline to the song.
    final overlay = Overlay(
      id: 'l',
      content: content.copyWith(songOffsetUs: 1000000),
      startUs: TimelineUs(4000000),
      durationUs: TimelineUs(4000000),
    );
    expect(
      shown(
        lyricsFrameAt(
          caches,
          overlay,
          overlay.content as LyricsContent,
          TimelineUs(6075000),
          [],
        ),
      ),
      [(1, 0.5)],
      reason: 'timeline 6.075 s is song 3.075 s',
    );

    // Linked to an audio, the lyrics follow it wherever it is moved,
    // even partly before 0, at its speed.
    final linked = content.copyWith(audioId: 'song');
    final linkedOverlay = overlay.copyWith(content: linked);
    for (final (audioStartUs, speed, timelineUs) in [
      (2000000, 1.0, 5075000), // song 3.075 s
      (-1000000, 1.0, 2075000),
      (0, 2.0, 1537500), // twice as fast: 3.075 s of song in 1.5375 s
    ]) {
      final audio = fakeAudio(id: 'song', sourceDurationUs: 20000000).copyWith(
        timelineStartUs: TimelineUs(audioStartUs),
        speed: ClipSpeed(base: speed),
      );
      expect(
        shown(
          lyricsFrameAt(caches, linkedOverlay, linked, TimelineUs(timelineUs), [
            audio,
          ]),
        ),
        [(1, 0.5)],
        reason: 'audio at $audioStartUs, ${speed}x',
      );
    }

    // Split, its right part moved 2 s later: the lyrics follow only their
    // own (left) part, running on past its end at 1x, not the cut piece nor
    // a duplicate of the same song.
    final whole = fakeAudio(
      id: 'song',
      sourceUri: 'content://song',
      sourceDurationUs: 20000000,
    );
    final left = whole.copyWith(endUs: SourceUs(2000000));
    final right = whole.copyWith(
      id: 'part',
      startUs: SourceUs(2000000),
      timelineStartUs: TimelineUs(4000000),
    );
    final duplicate = whole.copyWith(
      id: 'copy',
      timelineStartUs: TimelineUs(8000000),
    );
    expect(
      shown(
        lyricsFrameAt(caches, linkedOverlay, linked, TimelineUs(3075000), [
          left,
          duplicate,
          right,
        ]),
      ),
      [(1, 0.5)],
      reason: 'split audio, right part moved',
    );

    // Its audio removed, the lyrics stay at the song time they had, on
    // their own offset; a piece cut from it is not followed.
    final video = fakeClip(id: 'v', sourceDurationUs: 20000000);
    for (final (name, audios, removed) in [
      (
        'moved audio',
        [whole.copyWith(timelineStartUs: TimelineUs(2000000))],
        'song',
      ),
      (
        'split audio',
        [left, right.copyWith(timelineStartUs: TimelineUs(9000000))],
        'song',
      ),
    ]) {
      final edited = Project([video])
          .copyWith(audios: audios, overlays: [linkedOverlay])
          .remove(removed);
      final kept = edited.overlays.single;
      expect(
        shown(
          lyricsFrameAt(
            caches,
            kept,
            kept.content as LyricsContent,
            TimelineUs(5075000),
            edited.audios,
          ),
        ),
        shown(
          lyricsFrameAt(
            caches,
            linkedOverlay,
            linked,
            TimelineUs(5075000),
            audios,
          ),
        ),
        reason: '$name removed',
      );
    }
  });
}
