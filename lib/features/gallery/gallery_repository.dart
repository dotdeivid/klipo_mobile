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
}

/// [GalleryRepository] over the Kotlin side, with a least-recently-used cache
/// of thumbnails so scrolling back is instant.
class NativeGalleryRepository implements GalleryRepository {
  NativeGalleryRepository({GalleryApi? api, this.cacheSize = 400})
    : _api = api ?? GalleryApi();

  static const thumbnailPx = 384;

  final GalleryApi _api;
  final int cacheSize;
  final _cache = <String, Uint8List?>{};
  final _inFlight = <String, Future<Uint8List?>>{};

  @override
  Future<List<GalleryFolderMessage>> folders() => _api.listFolders();

  @override
  Future<List<GalleryItemMessage>> items(
    String folderId, {
    required int offset,
    required int limit,
  }) => _api.listItems(folderId, offset, limit);

  @override
  Future<Uint8List?> thumbnail(String uri) {
    if (_cache.containsKey(uri)) {
      final hit = _cache.remove(uri);
      _cache[uri] = hit;
      return Future.value(hit);
    }
    return _inFlight[uri] ??= _load(uri);
  }

  Future<Uint8List?> _load(String uri) async {
    try {
      final bytes = await _api.thumbnail(uri, thumbnailPx);
      _cache[uri] = bytes;
      if (_cache.length > cacheSize) _cache.remove(_cache.keys.first);
      return bytes;
    } on Object {
      return null;
    } finally {
      _inFlight.remove(uri);
    }
  }
}
