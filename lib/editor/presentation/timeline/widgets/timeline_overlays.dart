import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/clip.dart';
import '../../../../core/time/time_format.dart';
import '../../../application/playback_controller.dart';
import '../../../domain/project_edits.dart';

import '../../../application/editor_controller.dart';
import '../../../domain/clip.dart' as domain;
import '../thumbnail_tile.dart';
import '../timeline_constants.dart';
import '../../../../app/klipo_colors.dart';

/// Playhead, selection frame and handles: the strongest contrast with the
/// background, dark in the light theme and light in the dark one.
Color _ink(BuildContext context) => Theme.of(context).colorScheme.onSurface;

/// Grip and glow drawn on top of [_ink].
Color _inkContrast(BuildContext context) =>
    Theme.of(context).colorScheme.surface
        .withValues(alpha: TimelineMetrics.inkContrastAlpha);

/// Step of the keyboard-free (screen reader) nudges of the playhead.
const _playheadStep = TimelineUs(Duration.microsecondsPerSecond);

/// Step of the nudges of a trim handle.
const _trimStepUs = 100000;

/// The fixed, centered line the strip scrolls under. For a screen reader it
/// is a slider over the timeline: increasing or decreasing it seeks.
class Playhead extends ConsumerWidget {
  const Playhead({required this.height, super.key});

  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Once a second is enough for a label.
    final seconds = ref.watch(
      playbackPositionProvider.select(
        (position) => position.us ~/ Duration.microsecondsPerSecond,
      ),
    );
    return Semantics(
      label: 'Cursor de reproducción',
      value: formatTimecode(seconds * Duration.microsecondsPerSecond),
      increasedValue: formatTimecode(
        (seconds + 1) * Duration.microsecondsPerSecond,
      ),
      decreasedValue: formatTimecode(
        math.max(0, seconds - 1) * Duration.microsecondsPerSecond,
      ),
      onIncrease: () => _seek(ref, _playheadStep),
      onDecrease: () => _seek(ref, -_playheadStep),
      child: IgnorePointer(
        child: Container(
          width: 2,
          height: height,
          decoration: BoxDecoration(
            color: _ink(context),
            borderRadius: BorderRadius.circular(1),
            boxShadow: [BoxShadow(color: _inkContrast(context), blurRadius: 2)],
          ),
        ),
      ),
    );
  }

  void _seek(WidgetRef ref, TimelineUs delta) {
    final playback = ref.read(playbackProvider.notifier);
    final endUs = ref.read(editorProvider).project.timelineEndUs;
    final positionUs = (ref.read(playbackPositionProvider) + delta).clamp(
      TimelineUs.zero,
      endUs,
    );
    playback
      ..beginScrub()
      ..scrubTo(positionUs)
      ..endScrub();
  }
}

/// Fades the part of an audio that passes the video's end.
class CutShade extends StatelessWidget {
  const CutShade({super.key});

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    return IgnorePointer(
      child: ClipRRect(
        borderRadius: const BorderRadius.horizontal(
          right: Radius.circular(TimelineMetrics.clipRadiusPx),
        ),
        child: ColoredBox(
          color: surface.withValues(alpha: TimelineMetrics.cutShadeAlpha),
        ),
      ),
    );
  }
}

/// Darkens media that the current drag is trimming away.
class TrimmedShade extends StatelessWidget {
  const TrimmedShade({super.key});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ColoredBox(color: KlipoColors.of(context).dimScrim),
    );
  }
}

/// Outline around the selected clip or audio.
class SelectionFrame extends StatelessWidget {
  const SelectionFrame({super.key});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: _ink(context), width: 2),
          borderRadius: BorderRadius.circular(TimelineMetrics.clipRadiusPx),
        ),
      ),
    );
  }
}

/// Drag handle on one edge of the selected clip, audio or overlay [clipId].
/// For a screen reader it is a slider: increasing or decreasing it moves the
/// edge, like a drag would.
class TrimHandle extends ConsumerWidget {
  const TrimHandle({required this.clipId, required this.edge, super.key});

  final String clipId;
  final TrimEdge edge;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const radius = Radius.circular(TimelineMetrics.clipRadiusPx);
    final start = edge == TrimEdge.start;
    return Semantics(
      label: start ? 'Recortar inicio' : 'Recortar final',
      onIncrease: () => _nudge(ref, _trimStepUs),
      onDecrease: () => _nudge(ref, -_trimStepUs),
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: _ink(context),
            borderRadius: start
                ? const BorderRadius.horizontal(left: radius)
                : const BorderRadius.horizontal(right: radius),
          ),
          child: Center(
            child: Container(
              width: 2,
              height: 18,
              decoration: BoxDecoration(
                color: _inkContrast(context),
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Moves the edge by [deltaUs] as one trim step.
  void _nudge(WidgetRef ref, int deltaUs) {
    final editor = ref.read(editorProvider.notifier);
    final project = ref.read(editorProvider).project;
    final overlay = project.findOverlay(clipId);
    final clip = project.findClip(clipId);
    if (overlay == null && clip == null) return;
    editor.trims.beginTrim(clipId, edge);
    // Overlays trim on the timeline clock, clips and audios on the source's.
    if (overlay != null) {
      final current = edge == TrimEdge.start ? overlay.startUs : overlay.endUs;
      editor.trims.updateOverlayTrim(current + TimelineUs(deltaUs));
    } else {
      final current = edge == TrimEdge.start ? clip!.startUs : clip!.endUs;
      editor.trims.updateTrim(current + SourceUs(deltaUs));
    }
    editor.trims.endTrim();
  }
}

/// A clip shrunk to a square while reordering: its first frame, raised and
/// outlined when it is the [held] one.
class ReorderSquare extends StatelessWidget {
  const ReorderSquare({
    required this.clip,
    required this.shortEdgePx,
    this.held = false,
    super.key,
  });

  final domain.Clip clip;
  final int shortEdgePx;
  final bool held;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const radius = TimelineMetrics.clipRadiusPx;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: held ? Border.all(color: colors.primary, width: 2) : null,
        boxShadow: held
            ? [
                BoxShadow(
                  color: KlipoColors.of(context).dragShadow,
                  blurRadius: 8,
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: ThumbnailTile(
          uri: clip.sourceUri,
          timeUs: isStillImage(clip) ? 0 : clip.startUs.us,
          minShortEdgePx: shortEdgePx,
          exact: false,
        ),
      ),
    );
  }
}
