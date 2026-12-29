import 'engine_guard.dart';
import 'engine_ports.dart';
import 'generated/media_api.g.dart';

/// [MediaPickerPort] backed by the native pickers.
class NativeMediaPicker implements MediaPickerPort {
  NativeMediaPicker([VideoPickerApi? api]) : _api = api ?? VideoPickerApi();

  final VideoPickerApi _api;

  @override
  Future<String?> pickMedia() => guardEngine(_api.pickMedia);

  @override
  Future<List<String>> pickManyMedia() => guardEngine(_api.pickManyMedia);

  @override
  Future<List<String>> pickAudios() => guardEngine(_api.pickAudios);

  @override
  Future<void> keepReadAccessOnly(Set<String> uris) =>
      guardEngine(() => _api.keepReadAccessOnly(uris.toList()));
}
