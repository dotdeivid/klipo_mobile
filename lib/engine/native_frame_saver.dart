import 'engine_guard.dart';
import 'engine_ports.dart';
import 'generated/media_api.g.dart';

/// [FrameSaver] backed by the native engine.
class NativeFrameSaver implements FrameSaver {
  NativeFrameSaver([FrameStoreApi? api]) : _api = api ?? FrameStoreApi();

  final FrameStoreApi _api;

  @override
  Future<String> extractFrame(String uri, int sourceUs) =>
      guardEngine(() => _api.extractFrame(uri, sourceUs));
}
