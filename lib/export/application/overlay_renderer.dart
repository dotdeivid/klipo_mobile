import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/hash/stable_hash.dart';
import '../../editor/application/overlay_text_layout.dart';
import '../../editor/domain/overlay.dart';
import 'overlay_png_cache.dart';

/// Draws a text [Overlay] at scale 1 on a canvas of [canvasPx] pixels, as a
/// transparent PNG written to the app cache, and returns its path. The text
/// size is `sizeFraction * canvasPx.height`; the PNG is as large as the text
/// box (with its background padding), not the whole canvas. Used by the
/// export; the preview draws the same rendering live.
typedef OverlayRenderer = Future<String> Function(
  Overlay overlay,
  Size canvasPx,
  OverlayPngCache png,
);

/// The Flutter renderer. It is part of the core, not of a feature: a
/// project keeps its text overlays when the text feature is disabled, and
/// the export still draws them. Tests override it.
final overlayRendererProvider = Provider<OverlayRenderer>(
  (ref) =>
      (overlay, canvasPx, png) => renderOverlayPng(overlay, canvasPx, png),
);

/// Width in pixels of the text at [path] at scale 1, which is the PNG's own
/// width unless it was downscaled to fit [maxOverlayPngSide]; the overlay is
/// sized from it, so a capped PNG still ends up the size the preview shows.
/// The layout width of the PNGs rendered into [png] is remembered there.
Future<int> pngWidth(String path, OverlayPngCache png) async {
  final layoutWidth = png.layoutWidthOf(path);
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
  Size canvasPx,
  OverlayPngCache png, {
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
  final key = stableHash(
    '${content.text}|${content.font.name}|${content.weight.name}|'
    '${content.sizeFraction}|${content.color}|${content.background}|'
    '${canvasPx.width}x${canvasPx.height}',
  );
  final path = await writeOverlayPng(
    recorder.endRecording(),
    width,
    height,
    'text_$key',
    directory,
    png,
  );
  png.rememberLayoutWidth(path, layoutWidth);
  return path;
}

/// PNGs written or reused by this process: [_pruneOld] never deletes them,
/// so an export that is still running keeps its files.
final _usedThisSession = <String>{};

/// Encodes [picture] as a [width] x [height] PNG named [name] in [directory]
/// (by default the cache folder) and returns its path. Features that render
/// their own overlay pieces for the export write them with it. The first
/// write into [png] cleans the folder of stale files. [name] should come from
/// [stableHash] of everything that is drawn.
Future<String> writeOverlayPng(
  ui.Picture picture,
  int width,
  int height,
  String name,
  Directory? directory,
  OverlayPngCache png,
) async {
  // On Android the system temp directory is the app's own cache folder.
  final folder =
      directory ?? Directory('${Directory.systemTemp.path}/klipo_overlays');
  await folder.create(recursive: true);
  if (png.takePrune()) await _pruneOld(folder);
  final file = File('${folder.path}/$name.png');
  _usedThisSession.add(file.path);
  // The name depends on everything drawn, so an existing file is the same
  // bitmap: skip the GPU readback, the encoding and the write.
  if (await file.exists() && await file.length() > 0) {
    picture.dispose();
    return file.path;
  }
  final image = await picture.toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  if (data == null) throw StateError('Could not encode the overlay as PNG');
  // Written aside and renamed, so a crash never leaves a half PNG that a
  // later export would reuse.
  // The temp name is unique per write, so concurrent writes of the same
  // name never share a file; losing the rename race is fine because the
  // winner wrote the same bitmap.
  final partial = File('${file.path}.${_tempCounter++}.tmp');
  await partial.writeAsBytes(data.buffer.asUint8List(), flush: true);
  try {
    await partial.rename(file.path);
  } on FileSystemException {
    if (await file.exists() && await file.length() > 0) {
      if (await partial.exists()) await partial.delete();
    } else {
      rethrow;
    }
  }
  return file.path;
}

int _tempCounter = 0;

/// Deletes PNGs of past sessions older than an hour, once per cache. Files
/// this process wrote or reused are kept, whatever their age.
Future<void> _pruneOld(Directory folder) async {
  final limit = DateTime.now().subtract(const Duration(hours: 1));
  try {
    await for (final entry in folder.list()) {
      if (entry is File &&
          !_usedThisSession.contains(entry.path) &&
          (await entry.lastModified()).isBefore(limit)) {
        await entry.delete();
      }
    }
  } on FileSystemException {
    // Cleaning up is best effort.
  }
}

/// Draws the picture encoded in [bytes] to fill a [width] x [height] PNG
/// (cropped to cover it, centered) written to the app cache, and returns its
/// path: the piece of a picture overlay that moves. [name] should come from
/// [stableHash] of everything that is drawn.
Future<String> renderPicturePng(
  Uint8List bytes,
  int width,
  int height,
  String name,
  OverlayPngCache png, {
  Directory? directory,
}) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final image = (await codec.getNextFrame()).image;
  codec.dispose();
  final source = ui.Size(image.width.toDouble(), image.height.toDouble());
  final target = ui.Size(width.toDouble(), height.toDouble());
  // The largest centered part of the picture with the target's proportions.
  final fit = source.width / source.height > target.width / target.height
      ? ui.Size(source.height * target.width / target.height, source.height)
      : ui.Size(source.width, source.width * target.height / target.width);
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawImageRect(
    image,
    ui.Rect.fromCenter(
      center: source.center(ui.Offset.zero),
      width: fit.width,
      height: fit.height,
    ),
    ui.Offset.zero & target,
    ui.Paint()..filterQuality = ui.FilterQuality.high,
  );
  image.dispose();
  return writeOverlayPng(
    recorder.endRecording(),
    width,
    height,
    name,
    directory,
    png,
  );
}
