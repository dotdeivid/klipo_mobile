import 'package:material_ui/material_ui.dart';

import '../timeline_constants.dart';

/// Mutes or restores the sound of every video; sits before the first clip.
class VideoMuteButton extends StatelessWidget {
  const VideoMuteButton({
    required this.muted,
    required this.onPressed,
    super.key,
  });

  final bool muted;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: muted ? 'Activar sonido de los videos' : 'Silenciar videos',
      child: Material(
        color: scheme.surfaceContainerHighest,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onPressed,
          customBorder: const CircleBorder(),
          child: Icon(
            muted ? Icons.volume_off_outlined : Icons.volume_up_outlined,
            size: 20,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// Background of the audio, text and picture rows. It spans the timeline
/// and stays when items are added; while the row is [empty] it shows an
/// icon and [label] at the start and tapping it adds the first item (the
/// timeline handles the tap).
class TimelineRowPlaceholder extends StatelessWidget {
  const TimelineRowPlaceholder({
    required this.icon,
    required this.label,
    required this.empty,
    required this.showLabel,
    super.key,
  });

  final IconData icon;
  final String label;
  final bool empty;

  /// Whether the start of the row is inside this (windowed) box.
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(TimelineMetrics.clipRadiusPx),
        ),
        child: empty && showLabel
            ? Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 18, color: scheme.onSurfaceVariant),
                      const SizedBox(width: 6),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : null,
      ),
    );
  }
}

/// The icon of a row (audio, text, picture) before its start, in line with
/// the videos' mute button; adds an item to that row.
class RowIconButton extends StatelessWidget {
  const RowIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(TimelineMetrics.clipRadiusPx),
    );
    return Tooltip(
      message: tooltip,
      child: Material(
        color: scheme.surfaceContainerHighest,
        shape: shape,
        child: InkWell(
          onTap: onPressed,
          customBorder: shape,
          child: Icon(icon, size: 20, color: scheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

/// Adds videos after the last clip.
class AddButton extends StatelessWidget {
  const AddButton({required this.onPressed, super.key});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: 'Agregar videos',
      child: Material(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(TimelineMetrics.clipRadiusPx),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(TimelineMetrics.clipRadiusPx),
          child: Icon(Icons.add, color: scheme.onSurface),
        ),
      ),
    );
  }
}

/// The small button between two clips; it shows [active] when the junction
/// has something set.
class JunctionButton extends StatelessWidget {
  const JunctionButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.onPressed,
    super.key,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: label,
      child: Material(
        color: active ? scheme.primary : scheme.surfaceContainerHighest,
        elevation: 2,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onPressed,
          customBorder: const CircleBorder(),
          child: Icon(
            icon,
            size: 16,
            color: active ? scheme.onPrimary : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
