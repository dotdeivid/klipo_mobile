import 'package:klipo_mobile/editor/domain/media_time.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/canvas_format.dart';
import 'package:klipo_mobile/editor/domain/overlay.dart';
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
      'start of timeline': (0, const ClipLocation(0, TimelineUs(0))),
      'inside first clip': (
        1500000,
        const ClipLocation(0, TimelineUs(1500000)),
      ),
      'cut belongs to next clip': (
        2000000,
        const ClipLocation(1, TimelineUs(0)),
      ),
      'just before a cut': (
        4999999,
        const ClipLocation(1, TimelineUs(2999999)),
      ),
      'end of timeline': (6000000, const ClipLocation(2, TimelineUs(1000000))),
      'past the end clamps': (
        9000000,
        const ClipLocation(2, TimelineUs(1000000)),
      ),
      'negative clamps to start': (-5, const ClipLocation(0, TimelineUs(0))),
    };
    for (final MapEntry(key: name, value: (position, expected))
        in cases.entries) {
      expect(project.locate(TimelineUs(position)), expected, reason: name);
    }
    expect(Project().locate(TimelineUs(0)), isNull, reason: 'empty project');
  });

  test('hasContentPastVideo flags audios or overlays past the video', () {
    final video = [fakeClip(sourceDurationUs: 5000000)];
    Overlay text(int startUs, int durationUs) => Overlay(
      id: 'o$startUs',
      content: const TextContent(text: 'a'),
      startUs: TimelineUs(startUs),
      durationUs: TimelineUs(durationUs),
    );
    final cases = <String, (Project, bool)>{
      'nothing past the end': (
        Project(
          video,
          CanvasFormat.original,
          false,
          [fakeAudio(sourceDurationUs: 5000000)],
          [text(1000000, 4000000)],
        ),
        false,
      ),
      'audio past the end': (
        Project(video, CanvasFormat.original, false, [
          fakeAudio(sourceDurationUs: 3000000, timelineStartUs: 4000000),
        ]),
        true,
      ),
      'overlay past the end': (
        Project(video, CanvasFormat.original, false, const [], [
          text(4000000, 2000000),
        ]),
        true,
      ),
    };
    for (final MapEntry(key: name, value: (p, expected)) in cases.entries) {
      expect(p.hasContentPastVideo, expected, reason: name);
    }
  });
}
