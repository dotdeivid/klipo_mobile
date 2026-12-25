import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/presentation/timeline/timeline_constants.dart';
import 'package:klipo_mobile/editor/presentation/timeline/timeline_reorder_gesture.dart';
import 'package:klipo_mobile/editor/presentation/timeline/timeline_trim_gesture.dart';

void main() {
  test('ReorderGesture maps the finger to a slot and scrolls near edges', () {
    const step = ReorderGesture.squareStepPx;
    const half = TimelineMetrics.stripHeight / 2;
    // (fingerX, count, expected target) with the row starting at x = 0.
    final targets = [
      (0.0, 4, 0),
      (half + step * 2, 4, 2),
      (half + step * 10, 4, 3),
    ];
    for (final (finger, count, expected) in targets) {
      final g = ReorderGesture()..fingerX = finger;
      expect(g.targetIndex(count), expected, reason: 'finger $finger');
    }

    // (fingerX, rowLeft, expected new rowLeft; null when it does not move),
    // for a row wider than the viewport (a row that fits stays pinned).
    final scrolls = [
      (10.0, 0.0, TimelineMetrics.reorderScrollPxPerTick),
      (10.0, TimelineMetrics.reorderEdgePx, null),
      (200.0, 0.0, null),
    ];
    for (final (finger, rowLeft, expected) in scrolls) {
      final g = ReorderGesture()
        ..fingerX = finger
        ..rowLeft = rowLeft;
      expect(
        g.scrolledRowLeft(count: 20, viewportWidth: 400),
        expected,
        reason: 'finger $finger, row $rowLeft',
      );
    }
  });

  test('TrimGesture scales the drag by the clip speed', () {
    // (speed, drag in px, expected edge in us) at 1e-3 px/us.
    final cases = [
      (1.0, 100.0, 1100000),
      (2.0, 100.0, 1200000),
      (1.0, -50.0, 950000),
    ];
    for (final (speed, dx, expected) in cases) {
      final g = TrimGesture()
        ..begin(focalX: 10, baseEdgeUs: 1000000, speed: speed);
      expect(g.edgeUsAt(10 + dx, 1e-3), expected, reason: 'speed $speed');
    }
  });
}
