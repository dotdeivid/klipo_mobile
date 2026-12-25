import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/canvas_format.dart';
import 'package:klipo_mobile/editor/domain/overlay.dart';
import 'package:klipo_mobile/editor/domain/overlay_lanes.dart';
import 'package:klipo_mobile/editor/domain/project.dart';

import '../../helpers/overlay_faker.dart';

void main() {
  test(
    'assignOverlayLanes stacks overlapping overlays and reuses free lanes',
    () {
      final a = fakeOverlay(startUs: 0, durationUs: 2000000);
      final b = fakeOverlay(startUs: 1000000, durationUs: 2000000);
      final c = fakeOverlay(startUs: 2000000, durationUs: 500000);
      final d = fakeOverlay(startUs: 1500000, durationUs: 3000000);
      final e = fakeOverlay(startUs: 1600000, durationUs: 3000000);

      // No overlap: one lane. Empty: none.
      expect(assignOverlayLanes([]), isEmpty);
      expect(
        assignOverlayLanes([
          a,
          fakeOverlay(startUs: 2000000, durationUs: 1000000),
        ]),
        [0, 0],
      );

      // Overlap goes to the next lane; c (starts as a ends) takes lane 0 back.
      expect(assignOverlayLanes([a, b, c]), [0, 1, 0]);

      // Lanes follow the list order, not the start order.
      expect(assignOverlayLanes([c, b, a]), [0, 1, 0]);

      // Past the cap the overlay joins the lane that frees up first.
      final lanes = assignOverlayLanes([a, b, d, e], maxLanes: 3);
      expect(lanes.take(3), [0, 1, 2]);
      expect(lanes[3], 0);
      expect(laneCountOf(lanes), 3);
      expect(laneCountOf([]), 0);
    },
  );

  test('overlays get lanes per row and draw pictures under texts', () {
    OverlayContent picture() =>
        const ImageContent(sourceUri: 'content://pic', aspectRatio: 1);
    final text1 = fakeOverlay(startUs: 0, durationUs: 2000000);
    final image1 = fakeOverlay(
      content: picture(),
      startUs: 0,
      durationUs: 2000000,
    );
    final text2 = fakeOverlay(startUs: 1000000, durationUs: 2000000);
    final image2 = fakeOverlay(
      content: picture(),
      startUs: 3000000,
      durationUs: 1000000,
    );
    final all = [text1, image1, text2, image2];

    // Each kind is laid out on its own: the picture does not push the text.
    final rows = OverlayRowLanes.of(all);
    expect(rows.lanes, [0, 0, 1, 0]);
    expect(rows.textLaneCount, 2);
    expect(rows.imageLaneCount, 1);
    final none = OverlayRowLanes.of([]);
    expect([none.textLaneCount, none.imageLaneCount], [0, 0]);

    // Pictures first, then texts, each keeping the list order.
    expect(
      Project(
        const [],
        CanvasFormat.original,
        false,
        const [],
        all,
      ).overlaysInDrawOrder,
      [image1, image2, text1, text2],
    );
  });
}
