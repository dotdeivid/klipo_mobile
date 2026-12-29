import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../engine/engine_providers.dart';
import '../features/ui/feature_registry.dart';
import 'media_access.dart';
import 'media_selector.dart';

/// The default selector: Android's system picker.
class SystemMediaSelector implements MediaSelector {
  SystemMediaSelector(this._picker);

  final MediaPickerPort _picker;

  @override
  Future<String?> pickOne() => _picker.pickMedia();

  @override
  Future<List<String>> pickMany() => _picker.pickManyMedia();
}

/// Uses [custom] when there is one and the app may read the device's media;
/// the system picker otherwise.
class SwitchingMediaSelector implements MediaSelector {
  SwitchingMediaSelector({
    required this.system,
    required this.custom,
    required this.access,
  });

  final MediaSelector system;
  final MediaSelector? custom;
  final MediaAccessGate access;

  Future<MediaSelector> _current() async {
    final selector = custom;
    if (selector == null) return system;
    return await access.current() == MediaAccess.denied ? system : selector;
  }

  @override
  Future<String?> pickOne() async => (await _current()).pickOne();

  @override
  Future<List<String>> pickMany() async => (await _current()).pickMany();
}

final mediaSelectorProvider = Provider<MediaSelector>((ref) {
  final registered = ref.watch(featureRegistryProvider).mediaPickerOverride;
  final active = registered != null && registered.enabled(ref);
  return SwitchingMediaSelector(
    system: SystemMediaSelector(ref.watch(mediaPickerProvider)),
    custom: active ? registered.create(ref) : null,
    access: ref.watch(mediaAccessGateProvider),
  );
});
