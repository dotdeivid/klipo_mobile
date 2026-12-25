import '../engine/engine_failure.dart';

export '../engine/engine_failure.dart' show EngineFailure, EngineFailureKind;

/// User-facing message (Spanish) for an engine failure.
String failureMessage(EngineFailure failure) => switch (failure.kind) {
  EngineFailureKind.unsupportedFile => 'Este archivo no es compatible.',
  EngineFailureKind.noAudio =>
    'Este video no tiene audio: se exportará sin sonido.',
  EngineFailureKind.noSpace => 'No hay espacio suficiente en el teléfono.',
  EngineFailureKind.permissionLost =>
    'No se encuentra un archivo del proyecto. Tocá su clip y elegí '
        '"Reemplazar".',
  EngineFailureKind.playbackFailed => 'No se pudo reproducir el video.',
  EngineFailureKind.exportFailed => 'No se pudo exportar el video.',
  EngineFailureKind.exportBusy => 'Ya hay una exportación en curso.',
  EngineFailureKind.cancelled => 'Operación cancelada.',
  EngineFailureKind.unknown => 'Ocurrió un error inesperado.',
};
