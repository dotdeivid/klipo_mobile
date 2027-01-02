import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/memory/memory_pressure.dart';
import '../../export/domain/export_failure.dart';
import '../../engine/engine_providers.dart';

/// A pending thumbnail. [bytes] completes with null if cancelled or failed.
class ThumbnailRequest {
  ThumbnailRequest._(this.bytes, this._cancel);

  final Future<Uint8List?> bytes;
  final void Function() _cancel;

  void cancel() => _cancel();
}

/// Loads timeline thumbnails from the native engine, which caches them in
/// memory and on disk. Keeps a small cache here too, so tiles rebuilt while
/// scrolling do not cross the platform channel again. Map literals keep
/// insertion order, which makes this an LRU.
class ThumbnailLoader {
  ThumbnailLoader(this._engine);

  static const _maxCached = 300;

  final ThumbnailSource _engine;
  final _cache = <String, Uint8List>{};

  /// Cached keys by source and size, sorted by time, to find a stand-in.
  final _byTime = <String, SplayTreeMap<int, String>>{};

  /// Where each cached key sits in [_byTime], to evict it directly.
  final _placeOf = <String, (String, int)>{};
  int _nextRequestId = 0;

  static String keyOf(String uri, int timeUs, int minShortEdgePx, bool exact) =>
      '$uri|$timeUs|$minShortEdgePx|$exact';

  static String _groupOf(String uri, int minShortEdgePx) =>
      '$uri|$minShortEdgePx';

  /// The cached frame of [uri] closest to [timeUs]: shown while the exact
  /// one loads (e.g. after a zoom), so tiles never appear empty.
  Uint8List? nearest(String uri, int timeUs, int minShortEdgePx) {
    final times = _byTime[_groupOf(uri, minShortEdgePx)];
    if (times == null || times.isEmpty) return null;
    final before = times.lastKeyBefore(timeUs + 1);
    final after = times.firstKeyAfter(timeUs);
    final closest = switch ((before, after)) {
      (final b?, final a?) => timeUs - b <= a - timeUs ? b : a,
      (final b?, null) => b,
      (null, final a?) => a,
      (null, null) => null,
    };
    return closest == null ? null : _cache[times[closest]];
  }

  /// Drops every cached frame (memory pressure); tiles load them again.
  void clear() {
    _cache.clear();
    _byTime.clear();
    _placeOf.clear();
  }

  /// Returns the cached bytes, if any.
  Uint8List? peek(String key) {
    final bytes = _cache.remove(key);
    if (bytes != null) _cache[key] = bytes;
    return bytes;
  }

  ThumbnailRequest load({
    required String uri,
    required int timeUs,
    required int minShortEdgePx,
    required bool exact,
  }) {
    final key = keyOf(uri, timeUs, minShortEdgePx, exact);
    final group = _groupOf(uri, minShortEdgePx);
    final requestId = _nextRequestId++;
    var done = false;
    final bytes = _engine
        .thumbnail(
          requestId: requestId,
          uri: uri,
          timeUs: timeUs,
          minShortEdgePx: minShortEdgePx,
          exact: exact,
        )
        .then<Uint8List?>((bytes) {
          _remember(key, group, timeUs, bytes);
          return bytes;
        })
        .catchError((Object _) => null, test: (e) => e is EngineFailure)
        .whenComplete(() => done = true);
    return ThumbnailRequest._(bytes, () {
      if (!done) _engine.cancelThumbnail(requestId).ignore();
    });
  }

  void _remember(String key, String group, int timeUs, Uint8List bytes) {
    _cache[key] = bytes;
    _byTime.putIfAbsent(group, SplayTreeMap.new)[timeUs] = key;
    _placeOf[key] = (group, timeUs);
    if (_cache.length <= _maxCached) return;
    final oldest = _cache.keys.first;
    _cache.remove(oldest);
    // Only its own slot: a full scan per insert is too much while scrolling.
    final place = _placeOf.remove(oldest);
    if (place == null) return;
    final (oldGroup, oldTimeUs) = place;
    final times = _byTime[oldGroup];
    if (times == null || times[oldTimeUs] != oldest) return;
    times.remove(oldTimeUs);
    if (times.isEmpty) _byTime.remove(oldGroup);
  }
}

final thumbnailLoaderProvider = Provider<ThumbnailLoader>((ref) {
  final loader = ThumbnailLoader(ref.watch(thumbnailSourceProvider));
  ref.onDispose(ref.watch(memoryPressureProvider).listen(loader.clear));
  return loader;
});
