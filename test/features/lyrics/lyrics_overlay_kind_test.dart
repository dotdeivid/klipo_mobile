import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/overlay.dart';
import 'package:klipo_mobile/features/lyrics/domain/lyrics_content.dart';
import 'package:klipo_mobile/features/lyrics/domain/lyrics_style.dart';
import 'package:klipo_mobile/features/lyrics/lyrics_overlay_kind.dart';
import 'package:klipo_mobile/projects/data/overlay_codec.dart';
import 'package:klipo_mobile/core/features/contracts/overlay_content_codec.dart';

void main() {
  test('lyrics keep their persisted JSON through the lyrics codec', () {
    final codecs = OverlayContentCodecs([lyricsCodec]);
    final json = <String, Object?>{
      'id': 'l',
      'startUs': 1000000,
      'durationUs': 4000000,
      'centerX': 0.5,
      'centerY': 0.7,
      'scale': 1.0,
      'rotationDegrees': 0.0,
      'type': 'lyrics',
      'lrc': '[00:01.00]<00:01.00>Hola <00:01.50>mundo',
      'style': 'wheel',
      'font': 'poppins',
      'weight': 'black',
      'sizeFraction': 0.05,
      'color': 0xFFFFFFFF,
      'background': 0xB3000000,
      'songOffsetUs': 2000000,
      'audioId': 'm',
      'alignedLrc': '[00:01.00]<00:01.00>Hola <00:01.40>mundo',
      'lockedToAudio': true,
    };
    final overlay = OverlayCodec.decode(json, codecs: codecs);
    final content = overlay.content as LyricsContent;
    expect(
      (
        content.style,
        content.weight,
        content.audioId,
        content.lockedToAudio,
        content.lines.single.words.last.startUs,
      ),
      (LyricsStyle.wheel, OverlayWeight.black, 'm', true, 1400000),
    );
    expect(OverlayCodec.encode(overlay, codecs: codecs), json);
    // Without the feature the same data is kept as it is.
    final kept = OverlayCodec.decode(json);
    expect(OverlayCodec.encode(kept), json);
    // Lyrics saved before locking existed open unlocked, and save as such.
    final unlocked = Map.of(json)..remove('lockedToAudio');
    final opened = OverlayCodec.decode(unlocked, codecs: codecs);
    expect(opened.content.lockedToAudio, isFalse);
    expect(OverlayCodec.encode(opened, codecs: codecs), unlocked);
    // Lyrics saved before the weight existed take their style's.
    final older = Map.of(json)..remove('weight');
    for (final (style, weight) in [
      ('wheel', OverlayWeight.bold),
      ('block', OverlayWeight.black),
    ]) {
      final decoded = OverlayCodec.decode({
        ...older,
        'style': style,
      }, codecs: codecs).content;
      expect((decoded as LyricsContent).weight, weight, reason: style);
    }
  });
}
