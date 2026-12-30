import 'package:klipo_mobile/editor/domain/media_time.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/playback_plan.dart';
import 'package:klipo_mobile/editor/application/preview_diff_applier.dart';
import 'package:klipo_mobile/editor/application/seek_coalescer.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/editor/domain/project_edits.dart';

import '../../helpers/clip_faker.dart';

void main() {
  test('PreviewDiffApplier picks nothing, a live push or a reload', () {
    final project = Project([fakeClip(id: 'a'), fakeClip(id: 'b')])
        .appendAudios([fakeAudio(id: 'm', sourceDurationUs: 6000000)]);
    PreviewSnapshot snapshot(Project p, {bool? muted, double? ratio}) =>
        PreviewSnapshot(
          PlaybackPlan.of(p),
          muted: muted ?? p.videoMuted,
          canvasRatio: ratio ?? p.canvasAspectRatio,
        );
    final current = snapshot(project);

    final cases = <String, (PreviewSnapshot, PreviewChange, Set<LiveAspect>)>{
      'same project': (snapshot(project), PreviewChange.none, {}),
      'a volume': (
        snapshot(project.setVolume('a', 0.5)),
        PreviewChange.live,
        {LiveAspect.sound},
      ),
      'a filter': (
        snapshot(project.setFilter('a', 'mono')),
        PreviewChange.live,
        {LiveAspect.filters},
      ),
      'an audio fade': (
        snapshot(project.setFades('m', fadeInUs: 500000)),
        PreviewChange.live,
        {LiveAspect.fades},
      ),
      'the video mute': (
        snapshot(project, muted: true),
        PreviewChange.live,
        {},
      ),
      'a speed': (snapshot(project.setSpeed('a', 2)), PreviewChange.reload, {}),
      'a canvas shape': (
        snapshot(project, ratio: 9 / 16),
        PreviewChange.reload,
        {},
      ),
    };

    for (final MapEntry(key: name, value: (next, change, aspects))
        in cases.entries) {
      expect(PreviewDiffApplier.diff(current, next), change, reason: name);
      if (change == PreviewChange.live) {
        expect(
          next.plan.liveChangesFrom(current.plan),
          aspects,
          reason: '$name: aspects',
        );
      }
      final calls = <String>[];
      PreviewDiffApplier.apply(
        current,
        next,
        onLive: () => calls.add('live'),
        onReload: () => calls.add('reload'),
      );
      expect(calls, [
        if (change != PreviewChange.none) change.name,
      ], reason: name);
    }
  });

  test('SeekCoalescer keeps only the latest position', () {
    final plan = PlaybackPlan.of(
      Project([fakeClip(id: 'a'), fakeClip(id: 'b')]),
    );
    final seeks = SeekCoalescer();

    expect(
      seeks.toTimeline(TimelineUs(1000000)),
      isTrue,
      reason: 'the first queues a seek',
    );
    expect(
      seeks.toTimeline(TimelineUs(12000000)),
      isFalse,
      reason: 'one is waiting',
    );
    expect(
      seeks.take(plan),
      const ClipLocation(1, TimelineUs(2000000)),
      reason: 'latest',
    );
    expect(seeks.take(plan), isNull, reason: 'consumed');

    expect(
      seeks.toTimeline(TimelineUs(1000000)),
      isTrue,
      reason: 'taken: queue again',
    );
    seeks.clear();
    expect(seeks.take(plan), isNull, reason: 'a replaced playlist drops it');

    expect(seeks.toTimeline(TimelineUs(1000000)), isTrue);
    expect(seeks.toLocation(const ClipLocation(0, TimelineUs(5))), isFalse);
    expect(
      seeks.take(plan),
      const ClipLocation(0, TimelineUs(5)),
      reason: 'location wins',
    );
  });
}
