import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../editor/application/editor_controller.dart';
import '../../editor/application/playback_controller.dart';
import '../../editor/domain/clip.dart';
import '../../editor/domain/project_edits.dart';
import '../../editor/presentation/widgets/editor_panel.dart';
import '../../editor/presentation/widgets/live_preview_draft.dart';
import '../../editor/presentation/widgets/sheet_scaffold.dart';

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

class _VolumeSheetState extends ConsumerState<_VolumeSheet>
    with LivePreviewDraft<_VolumeSheet, double> {
  // Read eagerly: the deferred restore after dispose cannot touch `ref`.
  late final PlaybackController _playback;

  @override
  void initState() {
    super.initState();
    _playback = ref.read(playbackProvider.notifier);
  }

  @override
  void preview(double volume) => _playback.previewProject(
    ref.read(editorProvider).project.setVolume(widget.clipId, volume),
  );

  /// Commits the volume through the group that owns [clip].
  void _setVolume(Clip clip, double volume) {
    final editor = ref.read(editorProvider.notifier);
    if (clip is AudioClip) {
      editor.audios.setVolume(clip.id, volume);
    } else {
      editor.clips.setVolume(clip.id, volume);
    }
  }

  @override
  void restore() => _playback.restorePreview();

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(editorProvider.select((s) => s.project));
    final clip = project.findClip(widget.clipId);
    if (clip == null) return const SizedBox.shrink();
    final shown = draft ?? clip.volume;
    final percent = (shown * 100).round();

    return SheetScaffold(
      title: 'Volumen',
      trailing: Text(
        percent == 0 ? 'Silenciado' : '$percent %',
        style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
      ),
      children: [
        Row(
          children: [
            Icon(shown == 0 ? Icons.volume_off : Icons.volume_down),
            Expanded(
              child: Slider(
                value: shown,
                max: maxClipVolume,
                divisions: 40,
                label: '$percent %',
                // Heard while dragging; committed when released.
                onChanged: update,
                onChangeEnd: (value) => commit(() => _setVolume(clip, value)),
              ),
            ),
            const Icon(Icons.volume_up),
          ],
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => _setVolume(clip, 1),
            child: const Text('Restablecer'),
          ),
        ),
      ],
    );
  }
}
