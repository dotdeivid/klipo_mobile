import 'dart:math' as math;

import 'timeline_constants.dart';

/// State and math of a long-press reorder: the clip held, where it was and
/// where it would go.
class ReorderGesture {
  /// Id of the clip held; null when no reorder is running.
  String? clipId;
  int from = 0;
  int to = 0;
  double fingerX = 0;

  /// Viewport x of the first square.
  double rowLeft = 0;

  /// False on the first frame, when the squares still have the clips'
  /// sizes, so they shrink into place.
  bool settled = false;

  /// While the held square shrinks (just [settled]) its moves are animated;
  /// after that it follows the finger at once.
  bool shrinking = false;

  /// Counts holds, so a late timer of an earlier hold leaves this one alone.
  int hold = 0;

  bool get active => clipId != null;

  /// Distance between the left edges of two neighbouring squares.
  static const squareStepPx =
      TimelineMetrics.stripHeight + TimelineMetrics.reorderGapPx;

  /// Lifts the clip at [index] with the finger at [fingerX]: its square
  /// starts under the finger.
  void begin({
    required String id,
    required int index,
    required double fingerX,
  }) {
    clipId = id;
    from = index;
    to = index;
    this.fingerX = fingerX;
    rowLeft = fingerX - index * squareStepPx - TimelineMetrics.stripHeight / 2;
    settled = false;
    shrinking = false;
    hold++;
  }

  /// Index the held clip would take if dropped now, among [count] clips.
  int targetIndex(int count) {
    final slot =
        (fingerX - rowLeft - TimelineMetrics.stripHeight / 2) / squareStepPx;
    return slot.round().clamp(0, count - 1);
  }

  /// How far content should move per tick, with a finger at [fingerX] in a
  /// viewport of [viewportWidth]: positive near the left edge (content moves
  /// right), negative near the right one, 0 elsewhere. Shared by every
  /// drag that scrolls near the edges.
  static double edgeScrollDelta(double fingerX, double viewportWidth) {
    if (fingerX < TimelineMetrics.reorderEdgePx) {
      return TimelineMetrics.reorderScrollPxPerTick;
    }
    if (fingerX > viewportWidth - TimelineMetrics.reorderEdgePx) {
      return -TimelineMetrics.reorderScrollPxPerTick;
    }
    return 0;
  }

  /// With the finger near an edge, the new left of the row, moved the other
  /// way so far clips come into reach; null when it does not move.
  double? scrolledRowLeft({required int count, required double viewportWidth}) {
    final rowWidthPx = count * squareStepPx - TimelineMetrics.reorderGapPx;
    final delta = edgeScrollDelta(fingerX, viewportWidth);
    if (delta == 0) return null;
    // Keep the row's ends reachable, never scrolled past them.
    final minLeft = math.min(
      TimelineMetrics.reorderEdgePx,
      viewportWidth - TimelineMetrics.reorderEdgePx - rowWidthPx,
    );
    final left = (rowLeft + delta).clamp(
      minLeft,
      TimelineMetrics.reorderEdgePx,
    );
    if (left == rowLeft) return null;
    return left;
  }
}
