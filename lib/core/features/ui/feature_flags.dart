import 'klipo_feature.dart';

/// Comma-separated feature ids to turn off, set at build time:
/// `--dart-define=KLIPO_DISABLED_FEATURES=speed,effects`.
const _disabledDefine = String.fromEnvironment('KLIPO_DISABLED_FEATURES');

/// The ids listed in [raw] (trimmed, empty entries dropped).
Set<String> parseDisabledFeatures([String raw = _disabledDefine]) => {
  for (final id in raw.split(','))
    if (id.trim().isNotEmpty) id.trim(),
};

/// [features] without the ones whose id is in [disabled].
List<KlipoFeature> enabledFeatures(
  List<KlipoFeature> features, {
  Set<String>? disabled,
}) {
  final off = disabled ?? parseDisabledFeatures();
  return [
    for (final feature in features)
      if (!off.contains(feature.id)) feature,
  ];
}
