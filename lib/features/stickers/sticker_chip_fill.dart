import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';

import 'domain/sticker_content.dart';

/// The still frames drawn for the timeline, by asset and size: a sticker is
/// rendered once, however many chips or rebuilds show it.
final _stills = <String, Future<ui.Image?>>{};

Future<ui.Image?> _still(String asset, int side) =>
    _stills.putIfAbsent('$asset@$side', () async {
      try {
        final composition = await AssetLottie(asset).load();
        final drawable = LottieDrawable(composition)..setProgress(0);
        final recorder = ui.PictureRecorder();
        drawable.draw(
          ui.Canvas(recorder),
          Rect.fromLTWH(0, 0, side.toDouble(), side.toDouble()),
          fit: BoxFit.contain,
        );
        final picture = recorder.endRecording();
        final image = await picture.toImage(side, side);
        picture.dispose();
        return image;
      } on Object {
        // Not kept: a passing failure (e.g. memory) is tried again next time.
        Future.microtask(() => _stills.remove('$asset@$side'));
        return null;
      }
    });

/// What fills a sticker's chip in the timeline: its static icon repeated in
/// squares as tall as the row, the way a picture repeats its thumbnail. It
/// does not animate there.
class StickerChipFill extends StatefulWidget {
  const StickerChipFill({
    required this.content,
    required this.sidePx,
    super.key,
  });

  final StickerContent content;

  /// Height of the row in device pixels, which the still is drawn at.
  final int sidePx;

  @override
  State<StickerChipFill> createState() => _StickerChipFillState();
}

class _StickerChipFillState extends State<StickerChipFill> {
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(StickerChipFill old) {
    super.didUpdateWidget(old);
    if (old.content != widget.content || old.sidePx != widget.sidePx) _load();
  }

  Future<void> _load() async {
    final content = widget.content;
    final image = await _still(content.asset, widget.sidePx);
    if (mounted && content == widget.content) setState(() => _image = image);
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) return const SizedBox.expand();
    return CustomPaint(painter: _TilesPainter(image), size: Size.infinite);
  }
}

/// Paints [image] in squares as tall as the canvas, left to right, only
/// where the canvas is visible.
class _TilesPainter extends CustomPainter {
  _TilesPainter(this.image);

  // Shared through the cache: never disposed here.
  final ui.Image image;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.height;
    if (side <= 0) return;
    final source = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    final visible = canvas.getLocalClipBounds();
    final paint = Paint()..filterQuality = FilterQuality.low;
    final first = math.max(0, (visible.left / side).floor());
    final last = math.min(size.width, visible.right);
    for (var x = first * side; x < last; x += side) {
      canvas.drawImageRect(
        image,
        source,
        Rect.fromLTWH(x, 0, side, side),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_TilesPainter old) => !identical(old.image, image);
}
