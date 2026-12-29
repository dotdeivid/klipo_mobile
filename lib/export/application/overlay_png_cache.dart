import '../../core/cache/cache_scope.dart';

/// What an export pass remembers about the PNGs it writes: the layout width
/// of each, and whether stale files of past sessions were already cleaned.
class OverlayPngCache implements ScopedCache {
  /// The PNG cache of [scope].
  static OverlayPngCache of(CacheScope scope) => scope.of(OverlayPngCache.new);

  final _layoutWidths = <String, int>{};
  var _pruned = false;

  /// Width the layout of the PNG at [path] had before any downscale; the
  /// file itself may be smaller. Null when it was not rendered here.
  int? layoutWidthOf(String path) => _layoutWidths[path];

  void rememberLayoutWidth(String path, int width) =>
      _layoutWidths[path] = width;

  /// Whether the caller must clean the folder now: true once per cache.
  bool takePrune() {
    if (_pruned) return false;
    return _pruned = true;
  }

  @override
  void clear() {
    _layoutWidths.clear();
    _pruned = false;
  }
}
