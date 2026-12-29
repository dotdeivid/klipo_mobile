import '../core/media_picker/media_access.dart';
import 'generated/app_api.g.dart';

/// [MediaAccessPort] backed by the native permission API.
class NativeMediaAccess implements MediaAccessPort {
  NativeMediaAccess([MediaPermissionApi? api])
    : _api = api ?? MediaPermissionApi();

  final MediaPermissionApi _api;

  @override
  Future<MediaAccess> status() async => _map(await _api.status());

  @override
  Future<MediaAccess> request() async => _map(await _api.request());

  static MediaAccess _map(MediaAccessMessage message) => switch (message) {
    MediaAccessMessage.full => MediaAccess.full,
    MediaAccessMessage.partial => MediaAccess.partial,
    MediaAccessMessage.denied => MediaAccess.denied,
  };
}
