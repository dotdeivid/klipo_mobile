import 'dart:math' as math;

/// The steps of time the timeline is drawn on: the thumbnail grid and the
/// ruler's labels.
abstract final class RulerSteps {
  /// Below this thumbnail step, frames are decoded at the exact time; above
  /// it the nearest key frame is close enough and much faster.
  static const exactFramesBelowUs = 1 << 19;

  /// Thumbnail step: the power of two (in microseconds) closest to
  /// [rawUs], between 2^15 and 2^26.
  static int thumbnailStepUs(double rawUs) {
    final exponent = (math.log(rawUs) / math.ln2).round().clamp(15, 26);
    return 1 << exponent;
  }

  /// Seconds between labels; the first one that leaves enough room is used.
  static const _labelSteps = [1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 1800];

  /// Least room, in px, between two labels.
  static const minLabelSpacingPx = 72.0;

  /// Dots between two labels.
  static const dotsPerLabel = 4;

  /// Seconds between two labels at [pxPerSecond].
  static int labelStepSeconds(double pxPerSecond) => _labelSteps.firstWhere(
    (step) => step * pxPerSecond >= minLabelSpacingPx,
    orElse: () => _labelSteps.last,
  );
}
