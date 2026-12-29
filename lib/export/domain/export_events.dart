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

/// How one output of a batch ended, by its position in the batch (from 0).
sealed class ExportOutcome {
  const ExportOutcome(this.index);

  final int index;
}

class ExportSaved extends ExportOutcome {
  const ExportSaved(super.index, this.warnings);

  final List<ExportWarning> warnings;
}

class ExportNotSaved extends ExportOutcome {
  const ExportNotSaved(super.index, this.failure);

  final EngineFailure failure;
}

/// The batch ended and some outputs never ran (they were skipped after a
/// failure or a cancel): the [outcomes] of every output, once. The outputs
/// that ran were also reported by [ExportCompleted] / [ExportFailed].
class ExportBatchFinished extends ExportEvent {
  const ExportBatchFinished(this.outcomes);

  final List<ExportOutcome> outcomes;
}
