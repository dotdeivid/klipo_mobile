import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../editor/application/playback_controller.dart';
import '../../editor/domain/project.dart';
import '../../engine/engine_providers.dart';
import '../../engine/export_warnings.dart';
import '../domain/export_failure.dart';
import '../domain/export_options.dart';
import '../domain/export_resolution.dart';
import 'export_request_builder.dart';
import '../domain/export_events.dart';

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
  });

  /// Progress of the current export.
  final int percent;

  /// Position of the current export in the batch, from 0.
  final int index;
  final int total;
  final ExportResolution resolution;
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
  });

  final List<ExportWarning> warnings;

  /// File names of the videos saved, in export order.
  final List<String> saved;
  final List<ExportFailure> failed;

  /// The user cancelled, so the remaining exports were skipped.
  final bool cancelled;
}

class ExportError extends ExportState {
  const ExportError(this.failure);

  final EngineFailure failure;
}

/// Runs the exports of one batch in a single native session (one output per
/// resolution, one after another) and brings the preview back when the last
/// ends.
class ExportController extends Notifier<ExportState> {
  // Batch in progress. Empty while idle or following an export started
  // before the app was reopened.
  var _queue = const <ExportResolution>[];
  var _fileNames = const <String>[];
  var _index = 0;
  var _cancelled = false;
  final _saved = <String>[];
  final _failed = <ExportFailure>[];
  final _warnings = <ExportWarning>[];

  @override
  ExportState build() {
    final subscription = ref
        .read(exportEngineProvider)
        .exportEvents
        .listen(_onEvent);
    ref.onDispose(subscription.cancel);
    return const ExportIdle();
  }

  ExportRequestBuilder get _builder => ExportRequestBuilder(ref);

  /// Short side of the project's native output, or null when unknown.
  Future<int?> nativeShortSide(Project project) =>
      _builder.nativeShortSide(project);

  /// Estimated bitrate (bps) of the low, recommended and high levels for
  /// exporting [project] at [resolution] and [frameRate]; null when unknown.
  Future<List<int>?> estimateBitrates(
    Project project,
    ExportResolution resolution,
    int frameRate,
  ) => _builder.estimateBitrates(project, resolution, frameRate);

  /// Exports [project] once per entry of [resolutions], in the given order,
  /// in one native session. Returns once it is launched; follow [state].
  Future<void> start(
    Project project, {
    List<ExportResolution> resolutions = const [ExportResolution.original],
    ExportOptions options = const ExportOptions(),
    DateTime? now,
  }) async {
    if (state is ExportRunning || resolutions.isEmpty) return;
    _queue = resolutions;
    _fileNames = ExportRequestBuilder.fileNames(
      resolutions,
      now ?? DateTime.now(),
    );
    _index = 0;
    _cancelled = false;
    _saved.clear();
    _failed.clear();
    _warnings.clear();
    state = ExportRunning(0, total: _queue.length, resolution: _queue.first);
    final ExportRequest request;
    try {
      request = await _builder.build(project, _queue, _fileNames, options);
    } on Object catch (error) {
      _fail(error);
      return;
    }
    try {
      await ref
          .read(exportEngineProvider)
          .startExport(
            request.clips,
            audios: request.audios,
            overlays: request.overlays,
            targets: request.targets,
          );
    } on EngineFailure catch (failure) {
      // An export started before the app was reopened is still running:
      // show its progress instead of failing.
      if (failure.kind == EngineFailureKind.exportBusy &&
          await attachToRunning()) {
        return;
      }
      _fail(failure);
    }
  }

  /// Shows the export already running in the background (e.g. after the
  /// activity was recreated). Returns whether there is one.
  Future<bool> attachToRunning() async {
    if (state is ExportRunning) return true;
    final ExportStatusMessage? status;
    try {
      status = await ref.read(exportEngineProvider).exportStatus();
    } on Object catch (error) {
      developer.log('Cannot query the running export', error: error);
      return false;
    }
    if (status == null || status.targets.isEmpty) return false;
    _queue = [
      for (final target in status.targets)
        ExportResolution.values.firstWhere(
          (r) => (r.shortSide ?? 0) == target.targetShortSide,
          orElse: () => ExportResolution.original,
        ),
    ];
    _fileNames = [for (final target in status.targets) target.fileName];
    _index = status.index.clamp(0, _queue.length - 1);
    _cancelled = false;
    _saved.clear();
    _failed.clear();
    _warnings.clear();
    // The outputs that ended while the app was away, as they really did.
    for (final outcome in status.outcomes) {
      final i = outcome.index;
      if (i < 0 || i >= _queue.length) continue;
      if (outcome.saved) {
        _saved.add(_fileNames[i]);
        for (final warning in exportWarningsOf(outcome.warnings)) {
          if (!_warnings.contains(warning)) _warnings.add(warning);
        }
      } else {
        final failure = EngineFailure(
          EngineFailureKind.fromWire(outcome.errorCode),
          outcome.errorMessage,
        );
        _failed.add(ExportFailure(_queue[i], failure));
        if (failure.kind == EngineFailureKind.cancelled) _cancelled = true;
      }
    }
    // Between two outputs the native index still names the one that ended:
    // the running one is the first without an outcome.
    final ended = {for (final outcome in status.outcomes) outcome.index};
    while (_index < _queue.length - 1 && ended.contains(_index)) {
      _index++;
    }
    state = ExportRunning(
      _index == status.index ? status.percent : 0,
      index: _index,
      total: _queue.length,
      resolution: _queue[_index],
    );
    return true;
  }

  /// Cancels the running export and skips the rest of the batch.
  Future<void> cancel() {
    _cancelled = true;
    return ref.read(exportEngineProvider).cancelExport();
  }

  /// Back to idle once the result has been shown.
  void dismiss() {
    if (state is! ExportRunning) state = const ExportIdle();
  }

  void _onEvent(ExportEvent event) {
    final current = state;
    if (current is! ExportRunning) return;
    switch (event) {
      case ExportProgress(:final percent):
        state = ExportRunning(
          percent,
          index: current.index,
          total: current.total,
          resolution: current.resolution,
        );
      case ExportCompleted(:final warnings):
        if (_queue.isEmpty) {
          _end(ExportDone(warnings));
          return;
        }
        _saved.add(_fileNames[_index]);
        for (final warning in warnings) {
          if (!_warnings.contains(warning)) _warnings.add(warning);
        }
        _finishOne(null);
      case ExportFailed(:final failure):
        if (_queue.isEmpty) {
          _end(ExportError(failure));
          return;
        }
        _finishOne(failure);
    }
  }

  /// Records how the current export ended ([failure] null means saved) and
  /// moves to the next one, which the native session starts by itself, or
  /// ends the batch.
  void _finishOne(EngineFailure? failure) {
    if (failure != null) {
      _failed.add(ExportFailure(_queue[_index], failure));
      if (failure.kind == EngineFailureKind.cancelled) _cancelled = true;
    }
    if (!_cancelled && _index + 1 < _queue.length) {
      _index++;
      state = ExportRunning(
        0,
        index: _index,
        total: _queue.length,
        resolution: _queue[_index],
      );
      return;
    }
    final result = _saved.isEmpty
        ? ExportError(
            _cancelled
                ? const EngineFailure(EngineFailureKind.cancelled)
                : _failed.last.failure,
          )
        : ExportDone(
            List.of(_warnings),
            saved: List.of(_saved),
            failed: [
              for (final f in _failed)
                if (f.failure.kind != EngineFailureKind.cancelled) f,
            ],
            cancelled: _cancelled,
          );
    _reset();
    _end(result);
  }

  /// Ends the batch with [error], an engine failure or anything else the
  /// request building threw (wrapped as an export failure).
  void _fail(Object error) {
    _reset();
    _end(
      ExportError(
        error is EngineFailure
            ? error
            : EngineFailure(EngineFailureKind.exportFailed, '$error'),
      ),
    );
  }

  void _reset() {
    _queue = const [];
    _fileNames = const [];
    _index = 0;
  }

  void _end(ExportState result) {
    state = result;
    if (ref.read(playbackProvider.exists)) {
      ref.read(playbackProvider.notifier).reload();
    }
  }
}

final exportProvider = NotifierProvider<ExportController, ExportState>(
  ExportController.new,
);
