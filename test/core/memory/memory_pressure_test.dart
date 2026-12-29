import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/core/memory/memory_pressure.dart';
import 'package:klipo_mobile/editor/application/thumbnail_loader.dart';

import 'package:klipo_mobile/engine/engine_ports.dart';

class _FakeThumbnails implements ThumbnailSource {
  @override
  Future<Uint8List> thumbnail({
    required int requestId,
    required String uri,
    required int timeUs,
    required int minShortEdgePx,
    required bool exact,
  }) async => Uint8List.fromList([1, 2, 3]);

  @override
  Future<void> cancelThumbnail(int requestId) async {}
}

void main() {
  test('memory pressure clears every registered cache and the image cache, '
      'except those unregistered', () async {
    final imageCache = ImageCache();
    final pressure = MemoryPressure(imageCache: imageCache);
    var cleared = 0;
    var unregisteredCleared = 0;
    final loader = ThumbnailLoader(_FakeThumbnails());
    pressure.listen(loader.clear);
    pressure.listen(() => cleared++);
    pressure.listen(() => unregisteredCleared++)();

    const key = 'content://a|0|96|false';
    await loader
        .load(uri: 'content://a', timeUs: 0, minShortEdgePx: 96, exact: false)
        .bytes;
    expect(loader.peek(key), isA<Uint8List>());

    pressure.didHaveMemoryPressure();

    expect(loader.peek(key), isNull);
    expect(loader.nearest('content://a', 0, 96), isNull);
    expect(cleared, 1);
    expect(unregisteredCleared, 0);
    expect(imageCache.currentSize, 0);
  });
}
