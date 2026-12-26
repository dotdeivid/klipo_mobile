import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'generated/voiceover_api.g.dart';

/// Whether the app may record from the microphone.
enum MicPermission { granted, denied, permanentlyDenied }

/// A finished recording: a file:// .m4a of [durationUs].
class VoiceTake {
  const VoiceTake({required this.uri, required this.durationUs});

  final String uri;
  final int durationUs;
}

/// The microphone permission.
abstract interface class MicPermissionPort {
  /// What the app may do now, without asking.
  Future<MicPermission> status();

  /// Shows the system dialog; once Android stops showing it, returns
  /// [MicPermission.permanentlyDenied] right away.
  Future<MicPermission> request();

  Future<void> openSettings();
}

/// Records the microphone to a private file.
abstract interface class VoiceRecorderPort {
  /// Completes once the microphone is capturing.
  Future<void> start();

  /// Stops and returns the saved file. Throws if nothing was captured.
  Future<VoiceTake> stop();

  /// Stops and deletes the recording in progress, if any.
  Future<void> cancel();

  /// Deletes a take returned by [stop] that was discarded.
  Future<void> deleteTake(String uri);
}

/// Both ports over the Kotlin side.
class NativeVoiceover implements MicPermissionPort, VoiceRecorderPort {
  NativeVoiceover([VoiceoverApi? api]) : _api = api ?? VoiceoverApi();

  final VoiceoverApi _api;

  @override
  Future<MicPermission> status() async => _map(await _api.micStatus());

  @override
  Future<MicPermission> request() async => _map(await _api.micRequest());

  @override
  Future<void> openSettings() => _api.openAppSettings();

  @override
  Future<void> start() => _api.start();

  @override
  Future<VoiceTake> stop() async {
    final take = await _api.stop();
    return VoiceTake(uri: take.uri, durationUs: take.durationUs);
  }

  @override
  Future<void> cancel() => _api.cancel();

  @override
  Future<void> deleteTake(String uri) => _api.deleteTake(uri);

  static MicPermission _map(MicPermissionMessage message) => switch (message) {
    MicPermissionMessage.granted => MicPermission.granted,
    MicPermissionMessage.denied => MicPermission.denied,
    MicPermissionMessage.permanentlyDenied => MicPermission.permanentlyDenied,
  };
}

final nativeVoiceoverProvider = Provider<NativeVoiceover>(
  (ref) => NativeVoiceover(),
);
