import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../application/thumbnail_loader.dart';

/// A picture's thumbnail as squares as tall as its box, center-cropped and
/// repeated side by side across the width; the last one is clipped. The
/// thumbnail is decoded once and only the visible squares are painted, so
/// long chips cost the same as short ones.
class RepeatedThumbnail extends ConsumerStatefulWidget {
  const RepeatedThumbnail({
    required this.uri,
    this.minShortEdgePx = 64,
    super.key,
  });

  final String uri;
  final int minShortEdgePx;

  @override
  ConsumerState<RepeatedThumbnail> createState() => _RepeatedThumbnailState();
}

class _RepeatedThumbnailState extends ConsumerState<RepeatedThumbnail> {
  Uint8List? _bytes;
  ui.Image? _image;
  ThumbnailRequest? _request;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(RepeatedThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uri != widget.uri ||
        oldWidget.minShortEdgePx != widget.minShortEdgePx) {
      _request?.cancel();
      _request = null;
      _load();
    }
  }

  void _load() {
    final loader = ref.read(thumbnailLoaderProvider);
    final cached = loader.peek(
      ThumbnailLoader.keyOf(widget.uri, 0, widget.minShortEdgePx, false),
    );
    if (cached != null) {
      _show(cached);
      return;
    }
    final near = loader.nearest(widget.uri, 0, widget.minShortEdgePx);
    if (near != null) _show(near);
    final request = loader.load(
      uri: widget.uri,
      timeUs: 0,
      minShortEdgePx: widget.minShortEdgePx,
      exact: false,
    );
    _request = request;
    request.bytes.then((bytes) {
      if (mounted && identical(_request, request) && bytes != null) {
        _show(bytes);
      }
    });
  }

  /// Decodes [bytes] unless they are the ones shown.
  void _show(Uint8List bytes) {
    if (identical(bytes, _bytes)) return;
    _bytes = bytes;
    ui.decodeImageFromList(bytes, (image) {
      if (!mounted || !identical(bytes, _bytes)) {
        image.dispose();
        return;
      }
      setState(() {
        _image?.dispose();
        _image = image;
      });
    });
  }

  @override
  void dispose() {
    _request?.cancel();
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) {
      return ColoredBox(
        color: Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF3C3F44)
            : const Color(0xFFC9CBCF),
      );
    }
    return CustomPaint(painter: _SquaresPainter(image), size: Size.infinite);
  }
}

/// Paints [image] center-cropped into squares as tall as the canvas, left to
/// right, only where the canvas is visible.
class _SquaresPainter extends CustomPainter {
  _SquaresPainter(this.image);

  final ui.Image image;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.height;
    if (side <= 0) return;
    final crop = math.min(image.width, image.height).toDouble();
    final source = Rect.fromLTWH(
      (image.width - crop) / 2,
      (image.height - crop) / 2,
      crop,
      crop,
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
  bool shouldRepaint(_SquaresPainter old) => !identical(old.image, image);
}
