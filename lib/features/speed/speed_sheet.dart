import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/time/time_format.dart';
import '../../editor/domain/media_time.dart';
import '../../editor/application/editor_controller.dart';
import '../../editor/application/playback_controller.dart';
import '../../editor/domain/project_edits.dart';
import '../../editor/domain/speed_curve.dart';
import '../../editor/presentation/widgets/editor_panel.dart';
import '../../editor/presentation/widgets/live_preview_draft.dart';
import '../../editor/presentation/widgets/sheet_scaffold.dart';

/// Lets the user set the speed of video clip [clipId], or of every video
/// clip when null.
Future<void> showSpeedSheet(
  BuildContext context,
  WidgetRef ref,
  String? clipId,
) {
  return showEditorPanel<void>(
    context,
    builder: (context) => _SpeedSheet(clipId: clipId),
  );
}

class _SpeedSheet extends ConsumerStatefulWidget {
  const _SpeedSheet({required this.clipId});

  final String? clipId;

  @override
  ConsumerState<_SpeedSheet> createState() => _SpeedSheetState();
}

class _SpeedSheetState extends ConsumerState<_SpeedSheet>
    with LivePreviewDraft<_SpeedSheet, int> {
  /// The playhead when the drag started: the drafts shown while dragging
  /// move the preview, not the frame the speed is anchored to.
  TimelineUs? _playheadUs;

  // Read eagerly: the deferred restore after dispose cannot touch `ref`.
  late final PlaybackController _playback;

  @override
  void initState() {
    super.initState();
    _playback = ref.read(playbackProvider.notifier);
  }

  /// Previews the stop [stop] of [speedStops].
  @override
  void preview(int stop) {
    final project = ref.read(editorProvider).project;
    final clipId = widget.clipId;
    final speed = speedStops[stop];
    _playback.previewProject(
      clipId == null
          ? project.setSpeedOfAll(speed)
          : project.setSpeed(clipId, speed),
    );
  }

  @override
  void restore() => _playback.restorePreview();

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(editorProvider.select((s) => s.project));
    final clipId = widget.clipId;
    final speed = clipId == null
        ? project.commonSpeed ?? 1
        : project.findClip(clipId)?.speed.base ?? 1;
    final stop = draft ?? nearestSpeedStop(speed);
    // The start effect's speed governs only its own seconds: the general
    // speed plays the rest of the clip.
    final overridden = clipId == null
        ? project.clips.any((c) => c.speed.rampInUs > 0)
        : (project.findClip(clipId)?.speed.rampInUs ?? 0) > 0;

    return SheetScaffold(
      title: clipId == null ? 'Velocidad de todos los clips' : 'Velocidad',
      trailing: Text(
        formatSpeed(speedStops[stop]),
        style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
      ),
      children: [
        Row(
          children: [
            const Icon(Icons.slow_motion_video),
            Expanded(
              child: Slider(
                value: stop.toDouble(),
                max: (speedStops.length - 1).toDouble(),
                divisions: speedStops.length - 1,
                label: formatSpeed(speedStops[stop]),
                onChangeStart: (_) =>
                    _playheadUs = ref.read(playbackPositionProvider),
                onChanged: (value) => update(value.round()),
                onChangeEnd: (value) =>
                    commit(() => _commit(speedStops[value.round()])),
              ),
            ),
            const Icon(Icons.speed),
          ],
        ),
        if (overridden)
          Text(
            clipId == null
                ? 'Los clips con efecto de velocidad de inicio lo aplican solo después del efecto'
                : 'El efecto de velocidad de inicio solo dura sus segundos; después se aplica esta velocidad',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => _commit(1),
            child: const Text('Restablecer'),
          ),
        ),
      ],
    );
  }

  void _commit(double speed) {
    final TimelineUs playheadUs =
        _playheadUs ?? ref.read(playbackPositionProvider);
    _playheadUs = null;
    ref
        .read(editorProvider.notifier)
        .clips
        .setSpeed(widget.clipId, speed, playheadUs: playheadUs);
  }
}
