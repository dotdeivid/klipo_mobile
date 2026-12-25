import '../../editor/domain/clip_speed.dart';

/// JSON keys of [ClipSpeed], written into the clip's map. Version 4 added
/// the speed, 7 the ramps and 8 the speed a ramp in starts from; absent keys
/// read as no speed change.
abstract final class ClipSpeedCodec {
  static Map<String, Object?> encode(ClipSpeed speed) => {
    if (speed.base != 1) 'speed': speed.base,
    if (speed.rampInUs > 0) ...{
      'speedRampInUs': speed.rampInUs,
      'speedRampInSpeed': speed.rampInSpeed,
      if (speed.rampInStartSpeed != 1)
        'speedRampInStartSpeed': speed.rampInStartSpeed,
    },
    if (speed.rampOutUs > 0) ...{
      'speedRampOutUs': speed.rampOutUs,
      'speedRampOutSpeed': speed.rampOutSpeed,
    },
  };

  static ClipSpeed decode(Map<String, Object?> json) => ClipSpeed(
    base: (json['speed'] as num?)?.toDouble() ?? 1,
    rampInUs: json['speedRampInUs'] as int? ?? 0,
    rampInSpeed: (json['speedRampInSpeed'] as num?)?.toDouble() ?? 1,
    rampInStartSpeed: (json['speedRampInStartSpeed'] as num?)?.toDouble() ?? 1,
    rampOutUs: json['speedRampOutUs'] as int? ?? 0,
    rampOutSpeed: (json['speedRampOutSpeed'] as num?)?.toDouble() ?? 1,
  );
}
