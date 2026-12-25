import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../application/thumbnail_loader.dart';

/// One frame of the strip. Loads on mount and cancels when scrolled away.
class ThumbnailTile extends ConsumerStatefulWidget {
  const ThumbnailTile({
    super.key,
    required this.uri,
    required this.timeUs,
    required this.minShortEdgePx,
    required this.exact,
  });

  final String uri;
  final int timeUs;
  final int minShortEdgePx;
  final bool exact;

  @override
  ConsumerState<ThumbnailTile> createState() => _ThumbnailTileState();
}

class _ThumbnailTileState extends ConsumerState<ThumbnailTile> {
  Uint8List? _bytes;
  ThumbnailRequest? _request;

  @override
  void initState() {
    super.initState();
    final loader = ref.read(thumbnailLoaderProvider);
    _bytes = loader.peek(
      ThumbnailLoader.keyOf(
        widget.uri,
        widget.timeUs,
        widget.minShortEdgePx,
        widget.exact,
      ),
    );
    if (_bytes != null) return;
    _bytes = loader.nearest(widget.uri, widget.timeUs, widget.minShortEdgePx);
    final request = loader.load(
      uri: widget.uri,
      timeUs: widget.timeUs,
      minShortEdgePx: widget.minShortEdgePx,
      exact: widget.exact,
    );
    _request = request;
    request.bytes.then((bytes) {
      if (mounted && bytes != null) setState(() => _bytes = bytes);
    });
  }

  @override
  void dispose() {
    _request?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) {
      return ColoredBox(
        color: Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF3C3F44)
            : const Color(0xFFC9CBCF),
      );
    }
    return Image.memory(
      bytes,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      filterQuality: FilterQuality.low,
    );
  }
}
