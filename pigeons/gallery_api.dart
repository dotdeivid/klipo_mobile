// Bridge contract of the optional gallery module (lib/features/gallery).
// Regenerate with: dart run pigeon --input pigeons/gallery_api.dart
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/features/gallery/generated/gallery_api.g.dart',
    kotlinOut: 'android/app/src/main/kotlin/com/klipo/klipo_mobile/gallery/GalleryApi.g.kt',
    kotlinOptions: KotlinOptions(
      package: 'com.klipo.klipo_mobile.gallery',
      errorClassName: 'GalleryApiError',
    ),
    dartPackageName: 'klipo_mobile',
  ),
)
/// A device folder (MediaStore bucket) with photos or videos.
class GalleryFolderMessage {
  GalleryFolderMessage({
    required this.id,
    required this.name,
    required this.count,
    required this.coverUri,
  });

  String id;
  String name;
  int count;

  /// content:// URI of the newest item, used as the folder's cover.
  String coverUri;
}

/// A photo or video of a folder.
class GalleryItemMessage {
  GalleryItemMessage({
    required this.uri,
    required this.isVideo,
    required this.durationMs,
  });

  String uri;
  bool isVideo;

  /// 0 for a photo.
  int durationMs;
}

@HostApi()
abstract class GalleryApi {
  /// Every folder with photos or videos, the one with the newest item first.
  @async
  List<GalleryFolderMessage> listFolders();

  /// [limit] items of a folder from [offset], newest first.
  @async
  List<GalleryItemMessage> listItems(String folderId, int offset, int limit);

  /// JPEG bytes of the thumbnail of [uri], about [sizePx] wide; null when it
  /// cannot be made.
  @async
  Uint8List? thumbnail(String uri, int sizePx);
}
