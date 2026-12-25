import 'dart:io';
import 'dart:ui' as ui;
import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../editor/application/overlay_text_layout.dart';
import '../../editor/domain/overlay.dart';

/// Draws a text [Overlay] at scale 1 on a canvas of [canvasPx] pixels, as a
/// transparent PNG written to the app cache, and returns its path. The text
/// size is `sizeFraction * canvasPx.height`; the PNG is as large as the text
/// box (with its background padding), not the whole canvas. Used by the
/// export; the preview draws the same rendering live.
typedef OverlayRenderer = Future<String> Function(
  Overlay overlay,
  Size canvasPx,
);

/// The Flutter renderer; the editor overrides it. Until then, using it fails.
final overlayRendererProvider = Provider<OverlayRenderer>(
  (ref) =>
      (overlay, canvasPx) => throw UnimplementedError(
        'No overlay renderer is installed (overlayRendererProvider)',
      ),
);

/// Width in pixels of the PNG at [path], read from its header.
Future<int> pngWidth(String path) async {
  final file = await File(path).open();
  try {
    final header = await file.read(24);
    if (header.length < 24) throw FormatException('Not a PNG: $path');
    // IHDR width: big-endian, bytes 16..19.
    return (header[16] << 24) |
        (header[17] << 16) |
        (header[18] << 8) |
        header[19];
  } finally {
    await file.close();
  }
}

/// The real renderer: draws the text with [OverlayTextLayout], the same
/// layout the preview uses, at `sizeFraction * canvasPx.height` of font size
/// onto a transparent bitmap as large as the text box, and writes it as a PNG
/// in [directory] (by default a folder of the app's cache). The file name
/// depends on what is drawn, so repeated exports reuse it.
Future<String> renderOverlayPng(
  Overlay overlay,
  Size canvasPx, {
  Directory? directory,
}) async {
  final content = overlay.content;
  if (content is! TextContent) {
    throw ArgumentError('Only text overlays are rendered, got $content');
  }
  final layout = OverlayTextLayout(
    content,
    fontSize: content.sizeFraction * canvasPx.height,
  );
  final width = layout.size.width.ceil();
  final height = layout.size.height.ceil();
  final recorder = ui.PictureRecorder();
  layout.paint(ui.Canvas(recorder));
  layout.dispose();
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  if (data == null) throw StateError('Could not encode the overlay as PNG');
  final folder =
      directory ?? Directory('${Directory.systemTemp.path}/klipo_overlays');
  await folder.create(recursive: true);
  final key = Object.hash(content, canvasPx.width, canvasPx.height);
  final file = File('${folder.path}/text_${key.toUnsigned(32)}.png');
  await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
  return file.path;
}
