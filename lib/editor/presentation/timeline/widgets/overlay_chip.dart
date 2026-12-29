import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/features/feature_registry.dart';
import '../../../domain/overlay.dart' as domain;
import '../../../application/editor_controller.dart';
import '../timeline_constants.dart';
import 'repeated_thumbnail.dart';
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
    super.key,
  });

  final domain.Overlay overlay;
  final bool selected;

  /// Where, relative to the chip, the video ends: what lies past it is dimmed
  /// because it is not exported.
  final double? cutFromPx;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final content = overlay.content;
    final kind = ref.watch(featureRegistryProvider).overlayKinds.of(content);
    final inset = selected
        ? TimelineMetrics.handleWidthPx + TimelineMetrics.handleBadgeGapPx
        : 6.0;
    final label = switch (content) {
      domain.TextContent(:final text) => text.replaceAll('\n', ' '),
      _ => kind?.labelOf(content) ?? 'No disponible',
    };
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(TimelineMetrics.clipRadiusPx),
            ),
            child: content is domain.ImageContent
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(
                      TimelineMetrics.clipRadiusPx,
                    ),
                    child: RepeatedThumbnail(
                      uri: content.sourceUri,
                      minShortEdgePx:
                          (TimelineMetrics.overlayLaneHeight *
                                  MediaQuery.devicePixelRatioOf(context))
                              .ceil(),
                    ),
                  )
                : ClipRect(
                    child: Padding(
                      padding: EdgeInsets.only(left: inset, right: 6),
                      child: Row(
                        children: [
                          Icon(
                            content is domain.TextContent
                                ? Icons.title
                                : kind?.icon ?? Icons.layers_outlined,
                            size: 12,
                            color: scheme.onSecondaryContainer,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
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
                        ],
                      ),
                    ),
                  ),
          ),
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
          const Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: TimelineMetrics.handleWidthPx,
            child: TrimHandle(edge: TrimEdge.start),
          ),
          const Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: TimelineMetrics.handleWidthPx,
            child: TrimHandle(edge: TrimEdge.end),
          ),
        ],
      ],
    );
  }
}
