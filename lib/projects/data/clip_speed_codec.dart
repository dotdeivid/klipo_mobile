import '../../editor/domain/clip_speed.dart';
import '../../editor/domain/speed_curve.dart';

/// JSON keys of [ClipSpeed], written into the clip's map. Version 4 added
/// the speed, 7 the ramps and the speed effects' transitions (the ramp
/// lengths read as holds since the speed effect only lasts its own seconds;
/// a missing transition is the default one); absent keys read as no speed
/// change.
abstract final class ClipSpeedCodec {
  static Map<String, Object?> encode(ClipSpeed speed) => {
    if (speed.base != 1) 'speed': speed.base,
    if (speed.hasRampIn) ...{
      'speedRampInUs': speed.rampInUs,
      'speedRampInSpeed': speed.rampInSpeed,
      if (speed.rampInFadeUs != _defaultFade(speed.rampInUs))
        'speedRampInFadeUs': speed.rampInFadeUs,
    },
    if (speed.hasRampOut) ...{
      'speedRampOutUs': speed.rampOutUs,
      'speedRampOutSpeed': speed.rampOutSpeed,
      if (speed.rampOutFadeUs != _defaultFade(speed.rampOutUs))
        'speedRampOutFadeUs': speed.rampOutFadeUs,
    },
  };

  static int _defaultFade(int holdUs) => holdUs > 0 ? speedFadeUs : 0;

  static ClipSpeed decode(Map<String, Object?> json) => ClipSpeed(
    base: (json['speed'] as num?)?.toDouble() ?? 1,
    rampInUs: json['speedRampInUs'] as int? ?? 0,
    rampInSpeed: (json['speedRampInSpeed'] as num?)?.toDouble() ?? 1,
    rampInFadeUs: json['speedRampInFadeUs'] as int?,
    rampOutUs: json['speedRampOutUs'] as int? ?? 0,
    rampOutSpeed: (json['speedRampOutSpeed'] as num?)?.toDouble() ?? 1,
    rampOutFadeUs: json['speedRampOutFadeUs'] as int?,
  );
}
