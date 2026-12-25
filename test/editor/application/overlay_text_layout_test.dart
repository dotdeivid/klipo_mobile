import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/overlay_text_layout.dart';

void main() {
  test('overlayPngScale caps the longest side and keeps the aspect', () {
    const cases = <(Size, double)>[
      (Size(1000, 300), 1),
      (Size(4096, 100), 1),
      (Size(8192, 200), 0.5),
      (Size(300, 16384), 0.25),
    ];
    for (final (size, expected) in cases) {
      expect(overlayPngScale(size), expected, reason: '$size');
    }
  });
}
