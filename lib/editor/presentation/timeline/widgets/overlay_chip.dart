import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/features/ui/feature_registry.dart';
import '../../../domain/overlay.dart' as domain;
import '../../../application/editor_controller.dart';
import '../timeline_constants.dart';
import 'timeline_overlays.dart';

/// An overlay in the overlay row: a small preview of what it shows and its
/// text, on a colored bar; when [selected], its frame and trim handles. Must
/// be a direct child of a positioned box as wide as the overlay lasts.
/// [cutFromPx] is only set when the video ends inside the chip.
class OverlayChip extends ConsumerWidget {
  const OverlayChip({
    required this.overlay,
    required this.selected,
    this.cutFromPx,
    this.cutBeforePx,
    super.key,
  });

  final domain.Overlay overlay;
  final bool selected;

  /// Where, relative to the chip, the video ends: what lies past it is dimmed
  /// because it is not exported.
  final double? cutFromPx;

  /// How much of the chip lies before the timeline's start, dimmed: it is
  /// cut when dropped there (dragged along with its audio).
  final double? cutBeforePx;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final content = overlay.content;
    final kind = ref.watch(featureRegistryProvider).overlayKinds.of(content);
    final inset = selected
        ? TimelineMetrics.handleWidthPx + TimelineMetrics.handleBadgeGapPx
        : 6.0;
    final label = kind?.labelOf(content) ?? 'No disponible';
    final fill = kind?.buildChipFill(context, content);
    final badge = kind?.buildChipBadge(context, content);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(TimelineMetrics.clipRadiusPx),
            ),
            child: fill != null
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(
                      TimelineMetrics.clipRadiusPx,
                    ),
                    child: fill,
                  )
                : ClipRect(
                    child: Padding(
                      padding: EdgeInsets.only(left: inset, right: 6),
                      child: Row(
                        children: [
                          Icon(
                            kind?.icon ?? Icons.layers_outlined,
                            size: 12,
                            color: scheme.onSecondaryContainer,
                          ),
                          const SizedBox(width: 4),
                          // Loose: a badge follows the label, not the far end
                          // of a long chip.
                          Flexible(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.clip,
                              softWrap: false,
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                          if (badge != null) ...[
                            const SizedBox(width: 6),
                            badge,
                          ],
                        ],
                      ),
                    ),
                  ),
          ),
        ),
        if (cutBeforePx case final cut?)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: cut,
            child: const CutShade(),
          ),
        if (cutFromPx case final cut?)
          Positioned(
            left: math.max(0, cut),
            top: 0,
            bottom: 0,
            right: 0,
            child: const CutShade(),
          ),
        if (selected) ...[
          const Positioned.fill(child: SelectionFrame()),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: TimelineMetrics.handleWidthPx,
            child: TrimHandle(clipId: overlay.id, edge: TrimEdge.start),
          ),
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: TimelineMetrics.handleWidthPx,
            child: TrimHandle(clipId: overlay.id, edge: TrimEdge.end),
          ),
        ],
      ],
    );
  }
}
