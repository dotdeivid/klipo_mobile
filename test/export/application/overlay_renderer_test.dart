import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/overlay_text_layout.dart';
import 'package:klipo_mobile/editor/domain/overlay.dart';
import 'package:klipo_mobile/export/application/overlay_png_cache.dart';
import 'package:klipo_mobile/export/application/overlay_renderer.dart';

import '../../helpers/cache_faker.dart';
import '../../helpers/overlay_faker.dart';

void main() {
  testWidgets('renderOverlayPng writes a PNG as wide as the shared layout', (
    tester,
  ) async {
    final folder = Directory.systemTemp.createTempSync('klipo_overlay_test');
    addTearDown(() => folder.deleteSync(recursive: true));
    const canvas = Size(1080, 1920);
    final caches = testCaches();
    final png = OverlayPngCache.of(caches);
    const plain = TextContent(text: 'Hola', sizeFraction: 0.05);
    final boxed = plain.copyWith(background: 0xB3000000);

    await tester.runAsync(() async {
      for (final content in [plain, boxed]) {
        final path = await renderOverlayPng(
          fakeOverlay(content: content),
          canvas,
          png,
          directory: folder,
        );
        final bytes = File(path).readAsBytesSync();
        // PNG signature, then a width that is the layout's, rounded up.
        expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
        final expected = OverlayTextLayouts.of(caches)
            .measure(content, content.sizeFraction * canvas.height);
        expect(await pngWidth(path, png), expected.width.ceil());
      }

      // The background box makes it wider; the same input reuses the file.
      final a = await renderOverlayPng(
        fakeOverlay(id: 'x', content: plain),
        canvas,
        png,
        directory: folder,
      );
      final b = await renderOverlayPng(
        fakeOverlay(id: 'y', content: plain),
        canvas,
        png,
        directory: folder,
      );
      final c = await renderOverlayPng(
        fakeOverlay(content: boxed),
        canvas,
        png,
        directory: folder,
      );
      expect(a, b);
      expect(await pngWidth(c, png), greaterThan(await pngWidth(a, png)));

      // Pictures are not rendered: the engine reads them directly.
      await expectLater(
        renderOverlayPng(
          fakeOverlay(
            content: const ImageContent(sourceUri: 'u', aspectRatio: 1),
          ),
          canvas,
          png,
          directory: folder,
        ),
        throwsArgumentError,
      );
    });
  });
}
