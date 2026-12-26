import '../../editor/domain/clip_adjust.dart';

/// JSON key of a clip's color adjustments, written into the clip's map;
/// absent means none. Missing or invalid fields are neutral.
abstract final class ClipAdjustCodec {
  static Map<String, Object?> encode(ClipAdjust adjust) => {
    if (!adjust.isNeutral)
      'adjust': {
        if (adjust.brightness != 0) 'brightness': adjust.brightness,
        if (adjust.contrast != 0) 'contrast': adjust.contrast,
        if (adjust.saturation != 0) 'saturation': adjust.saturation,
        if (adjust.temperature != 0) 'temperature': adjust.temperature,
        if (adjust.vignette != 0) 'vignette': adjust.vignette,
      },
  };

  static ClipAdjust decode(Map<String, Object?> json) {
    final raw = json['adjust'];
    if (raw is! Map) return ClipAdjust.neutral;
    int value(String key) => switch (raw[key]) {
      final num n => n.round(),
      _ => 0,
    };
    return ClipAdjust.neutral.copyWith(
      brightness: value('brightness'),
      contrast: value('contrast'),
      saturation: value('saturation'),
      temperature: value('temperature'),
      vignette: value('vignette'),
    );
  }
}
