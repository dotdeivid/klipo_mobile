import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/reference_canvas.dart';
import 'package:klipo_mobile/editor/presentation/widgets/transform_readout.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('the readout tells what the gesture changed, at the corner', () {
    final cases = <String, ((double, double), (double, double), List<String>)>{
      'a move alone shows nothing': ((1, 0), (1, 0), []),
      'a pinch shows the size': ((1, 0), (1.204, 0), ['120%', '640×360 px']),
      'a twist shows the angle': ((1, 10), (1, 45.4), ['45°']),
      'past half a turn the angle goes negative': ((1, 0), (1, 270), ['-90°']),
      'both at once': ((0.5, 0), (0.25, -30), ['25%', '640×360 px', '-30°']),
    };
    for (final MapEntry(
          key: name,
          value: ((baseScale, baseDegrees), (scale, degrees), lines),
        )
        in cases.entries) {
      expect(
        transformReadoutLines(
          baseScale: baseScale,
          baseDegrees: baseDegrees,
          scale: scale,
          degrees: degrees,
          // 320 x 180 on a canvas drawn at 960 x 540: a third of 1080 tall.
          size: ReferenceCanvas.of(const Size(320, 180), const Size(960, 540)),
        ),
        lines,
        reason: name,
      );
    }

    // A 200 x 100 box turned a quarter stands 100 wide and 200 tall.
    final bounds = turnedBounds(
      const Offset(300, 200),
      const Size(200, 100),
      math.pi / 2,
    );
    expect(bounds.left, moreOrLessEquals(250));
    expect(bounds.top, moreOrLessEquals(100));
    expect(bounds.width, moreOrLessEquals(100));
    expect(bounds.height, moreOrLessEquals(200));
  });
}
