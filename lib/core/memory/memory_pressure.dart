import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Tells whoever listens that the OS is short on memory (Android's
/// onTrimMemory), so in-RAM caches drop what they can rebuild; Flutter's own
/// decoded images go too. Disk caches are not touched. One shared
/// [WidgetsBindingObserver] serves every cache.
class MemoryPressure with WidgetsBindingObserver {
  MemoryPressure({this.imageCache});

  /// Flutter's decoded images; the binding's one when null.
  final ImageCache? imageCache;

  final _listeners = <VoidCallback>{};

  /// Calls [onPressure] on memory pressure; returns how to stop.
  VoidCallback listen(VoidCallback onPressure) {
    _listeners.add(onPressure);
    return () => _listeners.remove(onPressure);
  }

  @override
  void didHaveMemoryPressure() {
    for (final listener in [..._listeners]) {
      listener();
    }
    final images = imageCache ?? PaintingBinding.instance.imageCache;
    images.clear();
    images.clearLiveImages();
  }
}

/// App-wide: read once at startup (see KlipoApp) so the observer is
/// registered before any cache listens.
final memoryPressureProvider = Provider<MemoryPressure>((ref) {
  final pressure = MemoryPressure();
  WidgetsBinding.instance.addObserver(pressure);
  ref.onDispose(() => WidgetsBinding.instance.removeObserver(pressure));
  return pressure;
});
