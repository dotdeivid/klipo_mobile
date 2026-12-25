import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/playback_plan.dart';
import 'package:klipo_mobile/editor/domain/clip_transform.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/editor/domain/project_edits.dart';

import '../../helpers/clip_faker.dart';

void main() {
  test('contiguous parts of a source play as one item', () {
    // A 10 s source split twice, then its middle part [3s, 6s) removed, and
    // a second source appended.
    final source = fakeClip(id: 'a', sourceUri: 'content://a');
    final ids = ['b', 'c'].iterator;
    final project =
        Project([source, fakeClip(id: 'x', sourceUri: 'content://x')])
            .splitAt(3000000, newId: () => (ids..moveNext()).current)
            .splitAt(6000000, newId: () => (ids..moveNext()).current);
    final plan = PlaybackPlan.of(project);
    expect(plan.items.map((i) => (i.sourceUri, i.startUs, i.endUs)), [
      ('content://a', 0, 10000000),
      ('content://x', 0, 10000000),
    ], reason: 'splits with nothing removed are merged');

    final cut = PlaybackPlan.of(project.remove('b'));
    expect(cut.items.map((i) => (i.startUs, i.endUs, i.timelineStartUs)), [
      (0, 3000000, 0),
      (6000000, 10000000, 3000000),
      (0, 10000000, 7000000),
    ], reason: 'a removed part breaks continuity');

    final cases = <String, (int, ClipLocation)>{
      'inside first item': (1000000, const ClipLocation(0, 1000000)),
      'on the cut': (3000000, const ClipLocation(1, 0)),
      'inside second item': (4500000, const ClipLocation(1, 1500000)),
      'end of timeline': (17000000, const ClipLocation(2, 10000000)),
    };
    for (final MapEntry(key: name, value: (position, expected))
        in cases.entries) {
      final location = cut.locate(position)!;
      expect(location, expected, reason: name);
      expect(
        cut.timelinePosition(location.clipIndex, location.offsetUs),
        position,
        reason: 'round trip: $name',
      );
    }
  });

  test('export plan keeps differently placed parts apart', () {
    final project = Project([fakeClip(id: 'a', sourceUri: 'content://a')])
        .splitAt(4000000, newId: () => 'b');
    const zoomed = ClipTransform(scale: 2);

    final cases = <String, (Project, List<ClipTransform>)>{
      'same placement merges': (
        project.setTransform('a', zoomed).setTransform('b', zoomed),
        [zoomed],
      ),
      'different placement splits': (
        project.setTransform('b', zoomed),
        [ClipTransform.identity, zoomed],
      ),
    };
    for (final MapEntry(key: name, value: (edited, expected))
        in cases.entries) {
      final items = PlaybackPlan.forExport(edited).items;
      expect(items.map((i) => i.transform), expected, reason: name);
      expect(
        PlaybackPlan.of(edited).items,
        hasLength(1),
        reason: '$name: the preview always plays it as one item',
      );
    }
  });
}
