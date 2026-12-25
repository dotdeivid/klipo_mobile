import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/clip.dart';
import 'package:klipo_mobile/editor/domain/canvas_format.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/editor/domain/project_edits.dart';

import '../../helpers/clip_faker.dart';

void main() {
  // Clip "a" shows [2s, 8s] of a 10 s source.
  Clip trimmed() => fakeClip(id: 'a', startUs: 2000000, endUs: 8000000);

  test('trimStart and trimEnd trim, recover and clamp to the source', () {
    final original = trimmed();
    final project = Project([original]);
    final cases = <String, (Project, int, int)>{
      'start inward': (project.trimStart('a', 3000000), 3000000, 8000000),
      'start outward recovers': (
        project.trimStart('a', 500000),
        500000,
        8000000,
      ),
      'start stops at source start': (project.trimStart('a', -9), 0, 8000000),
      'start keeps the minimum length': (
        project.trimStart('a', 9000000),
        8000000 - minClipDurationUs,
        8000000,
      ),
      'end inward': (project.trimEnd('a', 7000000), 2000000, 7000000),
      'end outward recovers': (project.trimEnd('a', 9500000), 2000000, 9500000),
      'end stops at source end': (
        project.trimEnd('a', 99000000),
        2000000,
        10000000,
      ),
      'end keeps the minimum length': (
        project.trimEnd('a', 0),
        2000000,
        2000000 + minClipDurationUs,
      ),
    };
    for (final MapEntry(key: name, value: (result, start, end))
        in cases.entries) {
      expect(result.clips.single.startUs, start, reason: name);
      expect(result.clips.single.endUs, end, reason: name);
    }
    expect(identical(project.trimStart('missing', 0), project), isTrue);
    expect(identical(project.trimEnd('a', 8000000), project), isTrue);
    expect(
      (original.startUs, original.endUs),
      (2000000, 8000000),
      reason: 'original untouched',
    );
  });

  test('splitAt cuts inside a clip and refuses edges', () {
    // Timeline: "a" = [0, 6s), "b" = [6s, 16s].
    final project = Project([trimmed(), fakeClip(id: 'b')]);
    final split = project.splitAt(1500000, newId: () => 'a2');
    expect(split.clips.map((c) => c.id), ['a', 'a2', 'b']);
    expect((split.clips[0].startUs, split.clips[0].endUs), (2000000, 3500000));
    expect((split.clips[1].startUs, split.clips[1].endUs), (3500000, 8000000));
    expect(split.clips[1].sourceUri, split.clips[0].sourceUri);
    expect(split.durationUs, project.durationUs);
    expect(
      (split.clips[0].limitEndUs, split.clips[1].limitStartUs),
      (3500000, 3500000),
      reason: 'each part is bounded by the cut',
    );
    final regrown = split.trimEnd('a', 9000000).trimStart('a2', 0);
    expect(
      (regrown.clips[0].endUs, regrown.clips[1].startUs),
      (3500000, 3500000),
      reason: 'trims cannot grow a part past the cut',
    );

    final noOps = <String, int>{
      'start of timeline': 0,
      'on the cut between clips': 6000000,
      'end of timeline': 16000000,
      'too close to a clip start': 6000000 + minClipDurationUs - 1,
      'too close to a clip end': 6000000 - minClipDurationUs + 1,
    };
    for (final MapEntry(key: name, value: position) in noOps.entries) {
      expect(
        identical(project.splitAt(position), project),
        isTrue,
        reason: name,
      );
    }
  });

  test('remove deletes a clip without leaving gaps', () {
    final project = Project([
      fakeClip(id: 'a'),
      fakeClip(id: 'b', startUs: 1000000, endUs: 4000000),
      fakeClip(id: 'c'),
    ]);
    final removed = project.remove('b');
    expect(removed.clips.map((c) => c.id), ['a', 'c']);
    expect(removed.durationUs, 20000000);
    expect(removed.locate(10000000)?.clipIndex, 1, reason: '"c" moved back');
    expect(identical(project.remove('missing'), project), isTrue);
    final single = Project([fakeClip(id: 'only')]);
    expect(
      identical(single.remove('only'), single),
      isTrue,
      reason: 'last clip',
    );
  });

  test('sourceAt and positionOf keep a frame across trims', () {
    final first = fakeClip(id: 'a', endUs: 4000000);
    final second = fakeClip(id: 'b', startUs: 2000000, endUs: 8000000);
    final project = Project([first, second]);
    // 5 s on the timeline is 1 s into "b", i.e. its source at 3 s.
    final point = project.sourceAt(5000000)!;
    expect((point.clipId, point.sourceUs), ('b', 3000000));

    final cases = <String, (Project, int?)>{
      'earlier clip trimmed: frame moves with it': (
        project.trimStart('a', 1000000),
        4000000,
      ),
      'own clip trimmed before the frame': (
        project.trimStart('b', 2500000),
        4500000,
      ),
      'frame trimmed away: closest kept frame': (
        project.trimStart('b', 3500000),
        4000000,
      ),
      'frame trimmed from the end: last frame': (
        project.trimEnd('b', 2500000),
        4499000,
      ),
      'clip removed': (project.remove('b'), null),
    };
    for (final MapEntry(key: name, value: (edited, expected))
        in cases.entries) {
      expect(edited.positionOf(point), expected, reason: name);
    }
  });

  test('edits keep the project canvas', () {
    final project = Project([fakeClip(id: 'a')], CanvasFormat.portrait9x16);
    final edited = <String, Project>{
      'trimStart': project.trimStart('a', 1000000),
      'trimEnd': project.trimEnd('a', 9000000),
      'splitAt': project.splitAt(5000000, newId: () => 'b'),
    };
    for (final MapEntry(key: name, value: result) in edited.entries) {
      expect(result.canvas, CanvasFormat.portrait9x16, reason: name);
    }
  });

  test('append adds clips at the end', () {
    final first = fakeClip(id: 'a', endUs: 4000000);
    final project = Project([first], CanvasFormat.square);
    final added = [fakeClip(id: 'b'), fakeClip(id: 'c')];

    final appended = project.append(added);
    expect(appended.clips.map((c) => c.id), ['a', 'b', 'c']);
    expect(appended.durationUs, 24000000);
    expect(appended.canvas, CanvasFormat.square);
    expect(project.append([]).clips, project.clips);
  });
}
