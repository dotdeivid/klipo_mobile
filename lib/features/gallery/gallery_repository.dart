import 'dart:async';
import 'dart:typed_data';

import 'generated/gallery_api.g.dart';

/// Reads the device's folders, items and thumbnails.
abstract interface class GalleryRepository {
  Future<List<GalleryFolderMessage>> folders();

  Future<List<GalleryItemMessage>> items(
    String folderId, {
    required int offset,
    required int limit,
  });

  /// JPEG bytes, or null when the thumbnail cannot be made.
  Future<Uint8List?> thumbnail(String uri);

  /// The tile of [uri] left the screen: a request still waiting its turn is
  /// dropped (its future completes with null).
  void cancelThumbnail(String uri);
}

/// [GalleryRepository] over the Kotlin side. Thumbnail requests run a few at a
/// time, the newest first (what is on screen now), and the results sit in a
/// least-recently-used cache bounded by bytes so scrolling back is instant.
class NativeGalleryRepository implements GalleryRepository {
  NativeGalleryRepository({
    GalleryApi? api,
    this.cacheBytes = 12 * 1024 * 1024,
    this.maxConcurrent = 4,
  }) : _api = api ?? GalleryApi();

  static const thumbnailPx = 384;

  final GalleryApi _api;
  final int cacheBytes;
  final int maxConcurrent;
  final _cache = <String, Uint8List?>{};
  var _cachedBytes = 0;
  final _inFlight = <String, Future<Uint8List?>>{};
  final _waiting = <String, Completer<Uint8List?>>{};
  var _running = 0;

  @override
  Future<List<GalleryFolderMessage>> folders() => _api.listFolders();

  @override
  Future<List<GalleryItemMessage>> items(
    String folderId, {
    required int offset,
    required int limit,
  }) => _api.listItems(folderId, offset, limit);

  /// Drops the cached thumbnails (memory pressure); pending requests go on.
  void clearCache() {
    _cache.clear();
    _cachedBytes = 0;
  }

  @override
  Future<Uint8List?> thumbnail(String uri) {
    if (_cache.containsKey(uri)) {
      final hit = _cache.remove(uri);
      _cache[uri] = hit;
      return Future.value(hit);
    }
    final pending = _inFlight[uri];
    if (pending != null) return pending;
    final completer = Completer<Uint8List?>();
    _waiting[uri] = completer;
    _pump();
    return _inFlight[uri] = completer.future;
  }

  @override
  void cancelThumbnail(String uri) {
    final completer = _waiting.remove(uri);
    if (completer == null) return;
    _inFlight.remove(uri);
    completer.complete(null);
  }

  void _pump() {
    while (_running < maxConcurrent && _waiting.isNotEmpty) {
      // Newest request first: it is the tile the user is looking at.
      final uri = _waiting.keys.last;
      final completer = _waiting.remove(uri)!;
      _running++;
      _load(uri).then(completer.complete).whenComplete(() {
        _running--;
        _inFlight.remove(uri);
        _pump();
      });
    }
  }

  Future<Uint8List?> _load(String uri) async {
    try {
      final bytes = await _api.thumbnail(uri, thumbnailPx);
      // A miss may pass (a file still being written): asked again next time.
      if (bytes == null) return null;
      _cache[uri] = bytes;
      _cachedBytes += bytes.length;
      while (_cachedBytes > cacheBytes && _cache.length > 1) {
        final evicted = _cache.remove(_cache.keys.first);
        _cachedBytes -= evicted?.length ?? 0;
      }
      return bytes;
    } on Object {
      return null;
    }
  }
}
