import 'dart:typed_data';

import 'engine_guard.dart';
import 'engine_ports.dart';
import 'generated/media_api.g.dart';

/// [ThumbnailSource] backed by the native engine.
class NativeThumbnailSource implements ThumbnailSource {
  NativeThumbnailSource([ThumbnailApi? api]) : _api = api ?? ThumbnailApi();

  final ThumbnailApi _api;

  @override
  Future<Uint8List> thumbnail({
    required int requestId,
    required String uri,
    required int timeUs,
    required int minShortEdgePx,
    required bool exact,
  }) => guardEngine(
    () => _api.thumbnail(requestId, uri, timeUs, minShortEdgePx, exact),
  );

  @override
  Future<void> cancelThumbnail(int requestId) =>
      guardEngine(() => _api.cancelThumbnail(requestId));
}
