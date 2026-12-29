import 'package:klipo_mobile/editor/domain/media_time.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/editor/domain/timeline_snapping.dart';

import '../../helpers/clip_faker.dart';

void main() {
  test('TimelineSnapping targets the playhead, every cut and row edges', () {
    // A 10 s clip split at 4 s (two pieces) followed by a 3 s picture.
    final project = Project([
      fakeClip(id: 'a', endUs: 4000000),
      fakeClip(id: 'b', startUs: 4000000),
      fakeClip(id: 'c', isImage: true),
    ]);
    final cuts = [0, 4000000, 10000000, 13000000];

    expect(TimelineSnapping.cutsUs(project), cuts, reason: 'cuts');
    expect(TimelineSnapping.cutsUs(Project()), [0], reason: 'empty project');
    expect(
      TimelineSnapping.targetsUs(
        project: project,
        playheadUs: TimelineUs(4000000),
        rowEdgesUs: [TimelineUs(2500000), TimelineUs(13000000)],
      ),
      unorderedEquals([...cuts, 2500000]),
      reason: 'playhead and row edges on a cut are not repeated',
    );
  });
}
