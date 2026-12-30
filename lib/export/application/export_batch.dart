import 'package:flutter/foundation.dart';

import '../../engine/engine_models.dart' show ExportStatus;
import '../domain/export_events.dart';
import '../domain/export_failure.dart';
import '../domain/export_resolution.dart';
import 'export_state.dart';

/// What an event did to a batch: the batch that goes on ([batch], null once it
/// ended) and the [state] to show.
typedef ExportStep = ({ExportBatch? batch, ExportState state});

/// The progress of one batch of exports (one output per resolution, run one
/// after another by a single native session), as an immutable value: every
/// event returns the next one. The controller only holds it and shows its
/// state, so the rules live here and run without Riverpod or an engine.
@immutable
class ExportBatch {
  const ExportBatch._({
    required this.resolutions,
    required this.fileNames,
    this.index = 0,
    this.cancelled = false,
    this.saved = const [],
    this.failed = const [],
    this.warnings = const [],
    this.audioOnly = false,
  });

  /// A batch about to run: one output per entry of [resolutions], named by
  /// the same position of [fileNames].
  factory ExportBatch.start(
    List<ExportResolution> resolutions,
    List<String> fileNames, {
    bool audioOnly = false,
  }) => ExportBatch._(
    resolutions: resolutions,
    fileNames: fileNames,
    audioOnly: audioOnly,
  );

  /// The batch a native session already running reports (e.g. after the app
  /// was reopened), with the progress of its current output. The outputs that
  /// ended while the app was away count as they really did.
  static ({ExportBatch batch, int percent}) fromStatus(ExportStatus status) {
    final resolutions = status.resolutions;
    final fileNames = status.fileNames;
    var batch = ExportBatch._(
      resolutions: resolutions,
      fileNames: fileNames,
      index: status.index.clamp(0, resolutions.length - 1),
      audioOnly: status.audioOnly,
    );
    final outcomes = status.outcomes;
    for (final outcome in outcomes) {
      if (outcome.index >= 0 && outcome.index < resolutions.length) {
        batch = batch._recording(outcome);
      }
    }
    // Between two outputs the native index still names the one that ended:
    // the running one is the first without an outcome.
    final ended = {for (final outcome in outcomes) outcome.index};
    var index = batch.index;
    while (index < resolutions.length - 1 && ended.contains(index)) {
      index++;
    }
    final percent = index == status.index ? status.percent : 0;
    return (batch: batch._at(index), percent: percent);
  }

  final List<ExportResolution> resolutions;
  final List<String> fileNames;

  /// The output running now, from 0.
  final int index;

  /// The user cancelled, so the outputs after the current one are skipped.
  final bool cancelled;

  /// File names of the videos saved, in export order.
  final List<String> saved;
  final List<ExportFailure> failed;
  final List<ExportWarning> warnings;

  /// The outputs are sound files, not videos.
  final bool audioOnly;

  int get total => resolutions.length;

  /// The state while the current output is at [percent].
  ExportRunning running([int percent = 0]) => ExportRunning(
    percent,
    index: index,
    total: total,
    resolution: resolutions[index],
    audioOnly: audioOnly,
  );

  /// The batch once the user asked to cancel it.
  ExportBatch cancelRequested() => _copy(cancelled: true);

  /// The current output was saved, with the [warnings] of what it changed.
  ExportStep onCompleted(List<ExportWarning> warnings) =>
      _next(_recording(ExportSaved(index, warnings)));

  /// The current output failed or was cancelled.
  ExportStep onFailed(EngineFailure failure) =>
      _next(_recording(ExportNotSaved(index, failure)));

  /// The native session ended and [outcomes] tell how every output did,
  /// including those that never ran: the ones not seen yet are recorded and
  /// the batch ends.
  ExportStep onBatchFinished(List<ExportOutcome> outcomes) {
    var batch = this;
    for (final outcome in outcomes) {
      if (outcome.index >= index && outcome.index < total) {
        batch = batch._recording(outcome);
      }
    }
    return (batch: null, state: batch._result());
  }

  /// The batch with [outcome] added to what saved, failed or was cancelled.
  ExportBatch _recording(ExportOutcome outcome) {
    switch (outcome) {
      case ExportSaved(:final index, :final warnings):
        return _copy(
          saved: [...saved, fileNames[index]],
          warnings: [
            ...this.warnings,
            for (final warning in warnings)
              if (!this.warnings.contains(warning)) warning,
          ],
        );
      case ExportNotSaved(:final index, :final failure):
        return _copy(
          failed: [...failed, ExportFailure(resolutions[index], failure)],
          cancelled: cancelled || failure.kind == EngineFailureKind.cancelled,
        );
    }
  }

  /// Moves on after the current output ended: the next one, which the native
  /// session starts by itself, or the end of the batch.
  ExportStep _next(ExportBatch batch) {
    if (!batch.cancelled && index + 1 < total) {
      final next = batch._at(index + 1);
      return (batch: next, state: next.running());
    }
    return (batch: null, state: batch._result());
  }

  ExportState _result() {
    if (saved.isEmpty) {
      return ExportError(
        cancelled
            ? const EngineFailure(EngineFailureKind.cancelled)
            : failed.isEmpty
            ? const EngineFailure(EngineFailureKind.exportFailed)
            : failed.last.failure,
        audioOnly: audioOnly,
      );
    }
    return ExportDone(
      warnings,
      saved: saved,
      failed: [
        for (final f in failed)
          if (f.failure.kind != EngineFailureKind.cancelled) f,
      ],
      cancelled: cancelled,
      audioOnly: audioOnly,
    );
  }

  ExportBatch _at(int index) => ExportBatch._(
    resolutions: resolutions,
    fileNames: fileNames,
    index: index,
    cancelled: cancelled,
    saved: saved,
    failed: failed,
    warnings: warnings,
    audioOnly: audioOnly,
  );

  ExportBatch _copy({
    bool? cancelled,
    List<String>? saved,
    List<ExportFailure>? failed,
    List<ExportWarning>? warnings,
  }) => ExportBatch._(
    resolutions: resolutions,
    fileNames: fileNames,
    index: index,
    cancelled: cancelled ?? this.cancelled,
    saved: saved ?? this.saved,
    failed: failed ?? this.failed,
    warnings: warnings ?? this.warnings,
    audioOnly: audioOnly,
  );
}
