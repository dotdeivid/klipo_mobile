import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/overlay.dart';
import 'package:klipo_mobile/editor/domain/overlay_motion.dart';
import 'package:klipo_mobile/projects/data/overlay_codec.dart';
import 'package:klipo_mobile/core/features/contracts/overlay_content_codec.dart';

import '../../helpers/overlay_faker.dart';

void main() {
  test('overlay kinds are read by their codec, unknown ones are kept', () {
    Map<String, Object?> json(String type, Map<String, Object?> content) => {
      'id': 'o',
      'startUs': 1000000,
      'durationUs': 2000000,
      'centerX': 0.5,
      'centerY': 0.5,
      'scale': 1.0,
      'rotationDegrees': 0.0,
      'type': type,
      ...content,
    };
    final codecs = OverlayContentCodecs([
      OverlayContentCodec<FakeSyncedContent>(
        type: 'synced',
        decode: (json) => FakeSyncedContent(json['offset'] as int),
        encode: (content) => {'offset': content.songOffsetUs},
      ),
    ]);
    final cases = <String, (OverlayContentCodecs, Map<String, Object?>)>{
      'a registered kind': (codecs, json('synced', {'offset': 7})),
      'an unregistered kind': (
        codecs,
        json('sticker', {
          'pack': {
            'name': 'x',
            'tags': [1, 2],
          },
        }),
      ),
      'a kind whose feature is off': (
        OverlayContentCodecs.none,
        json('synced', {'offset': 7}),
      ),
    };
    for (final MapEntry(key: name, value: (used, input)) in cases.entries) {
      final overlay = OverlayCodec.decode(input, codecs: used);
      expect(OverlayCodec.encode(overlay, codecs: used), input, reason: name);
    }
    expect(
      OverlayCodec.decode(
        json('synced', {'offset': 7}),
        codecs: codecs,
      ).content,
      const FakeSyncedContent(7),
    );
    expect(
      OverlayCodec.decode(json('sticker', {})).content,
      isA<UnknownContent>().having((c) => c.type, 'type', 'sticker'),
    );
    expect(
      () => OverlayCodec.decode({...json('x', {}), 'type': null}),
      throwsFormatException,
    );
  });

  test(
    'overlay motion round-trips; files without it, or with junk, have none',
    () {
      const motion = OverlayMotion(
        entry: MotionEdge(OverlayMotionKind.letters, 1000000),
        exit: MotionEdge(OverlayMotionKind.slide, 500000),
      );
      final json = OverlayCodec.encode(fakeOverlay(motion: motion));
      expect(OverlayCodec.decode(json).motion, motion);
      expect(
        OverlayCodec.encode(fakeOverlay()).containsKey('motion'),
        isFalse,
        reason: 'no effect, no key',
      );
      final cases = <String, Object?>{
        'absent': null,
        'not a map': 3,
        'unknown kind': {
          'entry': {'kind': 'spin', 'us': 500000},
        },
        'no length': {
          'exit': {'kind': 'fade', 'us': 0},
        },
      };
      for (final MapEntry(key: name, value: value) in cases.entries) {
        expect(
          OverlayCodec.decode({...json, 'motion': value}).motion,
          OverlayMotion.none,
          reason: name,
        );
      }
      // The key is the overlay's: a kind nobody reads does not keep it.
      final unknown = OverlayCodec.decode({
        'id': 'o',
        'startUs': 0,
        'durationUs': 1000000,
        'centerX': 0.5,
        'centerY': 0.5,
        'scale': 1.0,
        'rotationDegrees': 0.0,
        'motion': json['motion'],
        'type': 'sticker',
        'pack': 'x',
      });
      expect(unknown.motion, motion);
      expect((unknown.content as UnknownContent).fields, {
        'type': 'sticker',
        'pack': 'x',
      });
    },
  );
}
