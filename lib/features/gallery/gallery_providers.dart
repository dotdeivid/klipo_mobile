import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/memory/memory_pressure.dart';
import 'gallery_repository.dart';

/// Auto-disposed: the thumbnail cache goes when the gallery closes (the screen
/// watches it while open).
final galleryRepositoryProvider = Provider.autoDispose<GalleryRepository>((
  ref,
) {
  final repository = NativeGalleryRepository();
  ref.onDispose(
    ref.watch(memoryPressureProvider).listen(repository.clearCache),
  );
  return repository;
});
