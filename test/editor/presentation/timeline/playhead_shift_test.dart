import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/presentation/timeline/timeline_scroll_controller.dart';

void main() {
  test('advancePlayheadShift moves the playhead until the right edge', () {
    // Viewport 400: center 200, edge margin 24 -> max shift 176.
    const cases = <(double shift, double delta, double expected)>[
      (0, 50, 50), // content still, playhead advances
      (100, 40, 140),
      (150, 80, 176), // reaches the edge: content scrolls from here
      (176, 10, 176), // pinned at the edge
      (0, -500, -176), // loop restart cannot leave the viewport
    ];
    for (final (shift, delta, expected) in cases) {
      expect(
        TimelineScrollController.advancePlayheadShift(
          shift: shift,
          deltaPx: delta,
          viewportWidth: 400,
          marginPx: 24,
        ),
        expected,
        reason: 'shift $shift delta $delta',
      );
    }
  });
}
