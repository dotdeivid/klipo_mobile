import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../application/editor_controller.dart';
import '../timeline_constants.dart';
import '../timeline_layout.dart';
import 'audio_bar.dart';
import 'timeline_badges.dart';
import 'timeline_overlays.dart';

/// A clip or audio with its [content], trim shades, badges and, when
/// selected, its frame and handles. Everything from [cutFromPx] (relative to
/// the span) on is dimmed. Must be a direct child of a [Stack].
class TimelineSpanBox extends StatelessWidget {
  const TimelineSpanBox({
    required this.span,
    required this.pxPerUs,
    required this.selected,
    required this.top,
    required this.height,
    required this.content,
    this.cutFromPx,
    this.cutBeforePx,
    super.key,
  });

  final ClipSpan span;
  final double pxPerUs;
  final bool selected;
  final double top;
  final double height;
  final Widget content;
  final double? cutFromPx;

  /// Everything before this (relative to the span's left) is shaded too:
  /// an audio dragged before the timeline's start.
  final double? cutBeforePx;

  @override
  Widget build(BuildContext context) {
    const gapPx = TimelineMetrics.clipGapPx;
    const handleWidthPx = TimelineMetrics.handleWidthPx;
    const badgeGapPx = TimelineMetrics.handleBadgeGapPx;
    final cutFromPx = this.cutFromPx;
    return Positioned(
      left: span.leftPx + gapPx,
      top: top,
      width: math.max(0, span.widthPx - 2 * gapPx),
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(child: content),
          if (!span.clip.fades.isNone)
            Positioned(
              left: span.activeLeftPx,
              width: span.activeRightPx - span.activeLeftPx,
              top: 0,
              bottom: 0,
              child: IgnorePointer(
                child: CustomPaint(
                  painter: FadePainter(
                    fadeInPx: span.clip.fades.inUs * pxPerUs,
                    fadeOutPx: span.clip.fades.outUs * pxPerUs,
                  ),
                ),
              ),
            ),
          if (cutFromPx != null && cutFromPx < span.widthPx)
            Positioned(
              left: math.max(0, cutFromPx),
              top: 0,
              bottom: 0,
              right: 0,
              child: const CutShade(),
            ),
          if (cutBeforePx case final before? when before > 0)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: math.min(before, span.widthPx),
              child: const CutShade(),
            ),
          if (span.activeLeftPx > 0)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: span.activeLeftPx,
              child: const TrimmedShade(),
            ),
          if (span.activeRightPx < span.widthPx)
            Positioned(
              left: span.activeRightPx,
              top: 0,
              bottom: 0,
              right: 0,
              child: const TrimmedShade(),
            ),
          if (span.clip.volume != 1)
            Positioned(
              right:
                  span.widthPx -
                  span.activeRightPx +
                  (selected ? handleWidthPx + badgeGapPx : 4),
              bottom: 4,
              child: VolumeBadge(span.clip),
            ),
          if (SpeedBadge.shows(span.clip.speed.bodySpeed))
            Positioned(
              left:
                  span.activeLeftPx +
                  (selected ? handleWidthPx + badgeGapPx : 4),
              bottom: 4,
              child: SpeedBadge(span.clip.speed.bodySpeed),
            ),
          if (selected) ...[
            Positioned(
              left: span.activeLeftPx,
              width: span.activeRightPx - span.activeLeftPx,
              top: 0,
              bottom: 0,
              child: const SelectionFrame(),
            ),
            Positioned(
              left: span.activeLeftPx,
              top: 0,
              bottom: 0,
              width: handleWidthPx,
              child: TrimHandle(clipId: span.clip.id, edge: TrimEdge.start),
            ),
            Positioned(
              left: span.activeRightPx - handleWidthPx,
              top: 0,
              bottom: 0,
              width: handleWidthPx,
              child: TrimHandle(clipId: span.clip.id, edge: TrimEdge.end),
            ),
            Positioned(
              right: span.widthPx - span.activeRightPx + handleWidthPx + 4,
              top: 4,
              child: DurationBadge(span.clip.durationUs.us),
            ),
          ],
        ],
      ),
    );
  }
}
