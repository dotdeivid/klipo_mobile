import '../domain/export_events.dart';
import '../domain/export_failure.dart';
import '../domain/export_resolution.dart';

sealed class ExportState {
  const ExportState();
}

class ExportIdle extends ExportState {
  const ExportIdle();
}

class ExportRunning extends ExportState {
  const ExportRunning(
    this.percent, {
    this.index = 0,
    this.total = 1,
    this.resolution = ExportResolution.original,
    this.audioOnly = false,
  });

  /// Progress of the current export.
  final int percent;

  /// Position of the current export in the batch, from 0.
  final int index;
  final int total;
  final ExportResolution resolution;

  /// The output is a sound file, not a video.
  final bool audioOnly;
}

/// One failed export of a batch.
class ExportFailure {
  const ExportFailure(this.resolution, this.failure);

  final ExportResolution resolution;
  final EngineFailure failure;
}

/// The batch ended with at least one video saved.
class ExportDone extends ExportState {
  const ExportDone(
    this.warnings, {
    this.saved = const [],
    this.failed = const [],
    this.cancelled = false,
    this.audioOnly = false,
  });

  final List<ExportWarning> warnings;

  /// The outputs are sound files, not videos.
  final bool audioOnly;

  /// File names of the videos saved, in export order.
  final List<String> saved;
  final List<ExportFailure> failed;

  /// The user cancelled, so the remaining exports were skipped.
  final bool cancelled;
}

class ExportError extends ExportState {
  const ExportError(this.failure, {this.audioOnly = false});

  final EngineFailure failure;

  /// The export that failed was a sound file, not a video.
  final bool audioOnly;
}
