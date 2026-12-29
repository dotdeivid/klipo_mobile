import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/features/feature_registry.dart';
import '../../../../core/features/klipo_feature.dart';
import '../../../application/editor_controller.dart';
import '../../../domain/project.dart';
import '../../../domain/project_edits.dart';
import '../../editor_actions.dart';
import '../timeline_constants.dart';
import '../timeline_layout.dart';
import '../widgets/timeline_buttons.dart';

/// The buttons around the strip, placed where it currently is: the mute
/// button and each row's icon before the start, the "+" after the end of the
/// video and of every row, and the feature's button at each junction between
/// two video clips.
class TimelineEdgeButtons extends ConsumerWidget {
  const TimelineEdgeButtons({
    super.key,
    required this.layout,
    required this.rows,
    required this.stripLeftPx,
    required this.viewportWidth,
    required this.videoMuted,
    required this.trimming,
  });

  final TimelineLayout layout;

  /// The rows the enabled features provide, top to bottom.
  final List<TimelineRow> rows;
  final double stripLeftPx;
  final double viewportWidth;
  final bool videoMuted;
  final bool trimming;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Stack(
      children: [
        Positioned(
          left:
              stripLeftPx -
              TimelineMetrics.muteButtonGapPx -
              TimelineMetrics.muteButtonSizePx,
          top:
              TimelineMetrics.stripTop +
              (TimelineMetrics.stripHeight - TimelineMetrics.muteButtonSizePx) /
                  2,
          width: TimelineMetrics.muteButtonSizePx,
          height: TimelineMetrics.muteButtonSizePx,
          child: VideoMuteButton(
            muted: videoMuted,
            onPressed: trimming
                ? null
                : ref.read(editorProvider.notifier).toggleVideoMuted,
          ),
        ),
        Positioned(
          left:
              stripLeftPx + layout.videoEndPx + TimelineMetrics.addButtonGapPx,
          top: TimelineMetrics.stripTop,
          width:
              TimelineMetrics.stripHeight *
              TimelineMetrics.addButtonWidthFactor,
          height: TimelineMetrics.stripHeight,
          child: AddButton(
            onPressed: trimming ? null : () => addVideos(context, ref),
          ),
        ),
        ..._junctionButtons(context, ref),
        // Each row's icon before its start, in line with the mute button.
        for (final r in rows)
          Positioned(
            left:
                stripLeftPx -
                TimelineMetrics.muteButtonGapPx -
                TimelineMetrics.muteButtonSizePx,
            top:
                layout.rowTop(r.kind) +
                (TimelineMetrics.audioHeight -
                        TimelineMetrics.muteButtonSizePx) /
                    2,
            width: TimelineMetrics.muteButtonSizePx,
            height: TimelineMetrics.muteButtonSizePx,
            child: RowIconButton(
              icon: r.icon,
              tooltip: r.addLabel,
              onPressed: trimming ? null : () => r.onAdd(context, ref),
            ),
          ),
        // Like the video "+": one at the end of every row, past its strip.
        for (final r in rows)
          Positioned(
            left:
                stripLeftPx +
                layout.rowEndPx(r.kind) +
                TimelineMetrics.addButtonGapPx,
            top: layout.rowTop(r.kind),
            width:
                TimelineMetrics.stripHeight *
                TimelineMetrics.addButtonWidthFactor,
            height: layout.rowHeight(r.kind),
            child: AddButton(
              onPressed: trimming ? null : () => r.onAdd(context, ref),
            ),
          ),
      ],
    );
  }

  /// The feature's button at each junction between two video clips, centered
  /// on the cut.
  List<Widget> _junctionButtons(BuildContext context, WidgetRef ref) {
    final action = ref.read(featureRegistryProvider).junctionAction;
    final project = layout.project;
    if (action == null || trimming) return const [];
    const size = TimelineMetrics.junctionButtonSizePx;
    return [
      for (var i = 0; i < project.clips.length - 1; i++)
        if (_junctionVisible(project, i))
          Positioned(
            key: ValueKey('junction-${project.clips[i].id}'),
            left:
                stripLeftPx +
                project.clipStartUs(i + 1) * layout.pxPerUs -
                size / 2,
            top:
                TimelineMetrics.stripTop +
                (TimelineMetrics.stripHeight - size) / 2,
            width: size,
            height: size,
            child: JunctionButton(
              icon: (action.isActive?.call(project.clips[i]) ?? false)
                  ? (action.activeIcon ?? action.icon)
                  : action.icon,
              label: action.label,
              active: action.isActive?.call(project.clips[i]) ?? false,
              onPressed: () => action.onPressed(
                context,
                ref,
                project.clips[i],
                project.clips[i + 1],
              ),
            ),
          ),
    ];
  }

  bool _junctionVisible(Project project, int index) {
    final x = stripLeftPx + project.clipStartUs(index + 1) * layout.pxPerUs;
    return x > -TimelineMetrics.junctionButtonSizePx &&
        x < viewportWidth + TimelineMetrics.junctionButtonSizePx;
  }
}
