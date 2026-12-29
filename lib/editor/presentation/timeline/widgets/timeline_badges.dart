import 'package:material_ui/material_ui.dart';

import '../../../../core/time/time_format.dart';
import '../../../domain/clip.dart' as domain;
import '../../../../app/klipo_colors.dart';

/// Length of the selected clip, over its top right corner.
class DurationBadge extends StatelessWidget {
  const DurationBadge(this.durationUs, {super.key});

  final int durationUs;

  @override
  Widget build(BuildContext context) =>
      TimelineBadge(child: Text(formatClipDuration(durationUs)));
}

/// The clip's speed when it is not the original one, rounded to one decimal
/// ("1,01×" after a split inside a ramp reads "1×"); below 1× to two.
class SpeedBadge extends StatelessWidget {
  const SpeedBadge(this.speed, {super.key});

  final double speed;

  // Slow motion keeps two decimals so the 0,25× stop is not shown as 0,3×.
  static double _rounded(double speed) =>
      speed < 1 ? (speed * 100).round() / 100 : (speed * 10).round() / 10;

  /// Whether a clip playing at [speed] gets a badge: not when it rounds to 1×.
  static bool shows(double speed) => _rounded(speed) != 1;

  @override
  Widget build(BuildContext context) =>
      TimelineBadge(child: Text(formatSpeed(_rounded(speed))));
}

/// The clip's own volume when it is not the original one.
class VolumeBadge extends StatelessWidget {
  const VolumeBadge(this.clip, {super.key});

  final domain.Clip clip;

  @override
  Widget build(BuildContext context) {
    return TimelineBadge(
      child: clip.volume == 0
          ? const Icon(Icons.volume_off, size: 13, color: Colors.white)
          : Text('${(clip.volume * 100).round()} %'),
    );
  }
}

/// Small white-on-dark label drawn over the thumbnails.
class TimelineBadge extends StatelessWidget {
  const TimelineBadge({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: KlipoColors.of(context).badgeScrim,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          child: DefaultTextStyle(
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
