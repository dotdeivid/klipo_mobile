import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../timeline_constants.dart';
import '../timeline_layout.dart';
import '../timeline_reorder_gesture.dart';
import '../widgets/overlay_chip.dart';
import '../widgets/timeline_overlays.dart';

/// The clips as squares in a row while reordering, the held one under the
/// finger and the others making room where it would go. The texts locked to
/// a clip (its lyrics) shrink and move with it, in their own lane.
class ClipReorderLayer extends StatelessWidget {
  const ClipReorderLayer({
    super.key,
    required this.layout,
    required this.reorder,
    required this.stripLeftPx,
    required this.shortEdgePx,
    required this.onHeldGone,
  });

  final TimelineLayout layout;
  final ReorderGesture reorder;
  final double stripLeftPx;
  final int shortEdgePx;

  /// Called after the frame when the held clip is no longer in the project.
  final VoidCallback onHeldGone;

  /// Ids of the overlays locked to a video clip of [layout]'s project: this
  /// layer draws them while reordering, so their own row hides them.
  static Set<String> followerIds(TimelineLayout layout) {
    final clipIds = {for (final clip in layout.project.clips) clip.id};
    return {
      for (final overlay in layout.project.overlays)
        if (overlay.content.lockedToAudio &&
            clipIds.contains(overlay.content.linkedAudioId))
          overlay.id,
    };
  }

  /// The chips of the overlays locked to clip [clipId], animated like its
  /// square: from their place in the row to [left] with [width] once
  /// [ReorderGesture.settled], over [duration].
  Iterable<Widget> _followers(
    String clipId, {
    required double left,
    required double width,
    required Duration duration,
  }) sync* {
    final overlays = layout.project.overlays;
    for (var i = 0; i < overlays.length; i++) {
      final overlay = overlays[i];
      if (!overlay.content.lockedToAudio ||
          overlay.content.linkedAudioId != clipId ||
          !layout.overlayHasRow(i)) {
        continue;
      }
      final span = layout.overlaySpan(i);
      yield AnimatedPositioned(
        key: ValueKey('follower-${overlay.id}'),
        duration: duration,
        curve: Curves.easeOutCubic,
        left: reorder.settled
            ? left
            : stripLeftPx + span.leftPx + TimelineMetrics.clipGapPx,
        top: TimelineMetrics.overlayLaneTop(
          layout.overlayRowTop(i),
          layout.overlayLanes[i],
        ),
        width: reorder.settled
            ? width
            : span.widthPx - 2 * TimelineMetrics.clipGapPx,
        height: TimelineMetrics.overlayLaneHeight,
        child: OverlayChip(overlay: overlay, selected: false),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final project = layout.project;
    final clips = project.clips;
    final from = clips.indexWhere((c) => c.id == reorder.clipId);
    if (from < 0) {
      SchedulerBinding.instance.addPostFrameCallback((_) => onHeldGone());
      return const SizedBox.shrink();
    }
    reorder.from = from;
    const stepPx = ReorderGesture.squareStepPx;
    final squares = <Widget>[];
    var rest = 0;
    for (var i = 0; i < clips.length; i++) {
      final clip = clips[i];
      if (clip.id == reorder.clipId) continue;
      final slot = rest < reorder.to ? rest : rest + 1;
      rest++;
      squares.addAll(
        _followers(
          clip.id,
          left: reorder.rowLeft + slot * stepPx,
          width: TimelineMetrics.stripHeight,
          duration: TimelineMetrics.reorderAnimation,
        ),
      );
      squares.add(
        AnimatedPositioned(
          key: ValueKey(clip.id),
          duration: TimelineMetrics.reorderAnimation,
          curve: Curves.easeOutCubic,
          left: reorder.settled
              ? reorder.rowLeft + slot * stepPx
              : stripLeftPx + project.clipStartUs(i).us * layout.pxPerUs,
          top: TimelineMetrics.stripTop,
          width: reorder.settled
              ? TimelineMetrics.stripHeight
              : clip.durationUs.us * layout.pxPerUs -
                    2 * TimelineMetrics.clipGapPx,
          height: TimelineMetrics.stripHeight,
          child: ReorderSquare(clip: clip, shortEdgePx: shortEdgePx),
        ),
      );
    }
    // The held clip by id: the strip may have changed since it was picked.
    final held = clips.firstWhere((c) => c.id == reorder.clipId);
    squares.addAll(
      _followers(
        held.id,
        left: reorder.fingerX - TimelineMetrics.stripHeight / 2,
        width: TimelineMetrics.stripHeight,
        duration: reorder.settled && !reorder.shrinking
            ? Duration.zero
            : TimelineMetrics.reorderAnimation,
      ),
    );
    squares.add(
      AnimatedPositioned(
        key: ValueKey(held.id),
        // Follows the finger at once; only the first shrink is animated.
        duration: reorder.settled && !reorder.shrinking
            ? Duration.zero
            : TimelineMetrics.reorderAnimation,
        left: reorder.settled
            ? reorder.fingerX - TimelineMetrics.stripHeight / 2
            : stripLeftPx +
                  project.clipStartUs(reorder.from).us * layout.pxPerUs,
        top: TimelineMetrics.stripTop - TimelineMetrics.reorderHeldLiftPx,
        width: reorder.settled
            ? TimelineMetrics.stripHeight
            : held.durationUs.us * layout.pxPerUs -
                  2 * TimelineMetrics.clipGapPx,
        height: TimelineMetrics.stripHeight,
        child: ReorderSquare(clip: held, shortEdgePx: shortEdgePx, held: true),
      ),
    );
    return Stack(clipBehavior: Clip.none, children: squares);
  }
}
