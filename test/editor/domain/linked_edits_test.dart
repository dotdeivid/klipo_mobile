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
      for (final o in p.overlays) (o.id, o.startUs.us, o.durationUs.us),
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
          'a split song moves as one with its lyrics': (
            (p) => p
                .splitAudioAt(s(5), newId: () => 'm2')
                .moveAudioWithLocked('m2', s(6)),
            [
              ('m', 3000000, 3000000),
              ('m2', 6000000, 3000000),
              ('v', 9000000, 4000000),
              ('lyr', 3000000, 6000000),
              ('txt', 1000000, 3000000),
              ('cap', 9000000, 4000000),
            ],
          ),
          'a split song stops where its first part would vanish': (
            (p) => p
                .splitAudioAt(s(5), newId: () => 'm2')
                .moveAudioWithLocked('m2', s(0)),
            [
              ('m', 0, 500000),
              ('m2', 500000, 3000000),
              ('v', 9000000, 4000000),
              ('lyr', 0, 3500000),
              ('txt', 1000000, 3000000),
              ('cap', 9000000, 4000000),
            ],
          ),
          'a split part pushed alone takes the lyrics over it': (
            (p) {
              final split = p
                  .splitAudioAt(s(5), newId: () => 'm2')
                  .splitOverlayAt('lyr', s(5), newId: () => 'lyr2');
              return split.moveAudio('m2', s(6)).followLocked(split);
            },
            [
              ('m', 2000000, 3000000),
              ('m2', 6000000, 3000000),
              ('v', 9000000, 4000000),
              ('lyr', 2000000, 3000000),
              ('lyr2', 6000000, 3000000),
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
}
