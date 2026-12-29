import 'dart:io';
import 'dart:ui' as ui;
import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../editor/application/lyrics_layout.dart';
import '../../editor/application/lyrics_scene.dart';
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

/// The Flutter renderer. It is part of the core, not of a feature: a
/// project keeps its text overlays when the text feature is disabled, and
/// the export still draws them. Tests override it.
final overlayRendererProvider = Provider<OverlayRenderer>(
  (ref) =>
      (overlay, canvasPx) => renderOverlayPng(overlay, canvasPx),
);

/// Width the layout of each rendered PNG has before any downscale; the file
/// itself may be smaller (see [overlayPngScale]).
final _layoutWidths = <String, int>{};
var _pruned = false;

/// Width in pixels of the text at [path] at scale 1, which is the PNG's own
/// width unless it was downscaled to fit [maxOverlayPngSide]; the overlay is
/// sized from it, so a capped PNG still ends up the size the preview shows.
Future<int> pngWidth(String path) async {
  final layoutWidth = _layoutWidths[path];
  if (layoutWidth != null) return layoutWidth;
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
  final layoutWidth = layout.size.width.ceil();
  // Drawn smaller when the box is too large; the overlay is stretched back.
  final scale = overlayPngScale(layout.size);
  final width = (layout.size.width * scale).ceil();
  final height = (layout.size.height * scale).ceil();
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  if (scale < 1) canvas.scale(scale);
  layout.paint(canvas);
  layout.dispose();
  final key = Object.hash(content, canvasPx.width, canvasPx.height);
  final path = await _writePng(
    recorder.endRecording(),
    width,
    height,
    'text_${key.toUnsigned(32)}',
    directory,
  );
  _layoutWidths[path] = layoutWidth;
  return path;
}

/// Draws piece [piece] of lyrics [content] (see [LyricsPiece]) at
/// [fontSize] onto a transparent bitmap of its own size and writes it as a
/// PNG; returns its path. The caller picks [fontSize] so the pieces of one
/// overlay share the scale of its box.
typedef LyricsPieceRenderer = Future<String> Function(
  LyricsContent content,
  int piece,
  double fontSize,
);

/// The Flutter lyrics renderer; tests override it.
final lyricsRendererProvider = Provider<LyricsPieceRenderer>(
  (ref) =>
      (content, piece, fontSize) =>
          renderLyricsPiecePng(content, piece, fontSize),
);

/// The real [LyricsPieceRenderer], writing to [directory] (by default the
/// same cache folder as texts).
Future<String> renderLyricsPiecePng(
  LyricsContent content,
  int piece,
  double fontSize, {
  Directory? directory,
}) async {
  final layout = LyricsLayout.of(content);
  final scale = fontSize / LyricsLayout.referenceFontSize;
  final size = layout.pieceSize(piece) * scale;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)..scale(scale);
  layout.paintPiece(canvas, piece);
  // The piece goes in the name as is: hashing it with the rest can collide.
  final key = Object.hash(content, fontSize).toUnsigned(32);
  final name = switch (piece) {
    LyricsPiece.waiting => 'waiting',
    LyricsPiece.cursor => 'cursor',
    _ => '$piece',
  };
  return _writePng(
    recorder.endRecording(),
    size.width.ceil(),
    size.height.ceil(),
    'lyrics_${key}_$name',
    directory,
  );
}

/// Encodes [picture] as a [width] x [height] PNG named [name] in [directory]
/// (by default the cache folder) and returns its path.
Future<String> _writePng(
  ui.Picture picture,
  int width,
  int height,
  String name,
  Directory? directory,
) async {
  final image = await picture.toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  if (data == null) throw StateError('Could not encode the overlay as PNG');
  final folder =
      directory ?? Directory('${Directory.systemTemp.path}/klipo_overlays');
  await folder.create(recursive: true);
  if (!_pruned) {
    _pruned = true;
    await _pruneOld(folder);
  }
  final file = File('${folder.path}/$name.png');
  await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
  return file.path;
}

/// Deletes PNGs of past sessions, once per run: every export rewrites the
/// files it uses, so only stale ones are old.
Future<void> _pruneOld(Directory folder) async {
  final limit = DateTime.now().subtract(const Duration(hours: 1));
  try {
    await for (final entry in folder.list()) {
      if (entry is File && (await entry.lastModified()).isBefore(limit)) {
        await entry.delete();
      }
    }
  } on FileSystemException {
    // Cleaning up is best effort.
  }
}
