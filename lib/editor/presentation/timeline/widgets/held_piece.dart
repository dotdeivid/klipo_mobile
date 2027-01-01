import 'package:flutter/painting.dart' as painting;
import 'package:material_ui/material_ui.dart';

import '../../../../app/klipo_colors.dart';
import '../timeline_constants.dart';
import '../timeline_row_move_gesture.dart';

/// Where a piece held by a row move ([moving]) is drawn: first where it is,
/// at its own [widthPx] from [leftPx], then shrunk to a square whose left
/// edge is where it would start, following the finger. Only the shrink is
/// animated.
class HeldPiecePosition extends StatelessWidget {
  const HeldPiecePosition({
    required this.moving,
    required this.leftPx,
    required this.widthPx,
    required this.pxPerUs,
    required this.top,
    required this.height,
    required this.child,
    super.key,
  });

  final RowMoveGesture moving;
  final double leftPx;
  final double widthPx;
  final double pxPerUs;
  final double top;
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const gapPx = TimelineMetrics.clipGapPx;
    return AnimatedPositioned(
      duration: moving.settled && !moving.shrinking
          ? Duration.zero
          : TimelineMetrics.reorderAnimation,
      curve: Curves.easeOutCubic,
      left: moving.settled ? moving.startUs.us * pxPerUs : leftPx + gapPx,
      top: top,
      width: moving.settled ? TimelineMetrics.stripHeight : widthPx - 2 * gapPx,
      height: height,
      child: HeldPieceFrame(child: child),
    );
  }
}

/// A held piece's outline and shadow, as a reordered clip's square has.
class HeldPieceFrame extends StatelessWidget {
  const HeldPieceFrame({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    const radius = TimelineMetrics.clipRadiusPx;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: Theme.of(context).colorScheme.primary,
          width: 2,
        ),
        boxShadow: [
          BoxShadow(color: KlipoColors.of(context).dragShadow, blurRadius: 8),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: painting.Clip.antiAlias,
        child: child,
      ),
    );
  }
}
