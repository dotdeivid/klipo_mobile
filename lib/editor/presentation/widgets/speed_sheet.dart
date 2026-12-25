import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/time_format.dart';
import '../../application/editor_controller.dart';
import '../../application/playback_controller.dart';
import '../../domain/clip.dart';
import '../../domain/project_edits.dart';
import 'editor_panel.dart';

/// Speeds the slider stops at, from [minClipSpeed] to [maxClipSpeed].
const speedStops = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0, 4.0];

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

class _SpeedSheetState extends ConsumerState<_SpeedSheet> {
  /// Stop shown while dragging; committed when the finger lifts.
  int? _dragging;

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(editorProvider.select((s) => s.project));
    final clipId = widget.clipId;
    final speed = clipId == null
        ? project.commonSpeed ?? 1
        : project.findClip(clipId)?.speed ?? 1;
    final stop = _dragging ?? _nearestStop(speed);
    // The start effect's speed governs the body of the clip: specific
    // settings take priority over general ones.
    final overridden = clipId == null
        ? project.clips.any((c) => c.speedRampInUs > 0)
        : (project.findClip(clipId)?.speedRampInUs ?? 0) > 0;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  clipId == null ? 'Velocidad de todos los clips' : 'Velocidad',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const Spacer(),
                Text(
                  formatSpeed(speedStops[stop]),
                  style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            Row(
              children: [
                const Icon(Icons.slow_motion_video),
                Expanded(
                  child: Slider(
                    value: stop.toDouble(),
                    max: (speedStops.length - 1).toDouble(),
                    divisions: speedStops.length - 1,
                    label: formatSpeed(speedStops[stop]),
                    onChanged: (value) =>
                        setState(() => _dragging = value.round()),
                    onChangeEnd: (value) {
                      _commit(speedStops[value.round()]);
                      setState(() => _dragging = null);
                    },
                  ),
                ),
                const Icon(Icons.speed),
              ],
            ),
            if (overridden)
              Text(
                clipId == null
                    ? 'Los clips con efecto de velocidad de inicio lo mantienen'
                    : 'El efecto de velocidad de inicio tiene prioridad sobre esta velocidad',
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
        ),
      ),
    );
  }

  void _commit(double speed) => ref
      .read(editorProvider.notifier)
      .setSpeed(
        widget.clipId,
        speed,
        playheadUs: ref.read(playbackPositionProvider),
      );

  static int _nearestStop(double speed) => nearestSpeedStop(speed);
}

/// Index in [speedStops] of the stop closest to [speed].
int nearestSpeedStop(double speed) {
  var best = 0;
  for (var i = 1; i < speedStops.length; i++) {
    if ((speedStops[i] - speed).abs() < (speedStops[best] - speed).abs()) {
      best = i;
    }
  }
  return best;
}
