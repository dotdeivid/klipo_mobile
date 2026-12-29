import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/lyrics_scene.dart';
import 'package:klipo_mobile/editor/application/overlay_text_layout.dart';
import 'package:klipo_mobile/editor/domain/overlay.dart';
import 'package:klipo_mobile/export/application/overlay_renderer.dart';

import '../../helpers/overlay_faker.dart';

void main() {
  testWidgets('renderOverlayPng writes a PNG as wide as the shared layout', (
    tester,
  ) async {
    final folder = Directory.systemTemp.createTempSync('klipo_overlay_test');
    addTearDown(() => folder.deleteSync(recursive: true));
    const canvas = Size(1080, 1920);
    const plain = TextContent(text: 'Hola', sizeFraction: 0.05);
    final boxed = plain.copyWith(background: 0xB3000000);

    await tester.runAsync(() async {
      for (final content in [plain, boxed]) {
        final path = await renderOverlayPng(
          fakeOverlay(content: content),
          canvas,
          directory: folder,
        );
        final bytes = File(path).readAsBytesSync();
        // PNG signature, then a width that is the layout's, rounded up.
        expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
        final expected = OverlayTextLayout.measure(
          content,
          content.sizeFraction * canvas.height,
        );
        expect(await pngWidth(path), expected.width.ceil());
      }

      // The background box makes it wider; the same input reuses the file.
      final a = await renderOverlayPng(
        fakeOverlay(id: 'x', content: plain),
        canvas,
        directory: folder,
      );
      final b = await renderOverlayPng(
        fakeOverlay(id: 'y', content: plain),
        canvas,
        directory: folder,
      );
      final c = await renderOverlayPng(
        fakeOverlay(content: boxed),
        canvas,
        directory: folder,
      );
      expect(a, b);
      expect(await pngWidth(c), greaterThan(await pngWidth(a)));

      // Pictures are not rendered: the engine reads them directly.
      await expectLater(
        renderOverlayPng(
          fakeOverlay(
            content: const ImageContent(sourceUri: 'u', aspectRatio: 1),
          ),
          canvas,
          directory: folder,
        ),
        throwsArgumentError,
      );
    });
  });

  testWidgets('renderLyricsPiecePng writes one file per piece', (tester) async {
    final folder = Directory.systemTemp.createTempSync('klipo_lyrics_test');
    addTearDown(() => folder.deleteSync(recursive: true));
    final content = LyricsContent(lrc: '[00:01.00] Uno dos\n[00:02.00] Tres\n');

    await tester.runAsync(() async {
      final paths = [
        for (final piece in [LyricsPiece.waiting, LyricsPiece.cursor, 0, 1])
          await renderLyricsPiecePng(content, piece, 40, directory: folder),
      ];
      // The waiting dots, the cursor and each line never share (and overwrite) a file.
      expect(paths.toSet(), hasLength(4));
    });
  });
}
