import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/lyrics_frame.dart';
import 'package:klipo_mobile/editor/domain/clip_speed.dart';
import 'package:klipo_mobile/editor/domain/lyrics.dart';
import 'package:klipo_mobile/editor/domain/overlay.dart';

import '../../helpers/clip_faker.dart';

void main() {
  test('lyrics frames reveal by the coarser granularity and fade in', () {
    // Line 0 has word times (words 0.1 s apart), line 1 only a line time,
    // then a pause.
    final content = LyricsContent(
      lrc:
          '[00:01.00]<00:01.00>Uno <00:01.10>dos <00:01.50>tres\n'
          '[00:03.00]Sin palabras\n'
          '[00:05.00]',
    );
    LyricsFrame frame(int line, LyricsGranularity by, List<double> o) =>
        LyricsFrame(lineIndex: line, granularity: by, opacities: o);
    const word = LyricsGranularity.word;
    const whole = LyricsGranularity.line;

    final cases = <String, (int, LyricsFrame?)>{
      'before the first line nothing shows': (900000, null),
      'a word fades over the time to the next word (0.1 s)': (
        1050000,
        frame(0, word, [0.5, 0, 0]),
      ),
      'otherwise by its length: "tres" over 0.16 s': (
        1580000,
        frame(0, word, [1, 1, 0.5]),
      ),
      'settled until the line ends': (2900000, frame(0, word, [1, 1, 1])),
      'a line without word times is revealed whole': (
        3075000,
        frame(1, whole, [0.5]),
      ),
      'a pause shows nothing': (5500000, null),
    };
    for (final MapEntry(key: name, value: (songUs, expected))
        in cases.entries) {
      expect(LyricsAnimation.at(content, songUs), expected, reason: name);
    }
    expect(
      [
        for (final songUs in [400000, 900000, 1000000, 3500000])
          LyricsAnimation.at(content, songUs, fragmentStartUs: 500000),
      ],
      [
        null,
        const LyricsFrame.waiting(),
        frame(0, word, [0, 0, 0]),
        frame(1, whole, [1]),
      ],
      reason: 'dots from the fragment start until the first line only',
    );
    expect(
      LyricsAnimation.at(content, 6000000, fragmentStartUs: 5500000),
      isNull,
      reason: 'no dots when no line is sung after the fragment start',
    );
    expect(
      LyricsAnimation.at(content, 2900000)!.settled,
      isTrue,
      reason: 'nothing fading: no repaint needed',
    );

    // The overlay's song offset and start map the timeline to the song.
    final overlay = Overlay(
      id: 'l',
      content: content.copyWith(songOffsetUs: 1000000),
      startUs: 4000000,
      durationUs: 4000000,
    );
    expect(
      lyricsFrameAt(overlay, overlay.content as LyricsContent, 6075000, []),
      frame(1, whole, [0.5]),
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
      final audio = fakeClip(id: 'song', sourceDurationUs: 20000000).copyWith(
        timelineStartUs: audioStartUs,
        speed: ClipSpeed(base: speed),
      );
      expect(
        lyricsFrameAt(linkedOverlay, linked, timelineUs, [audio]),
        frame(1, whole, [0.5]),
        reason: 'audio at $audioStartUs, ${speed}x',
      );
    }
  });
}
