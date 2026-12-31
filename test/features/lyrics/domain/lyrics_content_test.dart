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

  test('word times found by listening follow their lyrics', () {
    final plain = LyricsContent(lrc: '[00:01.00]Loca vos');
    final aligned = plain.withAlignment(
      '[00:01.00]<00:01.00>Loca <00:01.50>vos',
    );
    expect(plain.lines.single.hasWordTiming, isFalse);
    expect(aligned.lines.single.words.last.startUs, 1500000);
    expect(aligned.lrc, plain.lrc);
    // Other changes keep them; new lyrics drop them.
    expect(aligned.withStyle(LyricsStyle.wheel).alignedLrc, aligned.alignedLrc);
    expect(aligned.copyWith(color: 0xFF000000).timedLrc, aligned.alignedLrc);
    expect(aligned.copyWith(lrc: '[00:01.00]Otra').alignedLrc, isNull);
    expect(aligned == plain, isFalse);
  });

  test('lyrics lock to their song only while they follow it', () {
    final song = LyricsContent(lrc: '[00:01.00]Loca vos', audioId: 'm');
    final locked = song.withLockedToAudio(true);
    expect((song.linkedAudioId, song.lockedToAudio), ('m', false));
    expect(locked.lockedToAudio, isTrue);
    expect(locked == song, isFalse);
    // Edits, new text and word times keep the lock.
    expect(locked.withStyle(LyricsStyle.wheel).lockedToAudio, isTrue);
    expect(locked.copyWith(lrc: '[00:01.00]Otra').lockedToAudio, isTrue);
    expect(
      locked.withAlignment('[00:01.00]<00:01.00>Loca').lockedToAudio,
      isTrue,
    );
    // Without a song there is nothing to be locked to.
    expect(locked.unlinked(0).lockedToAudio, isFalse);
    expect(
      LyricsContent(lrc: 'x').withLockedToAudio(true).lockedToAudio,
      isFalse,
    );
  });
}
