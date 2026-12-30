import 'package:flutter/foundation.dart';

/// Fade length used when a fade is turned on.
const defaultFadeUs = 500000;

/// Length of a zoom when it is turned on.
const defaultZoomUs = 1000000;

/// Length of a speed ramp when it is turned on.
const defaultSpeedRampUs = 1000000;

/// Longest fade offered.
const maxFadeUs = 10 * 1000000;

/// Shortest fade, and the step of the sliders.
const fadeStepUs = 100000;

/// An effect of one end of the clip: a fade, a zoom or a speed ramp, with a length.
class EdgeEffect {
  const EdgeEffect({
    required this.name,
    required this.valueUs,
    required this.maxUs,
    required this.defaultUs,
    required this.hint,
    required this.onChanged,
    required this.onCommit,
    this.speedStop,
    this.onSpeedChanged,
    this.onSpeedCommit,
  });

  final String name;
  final int valueUs;

  /// Longest length; below [fadeStepUs] the effect is not available.
  final int maxUs;
  final int defaultUs;

  /// Why the effect is not available.
  final String hint;
  final ValueChanged<int> onChanged;
  final ValueChanged<int> onCommit;

  /// For a speed effect: the stop of `speedStops` it reaches, with its
  /// callbacks while dragging and when released.
  final int? speedStop;
  final ValueChanged<int>? onSpeedChanged;
  final ValueChanged<int>? onSpeedCommit;

  bool get on => valueUs > 0;
  bool get available => maxUs >= fadeStepUs;
}
