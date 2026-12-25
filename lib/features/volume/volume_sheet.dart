import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../editor/application/editor_controller.dart';
import '../../editor/application/playback_controller.dart';
import '../../editor/domain/clip.dart';
import '../../editor/domain/project_edits.dart';
import '../../editor/presentation/widgets/editor_panel.dart';

/// Lets the user set the volume of clip or audio [clipId], from 0 (silent) to 200 %.
Future<void> showVolumeSheet(
  BuildContext context,
  WidgetRef ref,
  String clipId,
) {
  return showEditorPanel<void>(
    context,
    builder: (context) => _VolumeSheet(clipId: clipId),
  );
}

class _VolumeSheet extends ConsumerStatefulWidget {
  const _VolumeSheet({required this.clipId});

  final String clipId;

  @override
  ConsumerState<_VolumeSheet> createState() => _VolumeSheetState();
}

class _VolumeSheetState extends ConsumerState<_VolumeSheet> {
  /// Shown while dragging; committed when the finger lifts.
  double? _dragging;

  late final PlaybackController _playback = ref.read(playbackProvider.notifier);

  @override
  void dispose() {
    // Unmounted mid-drag (swipe-dismiss, rotation): the preview was never
    // committed, so go back to the volume the project has.
    if (_dragging != null) _playback.restoreVolume();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(editorProvider.select((s) => s.project));
    final clip = project.findClip(widget.clipId);
    if (clip == null) return const SizedBox.shrink();
    final shown = _dragging ?? clip.volume;
    final percent = (shown * 100).round();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Volumen', style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                Text(
                  percent == 0 ? 'Silenciado' : '$percent %',
                  style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            Row(
              children: [
                Icon(shown == 0 ? Icons.volume_off : Icons.volume_down),
                Expanded(
                  child: Slider(
                    value: shown,
                    max: maxClipVolume,
                    divisions: 40,
                    label: '$percent %',
                    onChanged: (value) {
                      setState(() => _dragging = value);
                      // Heard while dragging; committed when released.
                      ref
                          .read(playbackProvider.notifier)
                          .previewVolume(widget.clipId, value);
                    },
                    onChangeEnd: (value) {
                      ref
                          .read(editorProvider.notifier)
                          .setVolume(widget.clipId, value);
                      setState(() => _dragging = null);
                    },
                  ),
                ),
                const Icon(Icons.volume_up),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => ref
                    .read(editorProvider.notifier)
                    .setVolume(widget.clipId, 1),
                child: const Text('Restablecer'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
