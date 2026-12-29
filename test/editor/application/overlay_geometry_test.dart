import 'package:klipo_mobile/editor/domain/media_time.dart';

import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/core/features/ui/overlay_kind.dart';
import 'package:klipo_mobile/editor/application/overlay_geometry.dart';
import 'package:klipo_mobile/editor/presentation/core_overlay_kinds.dart';
import 'package:klipo_mobile/editor/domain/overlay.dart';

import '../../helpers/cache_faker.dart';
import '../../helpers/overlay_faker.dart';

void main() {
  test('overlay boxes follow the export geometry and hit testing', () {
    const canvas = Size(400, 800);
    final caches = testCaches();
    final kinds = OverlayKinds(coreOverlayKinds);
    final picture = fakeOverlay(
      content: const ImageContent(sourceUri: 'a', aspectRatio: 2),
      placement: const OverlayPlacement(
        centerX: 0.25,
        centerY: 0.5,
        scale: 0.5,
        rotationDegrees: 90,
      ),
    );

    // Picture: baseWidthFraction (0.4) of the canvas width, times scale.
    final box = overlayBoxOf(picture, canvas, caches, kinds: kinds);
    expect(box.center, const Offset(100, 400));
    expect(box.size.width, closeTo(400 * 0.4 * 0.5, 1e-9));
    expect(box.size.height, closeTo(box.size.width / 2, 1e-9));
    expect(box.rotationRadians, closeTo(math.pi / 2, 1e-9));

    // Rotated a quarter turn: it is tall, not wide.
    expect(box.contains(const Offset(100, 400 + 35)), isTrue);
    expect(box.contains(const Offset(100 + 35, 400)), isFalse);
    expect(box.contains(const Offset(100 + 35, 400), slop: 30), isTrue);

    // Text size is relative to the canvas height: same look at any size.
    final text = fakeOverlay(content: const TextContent(text: 'Hola'));
    final small = overlayBoxOf(
      text,
      const Size(200, 400),
      caches,
      kinds: kinds,
    ).size;
    final large = overlayBoxOf(
      text,
      const Size(400, 800),
      caches,
      kinds: kinds,
    ).size;
    expect(large.width, closeTo(small.width * 2, 1e-6));
    expect(large.height, closeTo(small.height * 2, 1e-6));

    // Only overlays whose [start, end) holds the position show.
    final early = fakeOverlay(startUs: 0, durationUs: 1000000);
    final late = fakeOverlay(startUs: 1000000, durationUs: 1000000);
    expect(overlaysAt([early, late], TimelineUs(0)), [early]);
    expect(overlaysAt([early, late], TimelineUs(1000000)), [late]);
    expect(overlaysAt([early, late], TimelineUs(2000000)), isEmpty);
  });
}
