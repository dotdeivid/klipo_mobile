import 'package:material_ui/material_ui.dart';

import '../../../application/editor_controller.dart';
import '../../../domain/clip.dart' as domain;
import '../thumbnail_tile.dart';
import '../timeline_constants.dart';

/// Playhead, selection frame and handles: the strongest contrast with the
/// background, dark in the light theme and light in the dark one.
Color _ink(BuildContext context) => Theme.of(context).colorScheme.onSurface;

/// Grip and glow drawn on top of [_ink].
Color _inkContrast(BuildContext context) =>
    Theme.of(context).colorScheme.surface
        .withValues(alpha: TimelineMetrics.inkContrastAlpha);

/// The fixed, centered line the strip scrolls under.
class Playhead extends StatelessWidget {
  const Playhead({required this.height, super.key});

  final double height;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: 2,
        height: height,
        decoration: BoxDecoration(
          color: _ink(context),
          borderRadius: BorderRadius.circular(1),
          boxShadow: [BoxShadow(color: _inkContrast(context), blurRadius: 2)],
        ),
      ),
    );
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
    return const IgnorePointer(child: ColoredBox(color: Color(0xA6000000)));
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

/// Drag handle on one edge of the selected clip or audio.
class TrimHandle extends StatelessWidget {
  const TrimHandle({required this.edge, super.key});

  final TrimEdge edge;

  @override
  Widget build(BuildContext context) {
    const radius = Radius.circular(TimelineMetrics.clipRadiusPx);
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _ink(context),
          borderRadius: edge == TrimEdge.start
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
    );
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
            ? const [BoxShadow(color: Color(0x66000000), blurRadius: 8)]
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: ThumbnailTile(
          uri: clip.sourceUri,
          timeUs: clip.isImage ? 0 : clip.startUs,
          minShortEdgePx: shortEdgePx,
          exact: false,
        ),
      ),
    );
  }
}
