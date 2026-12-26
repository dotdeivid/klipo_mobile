/// Color adjustments of a clip: brightness, contrast, saturation and
/// temperature go from -100 to 100 (0 changes nothing), the vignette from 0
/// to 100. Always whole numbers, so equal sliders compare equal and the
/// project file stays tidy.
class ClipAdjust {
  const ClipAdjust({
    this.brightness = 0,
    this.contrast = 0,
    this.saturation = 0,
    this.temperature = 0,
    this.vignette = 0,
  });

  /// No adjustment at all.
  static const neutral = ClipAdjust();

  static const minValue = -100;
  static const maxValue = 100;

  final int brightness;
  final int contrast;
  final int saturation;

  /// Negative is cooler (bluer), positive warmer.
  final int temperature;

  /// How much the corners darken: 0 none, 100 the most.
  final int vignette;

  bool get isNeutral => this == neutral;

  /// The same adjustments with the given values, each clamped to its range.
  ClipAdjust copyWith({
    int? brightness,
    int? contrast,
    int? saturation,
    int? temperature,
    int? vignette,
  }) => ClipAdjust(
    brightness: _signed(brightness ?? this.brightness),
    contrast: _signed(contrast ?? this.contrast),
    saturation: _signed(saturation ?? this.saturation),
    temperature: _signed(temperature ?? this.temperature),
    vignette: (vignette ?? this.vignette).clamp(0, maxValue),
  );

  static int _signed(int value) => value.clamp(minValue, maxValue);

  @override
  bool operator ==(Object other) =>
      other is ClipAdjust &&
      other.brightness == brightness &&
      other.contrast == contrast &&
      other.saturation == saturation &&
      other.temperature == temperature &&
      other.vignette == vignette;

  @override
  int get hashCode =>
      Object.hash(brightness, contrast, saturation, temperature, vignette);

  @override
  String toString() =>
      'ClipAdjust($brightness, $contrast, $saturation, $temperature, '
      '$vignette)';
}
