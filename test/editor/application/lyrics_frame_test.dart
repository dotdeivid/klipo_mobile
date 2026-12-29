import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/lyrics_frame.dart';
import 'package:klipo_mobile/editor/domain/lyrics.dart';
import 'package:klipo_mobile/editor/domain/overlay.dart';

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
      'otherwise over 0.15 s': (1575000, frame(0, word, [1, 1, 0.5])),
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
      lyricsFrameAt(overlay, overlay.content as LyricsContent, 6075000),
      frame(1, whole, [0.5]),
      reason: 'timeline 6.075 s is song 3.075 s',
    );
  });
}
