/// A cache that [CacheScope] owns: it must release what it holds when
/// cleared.
abstract interface class ScopedCache {
  void clear();
}

/// The caches of one session (the editor's, or one export pass). Each
/// feature adds its own, by type, without the core knowing them; clearing or
/// disposing the scope clears all of them.
class CacheScope {
  final _caches = <Type, ScopedCache>{};

  /// The cache of type [T], built by [create] on first use.
  T of<T extends ScopedCache>(T Function() create) =>
      _caches.putIfAbsent(T, create) as T;

  /// Releases everything cached; the caches stay usable.
  void clear() {
    for (final cache in _caches.values) {
      cache.clear();
    }
  }

  /// Releases everything and forgets the caches.
  void dispose() {
    clear();
    _caches.clear();
  }
}
