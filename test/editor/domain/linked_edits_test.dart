import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/media_time.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/editor/domain/project_edits.dart';

import '../../helpers/clip_faker.dart';
import '../../helpers/overlay_faker.dart';

void main() {
  test('an audio and its locked overlays move together', () {
    // A 10 s video. Song 'm' plays 2 s -> 8 s with its locked lyrics 'lyr'
    // and an unlocked text 'txt'; voice 'v' plays 9 s -> 13 s with its
    // locked captions 'cap'.
    final project = Project([fakeClip()]).copyWith(
      audios: [
        fakeAudio(id: 'm', sourceDurationUs: 6000000, timelineStartUs: 2000000),
        fakeAudio(id: 'v', sourceDurationUs: 4000000, timelineStartUs: 9000000),
      ],
      overlays: [
        fakeOverlay(
          id: 'lyr',
          content: const FakeLinkedContent('m', locked: true),
          startUs: 2000000,
          durationUs: 6000000,
        ),
        fakeOverlay(id: 'txt', content: const FakeLinkedContent('m')),
        fakeOverlay(
          id: 'cap',
          content: const FakeLinkedContent('v', locked: true),
          startUs: 9000000,
          durationUs: 4000000,
        ),
      ],
    );
    List<(String, int, int)> ranges(Project p) => [
      for (final a in p.audios) (a.id, a.timelineStartUs.us, a.durationUs.us),
      // A piece cut by a split gets a fresh id: named by what it follows.
      for (final o in p.overlays)
        (
          _known.contains(o.id) ? o.id : '${o.content.linkedAudioId} piece',
          o.startUs.us,
          o.durationUs.us,
        ),
    ];
    TimelineUs s(int seconds) => TimelineUs(seconds * 1000000);

    final cases =
        <String, (Project Function(Project), List<(String, int, int)>)>{
          'moving the audio takes its locked lyrics': (
            (p) => p.moveAudioWithLocked('m', s(3)),
            [
              ('m', 3000000, 6000000),
              ('v', 9000000, 4000000),
              ('lyr', 3000000, 6000000),
              ('txt', 1000000, 3000000),
              ('cap', 9000000, 4000000),
            ],
          ),
          'moving the lyrics takes the audio': (
            (p) => p.moveOverlayWithLocked('lyr', s(1)),
            [
              ('m', 1000000, 6000000),
              ('v', 9000000, 4000000),
              ('lyr', 1000000, 6000000),
              ('txt', 1000000, 3000000),
              ('cap', 9000000, 4000000),
            ],
          ),
          'an unlocked overlay moves alone': (
            (p) => p.moveOverlayWithLocked('txt', s(4)),
            [
              ('m', 2000000, 6000000),
              ('v', 9000000, 4000000),
              ('lyr', 2000000, 6000000),
              ('txt', 4000000, 3000000),
              ('cap', 9000000, 4000000),
            ],
          ),
          'a pushed audio takes its captions': (
            (p) => p.moveAudioWithLocked('m', s(5)),
            [
              ('m', 5000000, 6000000),
              ('v', 11000000, 4000000),
              ('lyr', 5000000, 6000000),
              ('txt', 1000000, 3000000),
              ('cap', 11000000, 4000000),
            ],
          ),
          'past the video end they keep going': (
            (p) => p.moveOverlayWithLocked('cap', s(12)),
            [
              ('m', 2000000, 6000000),
              ('v', 12000000, 4000000),
              ('lyr', 2000000, 6000000),
              ('txt', 1000000, 3000000),
              ('cap', 12000000, 4000000),
            ],
          ),
          'before 0 the lyrics lose what the song loses': (
            (p) => p.moveAudioWithLocked('m', s(-4)),
            [
              ('m', 0, 2000000),
              ('v', 9000000, 4000000),
              ('lyr', 0, 2000000),
              ('txt', 1000000, 3000000),
              ('cap', 9000000, 4000000),
            ],
          ),
          'a split cuts the lyrics; each part moves with its own': (
            (p) => p
                .splitAudioAt(s(5), newId: () => 'm2')
                .moveAudioWithLocked('m2', s(6)),
            [
              ('m', 2000000, 3000000),
              ('m2', 6000000, 3000000),
              ('v', 9000000, 4000000),
              ('lyr', 2000000, 3000000),
              ('m2 piece', 6000000, 3000000),
              ('txt', 1000000, 3000000),
              ('cap', 9000000, 4000000),
            ],
          ),
          'the cut piece moved before the song pushes it, lyrics along': (
            (p) => p
                .splitAudioAt(s(5), newId: () => 'm2')
                .moveAudioWithLocked('m2', s(0)),
            [
              ('m2', 0, 3000000),
              ('m', 3000000, 3000000),
              ('v', 9000000, 4000000),
              ('lyr', 3000000, 3000000),
              ('m2 piece', 0, 3000000),
              ('txt', 1000000, 3000000),
              ('cap', 9000000, 4000000),
            ],
          ),
          'a duplicate pushing the voice moves its captions': (
            (p) => p.duplicate('m', newId: () => 'd').followLocked(p),
            [
              ('m', 2000000, 6000000),
              ('d', 8000000, 6000000),
              ('v', 14000000, 4000000),
              ('lyr', 2000000, 6000000),
              ('txt', 1000000, 3000000),
              ('cap', 14000000, 4000000),
            ],
          ),
          'trimming the song leaves its lyrics': (
            (p) => p.trimStart('m', const SourceUs(1000000)).followLocked(p),
            [
              ('m', 3000000, 5000000),
              ('v', 9000000, 4000000),
              ('lyr', 2000000, 6000000),
              ('txt', 1000000, 3000000),
              ('cap', 9000000, 4000000),
            ],
          ),
          'almost all before 0, they keep their shortest tail': (
            (p) => p
                .copyWith(
                  overlays: [
                    ...p.overlays,
                    fakeOverlay(
                      id: 'short',
                      content: const FakeLinkedContent('v', locked: true),
                      startUs: 9000000,
                      durationUs: 1000000,
                    ),
                  ],
                )
                .moveAudioWithLocked('v', s(-4)),
            [
              ('v', 0, 500000),
              ('m', 2000000, 6000000),
              ('lyr', 2000000, 6000000),
              ('txt', 1000000, 3000000),
              ('cap', 0, 500000),
              ('short', 0, 100000),
            ],
          ),
          'unlocked, the lyrics stay': (
            (p) =>
                p.setLockedToAudio('lyr', false).moveAudioWithLocked('m', s(3)),
            [
              ('m', 3000000, 6000000),
              ('v', 9000000, 4000000),
              ('lyr', 2000000, 6000000),
              ('txt', 1000000, 3000000),
              ('cap', 9000000, 4000000),
            ],
          ),
        };
    for (final MapEntry(key: name, value: (edit, expected)) in cases.entries) {
      expect(ranges(edit(project)), expected, reason: name);
    }
    expect(identical(project.moveAudioWithLocked('m', s(2)), project), isTrue);
  });

  test('lyrics locked to a video clip follow the clip', () {
    // Two 10 s clips; lyrics 'lyr' locked to the second, 'b', over its span.
    final project =
        Project([
          fakeClip(id: 'a', sourceUri: 'content://a'),
          fakeClip(id: 'b', sourceUri: 'content://song'),
        ]).copyWith(
          overlays: [
            fakeOverlay(
              id: 'lyr',
              content: const FakeLinkedContent('b', locked: true),
              startUs: 10000000,
              durationUs: 10000000,
            ),
          ],
        );
    expect(project.linkedTo('b').map((o) => o.id), ['lyr']);
    expect(
      (project.soundOf('b')?.sourceUri, project.soundOf('b')?.timelineStartUs),
      ('content://song', const TimelineUs(10000000)),
    );

    final cases = <String, (Project Function(Project), int)>{
      'the clip before it goes: they move back with it': (
        (p) => p.remove('a').followLocked(p),
        0,
      ),
      'dragged alone, they stay with the clip': (
        (p) => p.moveOverlayWithLocked('lyr', const TimelineUs(2000000)),
        10000000,
      ),
      'unlocked, they stay where they were': (
        (p) {
          final unlocked = p.setLockedToAudio('lyr', false);
          return unlocked.remove('a').followLocked(unlocked);
        },
        10000000,
      ),
    };
    for (final MapEntry(key: name, value: (edit, startUs)) in cases.entries) {
      expect(
        edit(project).findOverlay('lyr')?.startUs.us,
        startUs,
        reason: name,
      );
    }

    // Split at 15 s: the lyrics are cut too; their piece over the cut part,
    // and lyrics starting there, follow it, still locked.
    final split = project
        .copyWith(
          overlays: [
            ...project.overlays,
            fakeOverlay(
              id: 'late',
              content: const FakeLinkedContent('b', locked: true),
              startUs: 16000000,
            ),
          ],
        )
        .splitAt(const TimelineUs(15000000), newId: () => 'b2');
    expect(
      [
        for (final o in split.overlays)
          (o.startUs.us, o.content.linkedAudioId, o.content.lockedToAudio),
      ],
      [(10000000, 'b', true), (15000000, 'b2', true), (16000000, 'b2', true)],
    );
  });

  test('a text syncs to the sound picked for it', () {
    // Two 10 s clips, a 5 s song at 3 s, lyrics of a removed song at 1 s and a plain text.
    final project =
        Project([
          fakeClip(id: 'a', sourceUri: 'content://a'),
          fakeClip(id: 'b', sourceUri: 'content://b'),
        ]).copyWith(
          audios: [
            fakeAudio(id: 'm', endUs: 5000000, timelineStartUs: 3000000),
          ],
          overlays: [
            fakeOverlay(id: 'lyr', content: const FakeLinkedContent('gone')),
            fakeOverlay(id: 'txt'),
          ],
        );
    List<(String, int, int, String?, bool)> rows(Project p) => [
      for (final o in p.overlays)
        (
          o.id,
          o.startUs.us,
          o.durationUs.us,
          o.content.linkedAudioId,
          o.content.lockedToAudio,
        ),
    ];
    const txt = ('txt', 1000000, 3000000, null, false);

    final cases = <String, (Project, List<(String, int, int, String?, bool)>)>{
      'to a song: over it, locked; the plain text stays under it': (
        project.syncOverlayTo('lyr', 'm'),
        [('lyr', 3000000, 5000000, 'm', true), txt],
      ),
      'to a video clip: over the clip': (
        project.syncOverlayTo('lyr', 'b'),
        [('lyr', 10000000, 10000000, 'b', true), txt],
      ),
      'a text that cannot follow a sound: nothing': (
        project.syncOverlayTo('txt', 'm'),
        rows(project),
      ),
      'an unknown sound: nothing': (
        project.syncOverlayTo('lyr', 'x'),
        rows(project),
      ),
    };
    for (final MapEntry(key: name, value: (result, expected))
        in cases.entries) {
      expect(rows(result), expected, reason: name);
    }

    // Lyrics of the song split in two: syncing the second piece moves both,
    // keeping the cut, instead of stretching it over the first.
    final split = project.copyWith(
      overlays: [
        fakeOverlay(
          id: 'lyr',
          content: const FakeLinkedContent('m', locked: true),
          startUs: 0,
          durationUs: 2000000,
        ),
        fakeOverlay(
          id: 'late',
          content: const FakeLinkedContent('m', locked: true),
          startUs: 2000000,
          durationUs: 2000000,
        ),
      ],
    );
    expect(rows(split.syncOverlayTo('late', 'm')), [
      ('lyr', 3000000, 2000000, 'm', true),
      ('late', 5000000, 3000000, 'm', true),
    ]);
  });
}

const _known = {'lyr', 'txt', 'cap', 'late', 'short'};
