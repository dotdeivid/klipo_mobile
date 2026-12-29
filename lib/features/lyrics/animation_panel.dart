import 'package:material_ui/material_ui.dart';

/// An animation offered in the "Animación" panel.
class AnimationOption {
  const AnimationOption({
    required this.id,
    required this.icon,
    required this.label,
    this.needsInternet = false,
  });

  final String id;
  final IconData icon;
  final String label;

  /// Marked with a crossed wifi and disabled while offline.
  final bool needsInternet;
}

/// Square 1x1 tiles, one per animation. While [online] is false, those that
/// need internet show a crossed wifi; tapping one calls [onOffline] instead
/// of choosing it. Pops with the chosen option.
class AnimationPanel extends StatelessWidget {
  const AnimationPanel({
    required this.options,
    required this.online,
    required this.onOffline,
    super.key,
  });

  static const tileSize = 76.0;

  final List<AnimationOption> options;
  final bool online;
  final VoidCallback onOffline;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final option in options)
              _tile(context, scheme, option, option.needsInternet && !online),
          ],
        ),
      ),
    );
  }

  Widget _tile(
    BuildContext context,
    ColorScheme scheme,
    AnimationOption option,
    bool unavailable,
  ) {
    final color = unavailable ? scheme.onSurface.withValues(alpha: 0.38) : null;
    return SizedBox.square(
      dimension: tileSize,
      child: Material(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: unavailable ? onOffline : () => Navigator.pop(context, option),
          child: Stack(
            children: [
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(option.icon, color: color),
                    const SizedBox(height: 4),
                    Text(
                      option.label,
                      style: TextStyle(fontSize: 12, color: color),
                    ),
                  ],
                ),
              ),
              if (option.needsInternet && !online)
                Positioned(
                  top: 4,
                  right: 4,
                  child: Icon(Icons.wifi_off, size: 14, color: scheme.error),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
