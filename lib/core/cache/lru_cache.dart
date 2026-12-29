/// A map of at most [limit] entries that drops the least recently used one
/// when it grows, handing it to [onEvict] (to release what it holds).
class LruCache<K, V> {
  LruCache(this.limit, {this.onEvict});

  final int limit;
  final void Function(V value)? onEvict;

  // Insertion order is usage order: the oldest entry is the first one.
  final _entries = <K, V>{};

  int get length => _entries.length;

  /// The value of [key], built by [create] when missing, as the most
  /// recently used. An entry evicted by it is released, so a value must not
  /// be kept past the next call.
  V obtain(K key, V Function() create) {
    final value = _entries.remove(key) ?? create();
    _entries[key] = value;
    while (_entries.length > limit) {
      final oldest = _entries.keys.first;
      onEvict?.call(_entries.remove(oldest) as V);
    }
    return value;
  }

  /// Releases and drops every entry.
  void clear() {
    final values = _entries.values.toList();
    _entries.clear();
    values.forEach(onEvict ?? (_) {});
  }
}
