import 'engine_guard.dart';
import 'engine_ports.dart';
import 'generated/media_api.g.dart';

/// [ProjectStorage] backed by the app's private native storage.
class NativeProjectStorage implements ProjectStorage {
  NativeProjectStorage([ProjectStorageApi? storage, FrameStoreApi? frames])
    : _storage = storage ?? ProjectStorageApi(),
      _frames = frames ?? FrameStoreApi();

  final ProjectStorageApi _storage;
  final FrameStoreApi _frames;

  @override
  Future<String> projectsDirectory() => guardEngine(_storage.projectsDirectory);

  @override
  Future<void> deleteUnusedFrames(Set<String> usedUris) =>
      guardEngine(() => _frames.deleteUnusedFrames(usedUris.toList()));
}
