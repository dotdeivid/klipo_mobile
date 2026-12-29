import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import 'gallery_repository.dart';
import 'generated/gallery_api.g.dart';

/// Items per page read from the device.
const galleryPageSize = 120;

/// Reads the items of one folder a page at a time and tells its listeners
/// when a page arrives.
class GalleryPagingController extends ChangeNotifier {
  GalleryPagingController(this._repository, this._folderId);

  final GalleryRepository _repository;
  final String _folderId;

  final _items = <GalleryItemMessage>[];
  var _loading = false;
  var _done = false;
  var _disposed = false;

  /// The items read so far.
  List<GalleryItemMessage> get items => _items;

  /// Whether the folder has no more pages (or reading failed).
  bool get done => _done;

  /// Pagination never starts inside build: it waits for the frame to end.
  void loadMoreAfterBuild() {
    if (_loading || _done) return;
    SchedulerBinding.instance.addPostFrameCallback((_) => loadMore());
  }

  Future<void> loadMore() async {
    if (_loading || _done || _disposed) return;
    _loading = true;
    try {
      final page = await _repository.items(
        _folderId,
        offset: _items.length,
        limit: galleryPageSize,
      );
      if (_disposed) return;
      _items.addAll(page);
      _done = page.length < galleryPageSize;
      notifyListeners();
    } on Object {
      if (_disposed) return;
      _done = true;
      notifyListeners();
    } finally {
      _loading = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
