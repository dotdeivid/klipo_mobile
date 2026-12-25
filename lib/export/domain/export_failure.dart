/// Kinds of errors reported by the native engine.
enum EngineFailureKind {
  unsupportedFile('unsupported_file'),
  noAudio('no_audio'),
  noSpace('no_space'),
  permissionLost('permission_lost'),
  playbackFailed('playback_failed'),
  exportFailed('export_failed'),
  exportBusy('export_busy'),
  cancelled('cancelled'),
  unknown('unknown');

  const EngineFailureKind(this.wireName);

  /// Code used by the Kotlin side.
  final String wireName;

  static EngineFailureKind fromWire(String code) =>
      values.firstWhere((kind) => kind.wireName == code, orElse: () => unknown);
}

class EngineFailure implements Exception {
  const EngineFailure(this.kind, [this.details]);

  final EngineFailureKind kind;
  final String? details;

  @override
  String toString() => 'EngineFailure(${kind.wireName}: $details)';
}
