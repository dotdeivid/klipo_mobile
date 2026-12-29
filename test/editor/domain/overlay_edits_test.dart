import 'package:flutter_test/flutter_test.dart';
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
      for (final o in p.overlays) (o.id, o.startUs, o.durationUs),
    ];

    final cases =
        <String, (Project Function(Project), List<(String, int, int)>)>{
          'add uses 3 s and goes on top': (
            (p) => p.addOverlay(text, startUs: 2000000, newId: newId),
            [('a', 1000000, 3000000), ('n0', 2000000, 3000000)],
          ),
          'add near the end is cut to the video': (
            (p) => p.addOverlay(text, startUs: 9500000, newId: newId),
            [('a', 1000000, 3000000), ('n1', 9500000, 500000)],
          ),
          'add past the end keeps 3 s, like over the video': (
            (p) => p.addOverlay(text, startUs: 20000000, newId: () => 'p'),
            [('a', 1000000, 3000000), ('p', 20000000, 3000000)],
          ),
          'move clamps to 0 and may overlap': (
            (p) => p.moveOverlay('a', -5),
            [('a', 0, 3000000)],
          ),
          'trim start keeps the end': (
            (p) => p.trimStart('a', 2000000),
            [('a', 2000000, 2000000)],
          ),
          'trim start keeps the minimum': (
            (p) => p.trimStart('a', 9000000),
            [('a', 3900000, minOverlayDurationUs)],
          ),
          'trim end moves the end': (
            (p) => p.trimEnd('a', 6000000),
            [('a', 1000000, 5000000)],
          ),
          'trim end keeps the minimum': (
            (p) => p.trimEnd('a', 0),
            [('a', 1000000, minOverlayDurationUs)],
          ),
          'split cuts in two': (
            (p) => p.splitOverlayAt('a', 2500000, newId: newId),
            [('a', 1000000, 1500000), ('n2', 2500000, 1500000)],
          ),
          'split too close to an end does nothing': (
            (p) => p.splitOverlayAt('a', 1050000, newId: newId),
            [('a', 1000000, 3000000)],
          ),
          'duplicate goes right after and overlaps nothing it must push': (
            (p) => p.duplicateOverlay('a', newId: newId),
            [('a', 1000000, 3000000), ('n3', 4000000, 3000000)],
          ),
          'remove deletes it': ((p) => p.removeOverlay('a'), []),
          'unknown ids change nothing': (
            (p) => p.moveOverlay('x', 0).removeOverlay('x'),
            [('a', 1000000, 3000000)],
          ),
        };
    for (final MapEntry(key: name, value: (edit, expected)) in cases.entries) {
      expect(ranges(edit(base())), expected, reason: name);
    }

    final duplicated = base().duplicateOverlay('a', newId: newId);
    expect(
      duplicated.moveOverlay('n4', 2000000).overlays.map((o) => o.startUs),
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

    // Lyrics stay with their song: a later part starts further into it.
    final lyrics = Project([fakeClip()]).copyWith(
      overlays: [
        fakeOverlay(
          id: 'l',
          content: LyricsContent(lrc: '', songOffsetUs: 500000),
        ),
      ],
    );
    int offsetOf(Project p, String id) =>
        (p.overlays.firstWhere((o) => o.id == id).content as LyricsContent)
            .songOffsetUs;
    final split = lyrics.splitOverlayAt('l', 2500000, newId: newId);
    expect(
      [offsetOf(split, 'l'), offsetOf(split, split.overlays.last.id)],
      [500000, 2000000],
      reason: 'split: the right part starts 1.5 s later in the song',
    );
    expect(
      offsetOf(lyrics.trimStart('l', 2000000), 'l'),
      1500000,
      reason: 'trimming the start advances the song',
    );
  });
}
