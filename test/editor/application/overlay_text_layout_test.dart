import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/overlay_text_layout.dart';
import 'package:klipo_mobile/editor/domain/overlay.dart';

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

  test('letterRects tile the box and reveal line by line', () {
    TextContent content(String text) =>
        TextContent(text: text, background: 0xFF000000);
    final layout = OverlayTextLayout(content('ab\ncd'), fontSize: 40);
    final rects = layout.letterRects;
    expect(rects, hasLength(4));
    // Two lines: the first reaches the top, the last the bottom, no gap.
    expect(rects.first.top, 0);
    expect(rects.last.bottom, closeTo(1, 1e-9));
    expect(rects[0].bottom, closeTo(rects[2].top, 1e-9));
    expect(rects[2].top, greaterThan(0));
    layout.dispose();

    // More than 48 letters: units never straddle lines, which read top to
    // bottom.
    final many = OverlayTextLayout(
      content('${'abcdefghij' * 6}\n${'klmnopqrst' * 6}'),
      fontSize: 20,
    );
    final reading = many.letterRects;
    expect(
      reading.length,
      lessThanOrEqualTo(OverlayTextLayout.maxLetterUnits + 2),
    );
    for (var i = 1; i < reading.length; i++) {
      final a = reading[i - 1], b = reading[i];
      final sameLine = (a.top - b.top).abs() < 1e-9;
      expect(sameLine ? b.left >= a.left : b.top >= a.bottom - 1e-9, isTrue);
    }
    many.dispose();
  });
}
