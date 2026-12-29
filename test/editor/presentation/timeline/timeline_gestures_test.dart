import 'package:klipo_mobile/editor/domain/media_time.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/speed_curve.dart';
import 'package:klipo_mobile/editor/presentation/timeline/timeline_row_move_gesture.dart';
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

  test('RowMoveGesture follows the finger, clamps at 0 and snaps', () {
    // (fingerUs, grabUs, snap points, expected start, expected snapped
    // point) for a 2 s piece with a 0.1 s snap radius.
    final cases = [
      (5000000, 1000000, <int>[], 4000000, null),
      (500000, 1000000, <int>[], 0, null),
      (4050000, 1000000, [3000000], 3000000, 3000000),
      (4050000, 1000000, [5100000], 3100000, 5100000),
      (4050000, 1000000, [8000000], 3050000, null),
    ];
    for (final (finger, grab, points, start, snappedTo) in cases) {
      expect(
        RowMoveGesture.startAt(
          fingerUs: TimelineUs(finger),
          grabUs: TimelineUs(grab),
          durationUs: TimelineUs(2000000),
          snapPointsUs: [for (final p in points) TimelineUs(p)],
          radiusUs: TimelineUs(100000),
        ),
        (startUs: start, snappedToUs: snappedTo),
        reason: 'finger $finger, points $points',
      );
    }

    // A row that lets pieces hang before 0 follows the finger down to its
    // minimum, and snaps there too.
    for (final (finger, points, start) in [
      (500000, <int>[], -500000),
      (-5000000, <int>[], -1500000),
      (500000, [-1400000], -1400000),
    ]) {
      expect(
        RowMoveGesture.startAt(
          fingerUs: TimelineUs(finger),
          grabUs: TimelineUs(1000000),
          durationUs: TimelineUs(2000000),
          snapPointsUs: [for (final p in points) TimelineUs(p)],
          radiusUs: TimelineUs(1000000),
          minStartUs: TimelineUs(-1500000),
        ).startUs,
        start,
        reason: 'hanging: finger $finger, points $points',
      );
    }

    // Feedback fires once per lock: (point, expected) in sequence.
    final g = RowMoveGesture();
    final locks = [
      (null, false),
      (3000000, true),
      (3000000, false),
      (5000000, true),
      (null, false),
      (5000000, true),
    ];
    for (final (point, expected) in locks) {
      expect(
        g.lockOnto(point == null ? null : TimelineUs(point)),
        expected,
        reason: 'point $point',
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
        ..begin(
          focalX: 10,
          baseEdge: const SourceUs(1000000),
          curve: SpeedCurve(sourceSpan: const SourceUs(5000000), speed: speed),
        );
      expect(
        g.sourceEdgeAt(10 + dx, 1e-3).us,
        expected,
        reason: 'speed $speed',
      );
    }
  });
}
