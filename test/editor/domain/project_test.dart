import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/project.dart';

import '../../helpers/clip_faker.dart';

void main() {
  // Timeline: clip 0 = [0, 2s), clip 1 = [2s, 5s), clip 2 = [5s, 6s].
  final project = Project([
    fakeClip(sourceDurationUs: 4000000, startUs: 1000000, endUs: 3000000),
    fakeClip(sourceDurationUs: 3000000),
    fakeClip(sourceDurationUs: 9000000, startUs: 8000000, endUs: 9000000),
  ]);

  test('locate maps timeline positions to clip and offset', () {
    final cases = <String, (int, ClipLocation?)>{
      'start of timeline': (0, const ClipLocation(0, 0)),
      'inside first clip': (1500000, const ClipLocation(0, 1500000)),
      'cut belongs to next clip': (2000000, const ClipLocation(1, 0)),
      'just before a cut': (4999999, const ClipLocation(1, 2999999)),
      'end of timeline': (6000000, const ClipLocation(2, 1000000)),
      'past the end clamps': (9000000, const ClipLocation(2, 1000000)),
      'negative clamps to start': (-5, const ClipLocation(0, 0)),
    };
    for (final MapEntry(key: name, value: (position, expected))
        in cases.entries) {
      expect(project.locate(position), expected, reason: name);
    }
    expect(Project().locate(0), isNull, reason: 'empty project');
  });

  test('globalPosition is the inverse of locate and clamps', () {
    final cases = <String, (int, int, int)>{
      'first clip': (0, 500000, 500000),
      'start of second clip': (1, 0, 2000000),
      'inside third clip': (2, 250000, 5250000),
      'offset past clip end clamps': (1, 9000000, 5000000),
      'index past last clamps': (7, 0, 5000000),
    };
    for (final MapEntry(key: name, value: (index, offset, expected))
        in cases.entries) {
      expect(project.globalPosition(index, offset), expected, reason: name);
    }
    for (final position in [0, 1999999, 2000000, 5500000, 6000000]) {
      final location = project.locate(position)!;
      expect(
        project.globalPosition(location.clipIndex, location.offsetUs),
        position,
        reason: 'round trip at $position',
      );
    }
    expect(project.durationUs, 6000000);
  });
}
