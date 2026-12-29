import 'dart:typed_data';

import 'engine_guard.dart';
import 'engine_ports.dart';
import 'generated/media_api.g.dart';
import 'message_mapper.dart';

/// [MediaProbe] backed by the native engine.
class NativeMediaProbe implements MediaProbe {
  NativeMediaProbe([MediaProbeApi? api]) : _api = api ?? MediaProbeApi();

  final MediaProbeApi _api;

  @override
  Future<MediaInfo> probe(String uri) =>
      guardEngine(() async => mediaInfoOf(await _api.probe(uri)));

  @override
  Future<AudioSourceInfo> probeAudio(String uri) =>
      guardEngine(() async => audioSourceOf(await _api.probeAudio(uri)));

  @override
  Future<Uint8List> audioLevels(String uri, {required int stepUs}) =>
      guardEngine(() => _api.audioLevels(uri, stepUs));
}
