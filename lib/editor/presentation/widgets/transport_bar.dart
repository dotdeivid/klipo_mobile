import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/time_format.dart';
import '../../application/editor_controller.dart';
import '../../application/playback_controller.dart';
import '../../application/reorder_controller.dart';
import 'fullscreen_preview.dart';

/// Play/pause button, current/total time and undo/redo.
class TransportBar extends StatelessWidget {
  const TransportBar({super.key});

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          _FullscreenButton(),
          _PlayPauseButton(),
          SizedBox(width: 8),
          _TimeLabel(),
          Spacer(),
          _UndoRedo(),
        ],
      ),
    );
  }
}

class _FullscreenButton extends StatelessWidget {
  const _FullscreenButton();

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Pantalla completa',
      onPressed: () => openFullscreenPreview(context),
      icon: const Icon(Icons.fullscreen_rounded),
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
      // Past the video's end (over a longer audio) nothing plays: the
      // position shown stops at the end.
      '${formatTimecode(math.min(positionUs, durationUs))} / '
      '${formatTimecode(durationUs)}',
      style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
    );
  }
}

class _UndoRedo extends ConsumerWidget {
  const _UndoRedo();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final editor = ref.read(editorProvider.notifier);
    final reordering = ref.watch(reorderingProvider);
    final canUndo =
        !reordering && ref.watch(editorProvider.select((s) => s.canUndo));
    final canRedo =
        !reordering && ref.watch(editorProvider.select((s) => s.canRedo));
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Deshacer',
          onPressed: canUndo ? editor.undo : null,
          icon: const Icon(Icons.undo),
        ),
        IconButton(
          tooltip: 'Rehacer',
          onPressed: canRedo ? editor.redo : null,
          icon: const Icon(Icons.redo),
        ),
      ],
    );
  }
}
