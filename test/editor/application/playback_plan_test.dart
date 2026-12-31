import 'package:klipo_mobile/editor/domain/media_time.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/engine/message_mapper.dart';
import 'package:klipo_mobile/editor/application/playback_plan.dart';
import 'package:klipo_mobile/editor/domain/clip_filter.dart';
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
            .splitAt(
              TimelineUs(3000000),
              newId: () => (ids..moveNext()).current,
            )
            .splitAt(
              TimelineUs(6000000),
              newId: () => (ids..moveNext()).current,
            );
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
      'inside first item': (
        1000000,
        const ClipLocation(0, TimelineUs(1000000)),
      ),
      'on the cut': (3000000, const ClipLocation(1, TimelineUs(0))),
      'inside second item': (
        4500000,
        const ClipLocation(1, TimelineUs(1500000)),
      ),
      'end of timeline': (
        17000000,
        const ClipLocation(2, TimelineUs(10000000)),
      ),
    };
    for (final MapEntry(key: name, value: (position, expected))
        in cases.entries) {
      final location = cut.locate(TimelineUs(position))!;
      expect(location, expected, reason: name);
      expect(
        cut.timelinePosition(location.clipIndex, location.offsetUs),
        position,
        reason: 'round trip: $name',
      );
    }
  });

  test('a plan that keeps the cuts of another does not merge them back', () {
    final ids = ['b'].iterator;
    final split = Project([fakeClip(id: 'a')])
        .splitAt(TimelineUs(5000000), newId: () => (ids..moveNext()).current);
    final loaded = PlaybackPlan.of(split);
    expect(loaded.items, hasLength(1));
    // The second half louder: two items. Back at the first half's volume the
    // draft would merge again, which would reload the player mid-drag.
    final louder = PlaybackPlan.of(split.setVolume('b', 1.2));
    expect(louder.items, hasLength(2));
    final back = split.setVolume('b', 1);
    expect(PlaybackPlan.of(back).items, hasLength(1));
    expect(PlaybackPlan.of(back, keepCutsOf: louder).items, hasLength(2));
    expect(
      PlaybackPlan.of(back, keepCutsOf: louder).sameRangesAs(louder),
      isTrue,
    );
  });

  test('export plan keeps differently placed parts apart', () {
    final project = Project([fakeClip(id: 'a', sourceUri: 'content://a')])
        .splitAt(TimelineUs(4000000), newId: () => 'b');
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

  test('items carry the gain of their clips', () {
    final project = Project([fakeClip(id: 'a', sourceUri: 'content://a')])
        .splitAt(TimelineUs(4000000), newId: () => 'b')
        .append([fakeClip(id: 'c')]);

    // (project, preview gains, export gains)
    final cases = <String, (Project, List<double>, List<double>)>{
      'original sound, split merged': (project, [1, 1], [1, 1]),
      'louder part splits the item': (
        project.setVolume('b', 1.5),
        [1, 1.5, 1],
        [1, 1.5, 1],
      ),
      'zero volume is silent': (project.setVolume('c', 0), [1, 0], [1, 0]),
      'video mute is live in the preview, baked in the export': (
        project.copyWith(videoMuted: true),
        [1, 1],
        [0, 0],
      ),
    };
    for (final MapEntry(key: name, value: (edited, preview, export))
        in cases.entries) {
      final plan = PlaybackPlan.of(edited);
      expect(plan.items.map((i) => i.volume), preview, reason: name);
      expect(
        PlaybackPlan.forExport(edited).items.map((i) => i.volume),
        export,
        reason: '$name (export)',
      );
    }

    final base = PlaybackPlan.of(project);
    expect(
      PlaybackPlan.of(project.setVolume('c', 0.5)).sameRangesAs(base),
      isTrue,
      reason: 'a volume change keeps the loaded ranges',
    );
    expect(
      PlaybackPlan.of(project.setVolume('b', 0.5)).sameRangesAs(base),
      isFalse,
      reason: 'splitting a merged item needs a reload',
    );
  });

  test('audios are cut to the video: before 0 and at its end', () {
    // Video: 10 s. Audios: m 6 s, n 6 s (passes the end), o 3 s (after it).
    final project = Project([fakeClip(id: 'v')]).appendAudios([
      fakeAudio(id: 'm', sourceUri: 'content://m', sourceDurationUs: 6000000),
      fakeAudio(id: 'n', sourceUri: 'content://n', sourceDurationUs: 6000000),
      fakeAudio(id: 'o', sourceUri: 'content://o', sourceDurationUs: 3000000),
    ]);
    for (final plan in [
      PlaybackPlan.of(project),
      PlaybackPlan.forExport(project),
    ]) {
      expect(plan.audioItems.map((i) => (i.sourceUri, i.startUs, i.endUs)), [
        ('content://m', 0, 6000000),
        ('content://n', 0, 4000000),
      ]);
    }
    // m slid 2 s before the start plays from 0, from 2 s of its file.
    final hanging = project.moveAudio('m', TimelineUs(-2000000));
    for (final plan in [
      PlaybackPlan.of(hanging),
      PlaybackPlan.forExport(hanging),
    ]) {
      expect(
        plan.audioItems.map(
          (i) => (i.sourceUri, i.timelineStartUs, i.startUs, i.endUs),
        ),
        [
          ('content://m', 0, 2000000, 6000000),
          ('content://n', 6000000, 0, 4000000),
        ],
      );
    }
    final base = PlaybackPlan.of(project);
    expect(
      PlaybackPlan.of(project.setVolume('m', 0.3)).sameRangesAs(base),
      isTrue,
      reason: 'an audio volume change keeps the loaded ranges',
    );
    expect(
      PlaybackPlan.of(project.trimEnd('m', SourceUs(5000000)))
          .sameRangesAs(base),
      isFalse,
      reason: 'trimming an audio needs a reload',
    );
  });

  test('audio items keep their gaps and merge only when contiguous', () {
    // Video 10 s. Audio from one 6 s file: [0,2) and [2,6) back to back, then
    // [7,9) after a gap of one second (a split with nothing removed).
    final project = Project([fakeClip(id: 'v')])
        .appendAudios([fakeAudio(id: 'm', sourceUri: 'content://m')])
        .splitAudioAt(TimelineUs(2000000), newId: () => 'm2')
        .splitAudioAt(TimelineUs(6000000), newId: () => 'm3')
        .moveAudio('m3', TimelineUs(12000000));
    final plan = PlaybackPlan.of(project);
    expect(
      plan.audioItems.map((i) => (i.timelineStartUs, i.startUs, i.endUs)),
      [(0, 0, 6000000)],
      reason: 'contiguous pieces of one file merge; later ones are cut off',
    );
    final gapped = project.moveAudio('m2', TimelineUs(3000000));
    for (final p in [PlaybackPlan.of(gapped), PlaybackPlan.forExport(gapped)]) {
      expect(p.audioItems.map((i) => (i.timelineStartUs, i.startUs, i.endUs)), [
        (0, 0, 2000000),
        (3000000, 2000000, 6000000),
      ], reason: 'a gap keeps them apart');
      expect(clipMessageOf(p.audioItems.last).timelineStartUs, 3000000);
    }
  });

  test('fades and pictures keep their own items', () {
    // A 10 s video split at 5 s with a fade on the cut, then a picture split
    // in two.
    final project =
        Project([
              fakeClip(id: 'v', sourceUri: 'content://v'),
              fakeClip(id: 'p', sourceUri: 'content://p', isImage: true),
            ])
            .splitAt(TimelineUs(5000000), newId: () => 'v2')
            .setFades('v', fadeOutUs: 1000000)
            .splitAt(TimelineUs(11000000), newId: () => 'p2');
    final plan = PlaybackPlan.of(project);
    expect(
      plan.items.map(
        (i) =>
            (i.sourceUri, i.isImage, i.durationUs, i.fades.inUs, i.fades.outUs),
      ),
      [
        ('content://v', false, 5000000, 0, 1000000),
        ('content://v', false, 5000000, 0, 0),
        ('content://p', true, 1000000, 0, 0),
        ('content://p', true, 2000000, 0, 0),
      ],
    );
    final message = clipMessageOf(plan.items.first);
    expect((message.isImage, message.fadeOutUs), (false, 1000000));
  });

  test('sped-up parts play at their speed', () {
    // A 10 s video split at 4 s, its second part played at 2x.
    final project = Project([fakeClip(id: 'v', sourceUri: 'content://v')])
        .splitAt(TimelineUs(4000000), newId: () => 'w')
        .setSpeed('w', 2);
    final plan = PlaybackPlan.of(project);
    expect(
      plan.items.map(
        (i) =>
            (i.startUs, i.endUs, i.timelineStartUs, i.durationUs, i.speed.base),
      ),
      [
        (0, 4000000, 0, 4000000, 1.0),
        (4000000, 10000000, 4000000, 3000000, 2.0),
      ],
      reason: 'parts at different speeds are not joined',
    );
    expect(clipMessageOf(plan.items.last).speed, 2);
    expect(
      plan.locate(TimelineUs(5500000)),
      const ClipLocation(1, TimelineUs(1500000)),
    );
  });

  test('a filter reaches the engine as a LUT or as a steady blur', () {
    final cases = <String?, (String?, bool)>{
      null: (null, false),
      'bw_1': ('assets/filters/luts/bw_1.png', false),
      blurFilterId: (null, true),
    };
    for (final MapEntry(key: filter, value: expected) in cases.entries) {
      final project = Project([fakeClip(id: 'v')]).setFilter('v', filter);
      final item = PlaybackPlan.of(project).items.single;
      final clip = clipMessageOf(item);
      final live = clipLiveMessageOf(item);
      expect((clip.lutAsset, clip.steadyBlur), expected, reason: '$filter');
      expect((live.lutAsset, live.steadyBlur), expected, reason: '$filter');
    }
  });
}
