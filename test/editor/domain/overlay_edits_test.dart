import 'package:klipo_mobile/editor/domain/media_time.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/overlay_motion.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/editor/domain/project_edits.dart';

import '../../helpers/clip_faker.dart';
import '../../helpers/overlay_faker.dart';

void main() {
  test('overlay edits', () {
    // A 10 s video with a text overlay 'a' on [1 s, 4 s).
    Project base() =>
        Project([fakeClip()]).copyWith(overlays: [fakeOverlay(id: 'a')]);
    const text = TextContent(text: 'New');
    var n = 0;
    String newId() => 'n${n++}';

    List<(String, int, int)> ranges(Project p) => [
      for (final o in p.overlays) (o.id, o.startUs.us, o.durationUs.us),
    ];

    final cases =
        <String, (Project Function(Project), List<(String, int, int)>)>{
          'add uses 3 s and goes on top': (
            (p) =>
                p.addOverlay(text, startUs: TimelineUs(2000000), newId: newId),
            [('a', 1000000, 3000000), ('n0', 2000000, 3000000)],
          ),
          'add near the end keeps 3 s': (
            (p) =>
                p.addOverlay(text, startUs: TimelineUs(9500000), newId: newId),
            [('a', 1000000, 3000000), ('n1', 9500000, 3000000)],
          ),
          'add past the end keeps 3 s, like over the video': (
            (p) => p.addOverlay(
              text,
              startUs: TimelineUs(20000000),
              newId: () => 'p',
            ),
            [('a', 1000000, 3000000), ('p', 20000000, 3000000)],
          ),
          'move clamps to 0 and may overlap': (
            (p) => p.moveOverlay('a', TimelineUs(-5)),
            [('a', 0, 3000000)],
          ),
          'trim start keeps the end': (
            (p) => p.trimOverlayStart('a', TimelineUs(2000000)),
            [('a', 2000000, 2000000)],
          ),
          'trim start keeps the minimum': (
            (p) => p.trimOverlayStart('a', TimelineUs(9000000)),
            [('a', 3900000, minOverlayDuration.us)],
          ),
          'trim end moves the end': (
            (p) => p.trimOverlayEnd('a', TimelineUs(6000000)),
            [('a', 1000000, 5000000)],
          ),
          'trim end keeps the minimum': (
            (p) => p.trimOverlayEnd('a', TimelineUs(0)),
            [('a', 1000000, minOverlayDuration.us)],
          ),
          'split cuts in two': (
            (p) => p.splitOverlayAt('a', TimelineUs(2500000), newId: newId),
            [('a', 1000000, 1500000), ('n2', 2500000, 1500000)],
          ),
          'split too close to an end does nothing': (
            (p) => p.splitOverlayAt('a', TimelineUs(1050000), newId: newId),
            [('a', 1000000, 3000000)],
          ),
          'duplicate goes right after and overlaps nothing it must push': (
            (p) => p.duplicateOverlay('a', newId: newId),
            [('a', 1000000, 3000000), ('n3', 4000000, 3000000)],
          ),
          'remove deletes it': ((p) => p.removeOverlay('a'), []),
          'unknown ids change nothing': (
            (p) => p.moveOverlay('x', TimelineUs(0)).removeOverlay('x'),
            [('a', 1000000, 3000000)],
          ),
        };
    for (final MapEntry(key: name, value: (edit, expected)) in cases.entries) {
      expect(ranges(edit(base())), expected, reason: name);
    }

    final duplicated = base().duplicateOverlay('a', newId: newId);
    expect(
      duplicated
          .moveOverlay('n4', TimelineUs(2000000))
          .overlays
          .map((o) => o.startUs),
      [1000000, 2000000],
      reason: 'overlays overlap freely, nothing is pushed',
    );
    expect(
      base()
          .updateOverlay('a', (o) => o.copyWith(id: 'other'))
          .overlays
          .single
          .id,
      'a',
      reason: 'the id is kept',
    );
    expect(
      base().durationUs,
      10000000,
      reason: 'overlays never change the project length',
    );

    // Synced content stays with its source: a later part starts further into it.
    final synced = Project([fakeClip()]).copyWith(
      overlays: [
        fakeOverlay(id: 'l', content: const FakeSyncedContent(500000)),
      ],
    );
    int offsetOf(Project p, String id) =>
        (p.overlays.firstWhere((o) => o.id == id).content as FakeSyncedContent)
            .songOffsetUs;
    final split = synced.splitOverlayAt('l', TimelineUs(2500000), newId: newId);
    expect(
      [offsetOf(split, 'l'), offsetOf(split, split.overlays.last.id)],
      [500000, 2000000],
      reason: 'split: the right part starts 1.5 s later in its source',
    );
    expect(
      offsetOf(synced.trimOverlayStart('l', TimelineUs(2000000)), 'l'),
      1500000,
      reason: 'trimming the start advances the source',
    );
  });

  test('the overlays of an audio go back over its span', () {
    // A 10 s video; song 'm' plays 2 s -> 8 s and a piece cut from it 'm2'
    // (the rest of the song) 10 s -> 13 s; audio 'v' 5 s -> 15 s. The lyrics
    // last 12 s, all of it their entry animation.
    final project = Project([fakeClip()]).copyWith(
      audios: [
        fakeAudio(
          id: 'm',
          sourceUri: 'song',
          sourceDurationUs: 9000000,
          endUs: 6000000,
          timelineStartUs: 2000000,
        ),
        fakeAudio(id: 'v', timelineStartUs: 5000000),
        fakeAudio(
          id: 'm2',
          sourceUri: 'song',
          sourceDurationUs: 9000000,
          startUs: 6000000,
          timelineStartUs: 10000000,
        ),
      ],
      overlays: [
        fakeOverlay(
          id: 'lyr',
          content: const FakeLinkedContent('m'),
          durationUs: 12000000,
          motion: const OverlayMotion(
            entry: MotionEdge(OverlayMotionKind.slide, 12000000),
          ),
        ),
        fakeOverlay(id: 'cap', content: const FakeLinkedContent('v')),
        fakeOverlay(id: 'txt'),
      ],
    );
    List<(String, int, int)> ranges(Project p) => [
      for (final o in p.overlays) (o.id, o.startUs.us, o.durationUs.us),
    ];

    final cases = <String, (String, List<(String, int, int)>)>{
      'only its own overlays move, over its span': (
        'm',
        [
          ('lyr', 2000000, 6000000),
          ('cap', 1000000, 3000000),
          ('txt', 1000000, 3000000),
        ],
      ),
      'a piece cut from it leaves them alone': (
        'm2',
        [
          ('lyr', 1000000, 12000000),
          ('cap', 1000000, 3000000),
          ('txt', 1000000, 3000000),
        ],
      ),
      'past the video end they keep the audio length': (
        'v',
        [
          ('lyr', 1000000, 12000000),
          ('cap', 5000000, 10000000),
          ('txt', 1000000, 3000000),
        ],
      ),
    };
    for (final MapEntry(key: name, value: (audioId, expected))
        in cases.entries) {
      expect(
        ranges(project.syncLinkedOverlays(audioId)),
        expected,
        reason: name,
      );
    }
    // The animation shrinks with the lyrics. Already in place, or an
    // unknown audio: nothing changes.
    final synced = project.syncLinkedOverlays('m');
    expect(
      synced.overlays.first.motion,
      const OverlayMotion(entry: MotionEdge(OverlayMotionKind.slide, 6000000)),
    );
    expect(identical(synced.syncLinkedOverlays('m'), synced), isTrue);
    // Lyrics split in two move as a run: the cut stays, the last piece
    // ends with the song.
    final halves = project
        .splitOverlayAt('lyr', const TimelineUs(6000000), newId: () => 'lyr2')
        .syncLinkedOverlays('m');
    expect(ranges(halves).where((r) => r.$1.startsWith('lyr')).toSet(), {
      ('lyr', 2000000, 5000000),
      ('lyr2', 7000000, 1000000),
    });
    expect(identical(project.syncLinkedOverlays('x'), project), isTrue);
  });

  test('overlay motion follows split, trim and duplicate', () {
    // 'a' lasts [1 s, 4 s) with a 1 s entry and a 1.5 s exit.
    const entry = MotionEdge(OverlayMotionKind.slide, 1000000);
    const exit = MotionEdge(OverlayMotionKind.zoomOut, 1500000);
    final base = Project([fakeClip()]).copyWith(
      overlays: [
        fakeOverlay(
          id: 'a',
          motion: const OverlayMotion(entry: entry, exit: exit),
        ),
      ],
    );
    var n = 0;
    String newId() => 'm${n++}';
    OverlayMotion motionOf(Project p, String id) => p.findOverlay(id)!.motion;

    final split = base.splitOverlayAt('a', TimelineUs(2500000), newId: newId);
    final cases = <String, (OverlayMotion, OverlayMotion)>{
      'split: entry on the first half, exit on the second': (
        motionOf(split, 'a'),
        const OverlayMotion(entry: entry),
      ),
      'split: the second half has the exit': (
        motionOf(split, 'm0'),
        const OverlayMotion(exit: exit),
      ),
      'trim end shrinks the exit first': (
        motionOf(base.trimOverlayEnd('a', TimelineUs(2500000)), 'a'),
        const OverlayMotion(
          entry: entry,
          exit: MotionEdge(OverlayMotionKind.zoomOut, 500000),
        ),
      ),
      'trim start shrinks what no longer fits': (
        motionOf(base.trimOverlayStart('a', TimelineUs(3000000)), 'a'),
        const OverlayMotion(
          entry: MotionEdge(OverlayMotionKind.slide, 1000000),
        ),
      ),
      'duplicate copies both': (
        motionOf(base.duplicateOverlay('a', newId: newId), 'm1'),
        const OverlayMotion(entry: entry, exit: exit),
      ),
    };
    for (final MapEntry(key: name, value: (actual, expected))
        in cases.entries) {
      expect(actual, expected, reason: name);
    }
  });
}
