import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../engine/generated/engine_api.g.dart';
import '../../settings/application/theme_mode_controller.dart';

/// How much of the device's photos and videos the app may read.
enum MediaAccess { full, partial, denied }

/// The permission to read photos and videos.
abstract interface class MediaAccessPort {
  /// What the app may read now, without asking.
  Future<MediaAccess> status();

  /// Shows the system dialog and returns the result.
  Future<MediaAccess> request();
}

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

const _askedKey = 'mediaPermissionAsked';

/// Asks for the media permission once in the life of the app (at its first
/// launch) and never again, whatever picker is in use.
class MediaAccessGate {
  MediaAccessGate(this._port, this._asked, this._markAsked);

  final MediaAccessPort _port;
  final Future<bool> Function() _asked;
  final Future<void> Function() _markAsked;

  /// Shows the permission dialog unless it was shown before. Never throws.
  Future<void> askOnce() async {
    try {
      if (await _asked() || await _port.status() == MediaAccess.full) return;
      await _markAsked();
      await _port.request();
    } on Object {
      // No permission support (e.g. tests): the system picker still works.
    }
  }

  Future<MediaAccess> current() async {
    try {
      return await _port.status();
    } on Object {
      return MediaAccess.denied;
    }
  }
}

final mediaAccessPortProvider = Provider<MediaAccessPort>(
  (ref) => NativeMediaAccess(),
);

final mediaAccessGateProvider = Provider<MediaAccessGate>((ref) {
  final store = ref.watch(settingsStoreProvider);
  return MediaAccessGate(
    ref.watch(mediaAccessPortProvider),
    () => store.readFlag(_askedKey),
    () => store.writeFlag(_askedKey, true),
  );
});
