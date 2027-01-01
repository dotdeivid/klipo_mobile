import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../domain/media_time.dart';
import '../../../../core/features/ui/klipo_feature.dart';
import '../timeline_constants.dart';
import '../timeline_hit_test.dart';
import '../timeline_layout.dart';
import '../timeline_row_move_gesture.dart';
import '../widgets/held_piece.dart';
import '../widgets/overlay_chip.dart';
import '../widgets/timeline_buttons.dart';

/// The backgrounds of the audio, text and picture rows and the chips of the
/// text and picture rows, for the part of the timeline between [fromPx] and
/// [toPx].
class OverlayRowsTrack extends StatelessWidget {
  const OverlayRowsTrack({
    super.key,
    required this.layout,
    required this.rows,
    required this.fromPx,
    required this.toPx,
    required this.selectedId,
    required this.moving,
    required this.followerStartUs,
    this.hiddenIds = const {},
  });

  final TimelineLayout layout;

  /// The rows the enabled features provide, top to bottom.
  final List<TimelineRow> rows;
  final double fromPx;
  final double toPx;
  final String? selectedId;

  /// The overlay move in progress, whose chip follows the finger.
  final RowMoveGesture moving;

  /// Where a piece moving with the held one is drawn; null for the others.
  final TimelineUs? Function(String id) followerStartUs;

  /// Overlays another layer draws for now (lyrics moving with a reordered
  /// clip): left out of the row.
  final Set<String> hiddenIds;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [..._placeholders(), ..._chips()],
    );
  }

  /// The audio, text and picture rows' backgrounds: strips as long as the
  /// video, or as their own content when it goes further (see
  /// [TimelineLayout.rowEndPx]), also when the row is empty, where they
  /// invite to add something. Their taps are handled by the timeline.
  List<Widget> _placeholders() {
    final project = layout.project;
    final leftPx = math.max(0.0, fromPx);
    Widget? row(
      String key,
      TimelineRowKind kind,
      double top,
      double height,
      IconData icon,
      String label,
      bool empty,
    ) {
      final rightPx = math.min(toPx, layout.rowEndPx(kind));
      if (rightPx <= leftPx) return null;
      return Positioned(
        key: ValueKey(key),
        left: leftPx,
        top: top,
        width: rightPx - leftPx,
        height: height,
        child: TimelineRowPlaceholder(
          icon: icon,
          label: label,
          empty: empty,
          showLabel: leftPx <= 0,
        ),
      );
    }

    return [
      for (final r in rows)
        ?row(
          'placeholder-${r.kind.name}',
          r.kind,
          layout.rowTop(r.kind),
          layout.rowHeight(r.kind),
          r.icon,
          r.addLabel,
          switch (r.kind) {
            TimelineRowKind.audio => project.audios.isEmpty,
            TimelineRowKind.text => layout.textLaneCount == 0,
            TimelineRowKind.image => layout.imageLaneCount == 0,
          },
        ),
    ];
  }

  /// The text and picture rows: one chip per overlay in its lane of its own
  /// row; the held one follows the finger.
  List<Widget> _chips() {
    final overlays = layout.project.overlays;
    return [
      for (var i = 0; i < overlays.length; i++)
        // Only the chips in the window, like clips and audios; the held one
        // always stays so the gesture keeps its widget.
        if (layout.overlayHasRow(i) &&
            !hiddenIds.contains(overlays[i].id) &&
            (overlays[i].id == moving.pieceId ||
                followerStartUs(overlays[i].id) != null ||
                TimelineHitTest.overlayInWindow(layout, i, fromPx, toPx)))
          _chip(i, layout.overlayRowTop(i), layout.overlayLanes[i]),
    ];
  }

  /// The held overlay, shrunk under the finger.
  Widget _held(int index, double rowTop, int lane) {
    final span = layout.overlaySpan(index);
    final pxPerUs = layout.pxPerUs;
    final top = TimelineMetrics.overlayLaneTop(rowTop, lane);
    return HeldPiecePosition(
      key: ValueKey('overlay-${span.overlay.id}'),
      moving: moving,
      leftPx: span.leftPx,
      widthPx: span.widthPx,
      pxPerUs: pxPerUs,
      top: top,
      height: TimelineMetrics.overlayLaneHeight,
      child: OverlayChip(overlay: span.overlay, selected: false),
    );
  }

  Widget _chip(int index, double rowTop, int lane) {
    final span = layout.overlaySpan(index);
    final id = span.overlay.id;
    final held = id == moving.pieceId;
    if (held) return _held(index, rowTop, lane);
    final followUs = followerStartUs(id);
    final leftPx = held
        ? moving.startUs.us * layout.pxPerUs
        : followUs != null
        ? followUs.us * layout.pxPerUs
        : span.leftPx;
    // Past the video's end the overlay is not exported.
    final cutFromPx = layout.totalWidthPx - leftPx;
    return Positioned(
      key: ValueKey('overlay-$id'),
      left: leftPx + TimelineMetrics.clipGapPx,
      top: TimelineMetrics.overlayLaneTop(rowTop, lane),
      width: math.max(0, span.widthPx - 2 * TimelineMetrics.clipGapPx),
      height: TimelineMetrics.overlayLaneHeight,
      child: OverlayChip(
        overlay: span.overlay,
        selected: held || id == selectedId,
        cutFromPx: cutFromPx < span.widthPx ? cutFromPx : null,
        cutBeforePx: leftPx < 0 ? math.min(-leftPx, span.widthPx) : null,
      ),
    );
  }
}
