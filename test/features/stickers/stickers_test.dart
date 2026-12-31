import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/core/features/contracts/overlay_content_codec.dart';
import 'package:klipo_mobile/editor/domain/clip.dart';
import 'package:klipo_mobile/features/stickers/domain/sticker_content.dart';
import 'package:klipo_mobile/features/stickers/stickers_overlay_kind.dart';
import 'package:klipo_mobile/overlays/loop_frame.dart';
import 'package:klipo_mobile/projects/data/overlay_codec.dart';

void main() {
  test('a sticker keeps its JSON through its codec, and as unknown content '
      'without the feature', () {
    final codecs = OverlayContentCodecs([stickerCodec]);
    final json = <String, Object?>{
      'id': 's',
      'startUs': 1000000,
      'durationUs': 3000000,
      'centerX': 0.5,
      'centerY': 0.5,
      'scale': 1.0,
      'rotationDegrees': 0.0,
      'type': 'sticker',
      'codepoint': '1f600',
    };
    final overlay = OverlayCodec.decode(json, codecs: codecs);
    expect(overlay.content, const StickerContent('1f600'));
    expect(OverlayCodec.encode(overlay, codecs: codecs), json);
    expect(OverlayCodec.encode(OverlayCodec.decode(json)), json);
    // A cut moves the loop phase, which is saved only when it is not zero.
    final cut = const StickerContent('1f600')
        .advancedBy(const TimelineUs(800000));
    expect(cut, const StickerContent('1f600', offsetUs: 800000));
    expect(cut.advancedBy(const TimelineUs(200000)).offsetUs, 1000000);
    final cutJson = {...json, 'offsetUs': 800000};
    expect(OverlayCodec.decode(cutJson, codecs: codecs).content, cut);
    expect(
      OverlayCodec.encode(
        OverlayCodec.decode(cutJson, codecs: codecs),
        codecs: codecs,
      ),
      cutJson,
    );
    // A code point that is no catalog file name is refused.
    expect(
      () => OverlayCodec.decode({...json, 'codepoint': '../x'}, codecs: codecs),
      throwsFormatException,
    );
  });

  test('the loop frame follows the time since the overlay start', () {
    // 60 frames at 30 fps: a 2 s loop (the same cases are in LoopFrameTest.kt).
    int frame(int elapsedUs, {double frames = 60, double fps = 30}) =>
        loopFrameIndex(elapsedUs: elapsedUs, frames: frames, frameRate: fps);

    expect(loopDurationUs(60, 30), 2000000);
    expect(frame(0), 0);
    expect(frame(500000), 15);
    expect(frame(1999999), 59);
    // It loops, and a time before the start still lands inside the loop.
    expect(frame(2000000), 0);
    expect(frame(2500000), 15);
    expect(frame(-500000), 45);
    // A fractional length loops at its rounded duration.
    expect(frame(1983332, frames: 59.5), 59);
    expect(frame(1983333, frames: 59.5), 0);
  });
}
