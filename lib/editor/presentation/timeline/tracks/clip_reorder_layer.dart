import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../timeline_constants.dart';
import '../timeline_layout.dart';
import '../timeline_reorder_gesture.dart';
import '../widgets/timeline_overlays.dart';

/// The clips as squares in a row while reordering, the held one under the
/// finger and the others making room where it would go.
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
    squares.add(
      AnimatedPositioned(
        key: ValueKey(held.id),
        // Follows the finger at once; only the first shrink is animated.
        duration: reorder.settled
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
