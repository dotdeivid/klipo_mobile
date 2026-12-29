import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/media_time.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/editor/domain/project_edits.dart';

import '../../helpers/clip_faker.dart';

void main() {
  // Random edits with a fixed seed: every run replays the same sequences.
  test('random splits, trims and speeds keep the project consistent', () {
    final random = Random(42);
    var splits = 0;
    for (var run = 0; run < 60; run++) {
      var next = 0;
      String newId() => 'n${next++}';
      var project = Project([fakeClip(id: 'v', sourceDurationUs: 20000000)])
          .appendAudios([fakeAudio(id: 'a', sourceDurationUs: 20000000)]);

      for (var step = 0; step < 25; step++) {
        final before = project;
        final ids = [for (final c in project.clips) c.id];
        final id = ids[random.nextInt(ids.length)];
        final clip = project.findVisual(id)!;
        switch (random.nextInt(5)) {
          case 0:
            final at = random.nextInt(max(1, project.durationUs.us));
            project = project.splitAt(TimelineUs(at), newId: newId);
            if (project.clips.length != before.clips.length) {
              splits++;
              // Halves add up to the clip they came from (carried remainder).
              expect(
                (project.durationUs - before.durationUs).abs().us,
                lessThanOrEqualTo(1),
                reason: 'run $run step $step: split at $at',
              );
            }
          case 1:
            project = project.setSpeed(
              id,
              const [0.25, 0.5, 0.75, 1.5, 2.0, 3.0, 4.0][random.nextInt(7)],
            );
          case 2:
            project = project.trimStart(
              id,
              clip.startUs +
                  SourceUs(random.nextInt(max(1, clip.sourceSpanUs.us ~/ 2))),
            );
          case 3:
            project = project.trimEnd(
              id,
              clip.endUs -
                  SourceUs(random.nextInt(max(1, clip.sourceSpanUs.us ~/ 2))),
            );
          case 4:
            project = project.splitAudioAt(
              TimelineUs(random.nextInt(max(1, project.audiosDurationUs.us))),
              newId: newId,
            );
        }

        // Audios stay sorted and never overlap.
        for (var i = 1; i < project.audios.length; i++) {
          final previous = project.audios[i - 1];
          expect(
            project.audios[i].timelineStartUs.us,
            greaterThanOrEqualTo(
              (previous.timelineStartUs + previous.durationUs).us,
            ),
            reason: 'run $run step $step: audios overlap',
          );
        }
        // The source <-> timeline mapping is monotonic and round-trips.
        for (final c in project.clips) {
          var lastSource = -1;
          for (var i = 0; i <= 10; i++) {
            final t = c.durationUs.us * i ~/ 10;
            final source = c.sourceOffset(TimelineUs(t)).us;
            expect(source, greaterThanOrEqualTo(lastSource));
            lastSource = source;
            expect(
              (c.timelineOffset(SourceUs(source)).us - t).abs(),
              lessThanOrEqualTo(4),
            );
          }
        }
      }
    }
    expect(splits, greaterThan(0), reason: 'the run must exercise splits');
  });
}
