import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../thumbnail_tile.dart';
import '../timeline_constants.dart';
import '../timeline_layout.dart';
import '../widgets/ruler.dart';
import '../widgets/timeline_span_box.dart';

/// The time ruler and the video clips' thumbnail strip, for the part of the
/// timeline between [fromPx] and [toPx]. While reordering, the clips are
/// drawn by the reorder layer instead.
class VideoStripTrack extends StatelessWidget {
  const VideoStripTrack({
    super.key,
    required this.layout,
    required this.fromPx,
    required this.toPx,
    required this.shortEdgePx,
    required this.selectedId,
    required this.reordering,
  });

  final TimelineLayout layout;
  final double fromPx;
  final double toPx;
  final int shortEdgePx;
  final String? selectedId;
  final bool reordering;

  @override
  Widget build(BuildContext context) {
    final totalPx = layout.scrollWidthPx;
    final rulerFromPx = math.max(0.0, fromPx);
    final rulerToPx = math.min(totalPx, toPx);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (rulerToPx > rulerFromPx)
          Positioned(
            left: rulerFromPx,
            top: 0,
            width: rulerToPx - rulerFromPx,
            height: TimelineMetrics.rulerHeight,
            child: IgnorePointer(
              child: CustomPaint(
                painter: RulerPainter(
                  fromPx: rulerFromPx,
                  pxPerSecond: layout.pxPerSecond,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        // While reordering, the clips are drawn as squares instead.
        for (final span
            in !reordering
                ? layout.visibleClips(fromPx, toPx)
                : const <ClipSpan>[])
          TimelineSpanBox(
            key: ValueKey(span.clip.id),
            span: span,
            pxPerUs: layout.pxPerUs,
            selected: span.clip.id == selectedId,
            top: TimelineMetrics.stripTop,
            height: TimelineMetrics.stripHeight,
            content: ClipRRect(
              borderRadius: BorderRadius.circular(TimelineMetrics.clipRadiusPx),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  for (final tile in span.tiles)
                    Positioned(
                      key: ValueKey(tile.slot),
                      left: tile.leftPx - TimelineMetrics.clipGapPx,
                      top: 0,
                      bottom: 0,
                      width: tile.widthPx + TimelineMetrics.tileOverlapPx,
                      child: ThumbnailTile(
                        uri: span.clip.sourceUri,
                        timeUs: tile.timeUs.us,
                        minShortEdgePx: shortEdgePx,
                        exact: layout.exactFrames,
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
