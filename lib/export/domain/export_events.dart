import 'export_failure.dart';

/// Something the export had to change to succeed on this device.
sealed class ExportWarning {
  const ExportWarning();
}

class ResolutionReduced extends ExportWarning {
  const ResolutionReduced(this.outputHeight);

  final int outputHeight;
}

class HdrToSdr extends ExportWarning {
  const HdrToSdr();
}

sealed class ExportEvent {
  const ExportEvent();
}

class ExportProgress extends ExportEvent {
  const ExportProgress(this.percent);

  final int percent;
}

class ExportCompleted extends ExportEvent {
  const ExportCompleted(this.uri, this.warnings);

  /// content:// URI of the video saved in the gallery.
  final String uri;
  final List<ExportWarning> warnings;
}

class ExportFailed extends ExportEvent {
  const ExportFailed(this.failure);

  final EngineFailure failure;
}
