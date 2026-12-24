import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/time_format.dart';
import '../../application/editor_controller.dart';
import '../../application/playback_controller.dart';

/// Play/pause button and current/total time.
class TransportBar extends StatelessWidget {
  const TransportBar({super.key});

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [_PlayPauseButton(), SizedBox(width: 8), _TimeLabel()],
      ),
    );
  }
}

class _PlayPauseButton extends ConsumerWidget {
  const _PlayPauseButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isPlaying = ref.watch(playbackProvider.select((s) => s.isPlaying));
    return IconButton(
      iconSize: 32,
      tooltip: isPlaying ? 'Pausa' : 'Reproducir',
      onPressed: () => ref.read(playbackProvider.notifier).togglePlay(),
      icon: Icon(isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
    );
  }
}

class _TimeLabel extends ConsumerWidget {
  const _TimeLabel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final positionUs = ref.watch(playbackPositionProvider);
    final durationUs = ref.watch(
      editorProvider.select((s) => s.project.durationUs),
    );
    return Text(
      '${formatTimecode(positionUs)} / ${formatTimecode(durationUs)}',
      style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
    );
  }
}
