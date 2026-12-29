// Optional feature module: Klipo's own media gallery (one flat list of every device folder) instead of Android's system picker, used automatically when the app has media permission.
//
// The core only knows the `MediaPickerOverride` contribution (lib/core/media_picker/).
// To remove this module: delete this folder, pigeons/gallery_api.dart, the Kotlin
// package com.klipo.klipo_mobile.gallery and its entry in lib/main.dart.
// To turn it off without deleting it: --dart-define=KLIPO_DISABLED_FEATURES=gallery.

import 'package:material_ui/material_ui.dart';

import '../../core/features/ui/klipo_feature.dart';
import '../../core/media_picker/media_selector.dart';
import 'gallery_screen.dart';

/// Opens the gallery on top of the app and returns what the user chose.
class GalleryMediaSelector implements MediaSelector {
  @override
  Future<String?> pickOne() async => (await _open(multiple: false)).firstOrNull;

  @override
  Future<List<String>> pickMany() => _open(multiple: true);

  Future<List<String>> _open({required bool multiple}) async {
    final navigator = klipoNavigatorKey.currentState;
    if (navigator == null) return const [];
    final result = await navigator.push<List<String>>(
      MaterialPageRoute(builder: (_) => GalleryScreen(multiple: multiple)),
    );
    return result ?? const [];
  }
}

/// Used whenever the app may read the device's media: with the permission
/// denied the core falls back to the system picker on its own.
final galleryFeature = KlipoFeature(
  id: 'gallery',
  mediaPickers: [
    MediaPickerOverride(
      id: 'gallery',
      enabled: (_) => true,
      create: (ref) => GalleryMediaSelector(),
    ),
  ],
);
