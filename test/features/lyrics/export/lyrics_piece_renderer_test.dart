import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/overlay.dart';
import 'package:klipo_mobile/export/application/overlay_png_cache.dart';
import 'package:klipo_mobile/features/lyrics/application/lyrics_caches.dart';
import 'package:klipo_mobile/features/lyrics/application/lyrics_piece.dart';
import 'package:klipo_mobile/features/lyrics/domain/lyrics_content.dart';
import 'package:klipo_mobile/features/lyrics/export/lyrics_piece_renderer.dart';

import '../../../helpers/cache_faker.dart';

void main() {
  testWidgets('renderLyricsPiecePng writes one file per piece', (tester) async {
    final folder = Directory.systemTemp.createTempSync('klipo_lyrics_test');
    addTearDown(() => folder.deleteSync(recursive: true));
    final content = LyricsContent(lrc: '[00:01.00] Uno dos\n[00:02.00] Tres\n');

    final caches = testCaches();
    final layout = LyricsCaches.of(caches).layoutOf(content);
    final png = OverlayPngCache.of(caches);

    await tester.runAsync(() async {
      final paths = [
        for (final piece in [LyricsPiece.waiting, LyricsPiece.cursor, 0, 1])
          await renderLyricsPiecePng(layout, piece, 40, png, directory: folder),
      ];
      // The waiting dots, the cursor and each line never share (and overwrite) a file.
      expect(paths.toSet(), hasLength(4));

      // Weight and background change the drawing, so they change the file.
      for (final other in [
        content.copyWith(weight: OverlayWeight.regular),
        content.copyWith(background: 0xFF000000),
      ]) {
        final otherPath = await renderLyricsPiecePng(
          LyricsCaches.of(caches).layoutOf(other),
          0,
          40,
          png,
          directory: folder,
        );
        expect(otherPath, isNot(paths[2]));
      }
    });
  });
}
