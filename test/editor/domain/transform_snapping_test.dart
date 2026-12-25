import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/clip_transform.dart';
import 'package:klipo_mobile/editor/domain/transform_snapping.dart';

void main() {
  test('snapTransform locks right angles and the canvas center', () {
    // 1000x500 canvas: 10 px is 0.01 of the width and 0.02 of the height.
    final cases = <String, (ClipTransform, ClipTransform, (bool, bool, bool))>{
      'near 90° locks': (
        const ClipTransform(rotationDegrees: 87),
        const ClipTransform(rotationDegrees: 90),
        (true, true, true),
      ),
      'near -180° locks on 180°': (
        const ClipTransform(rotationDegrees: -183),
        const ClipTransform(rotationDegrees: 180),
        (true, true, true),
      ),
      'far from a right angle stays': (
        const ClipTransform(rotationDegrees: 30),
        const ClipTransform(rotationDegrees: 30),
        (false, true, true),
      ),
      'near the center locks each axis': (
        const ClipTransform(offsetX: 0.008, offsetY: 0.3),
        const ClipTransform(offsetY: 0.3),
        (true, true, false),
      ),
      'away from the center stays': (
        const ClipTransform(offsetX: 0.2, offsetY: -0.019),
        const ClipTransform(offsetX: 0.2),
        (true, false, true),
      ),
    };
    for (final MapEntry(key: name, value: (raw, expected, flags))
        in cases.entries) {
      final snapped = snapTransform(raw, canvasWidth: 1000, canvasHeight: 500);
      expect(snapped.transform, expected, reason: name);
      expect(
        (
          snapped.rightAngle,
          snapped.centeredHorizontally,
          snapped.centeredVertically,
        ),
        flags,
        reason: name,
      );
    }
  });
}
