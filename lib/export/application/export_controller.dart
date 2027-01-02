import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../editor/domain/clip.dart';
import '../../editor/domain/project.dart';
import '../../engine/engine_providers.dart';
import '../domain/export_failure.dart';
import '../domain/export_options.dart';
import '../domain/export_resolution.dart';
import 'export_batch.dart';
import 'export_request_builder.dart';
import 'export_state.dart';
import '../domain/export_events.dart';

export 'export_state.dart';

/// Runs the exports of one batch in a single native session (one output per
/// resolution, one after another) and brings the preview back when the last
/// ends. A thin shell: the rules of the batch live in [ExportBatch]; this
/// holds it, talks to the engine and shows its state.
class ExportController extends Notifier<ExportState> {
  // Batch in progress; null while idle or before it is attached.
  ExportBatch? _batch;

  @override
  ExportState build() {
    final subscription = ref
        .read(exportEngineProvider)
        .exportEvents
        .listen(_onEvent);
    ref.onDispose(subscription.cancel);
    return const ExportIdle();
  }

  ExportRequestBuilder get _builder => ref.read(exportRequestBuilderProvider);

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
    final batch = _batch = ExportBatch.start(
      resolutions,
      ExportRequestBuilder.fileNames(resolutions, now ?? DateTime.now()),
    );
    state = batch.running();
    final ExportRequest request;
    try {
      request = await _builder.build(
        project,
        resolutions,
        batch.fileNames,
        options,
      );
    } on Object catch (error) {
      if (ref.mounted) _fail(error);
      return;
    }
    if (!ref.mounted) return;
    // Cancelled while the request was being built: nothing runs yet.
    if (_batch?.cancelled ?? true) {
      _fail(const EngineFailure(EngineFailureKind.cancelled));
      return;
    }
    await _launch(request);
  }

  /// Hands [request] to the engine; a failure to start ends the batch.
  Future<void> _launch(ExportRequest request) async {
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
      if (!ref.mounted) return;
      // An export started before the app was reopened is still running:
      // show its progress instead of failing.
      if (failure.kind == EngineFailureKind.exportBusy &&
          await attachToRunning()) {
        return;
      }
      if (ref.mounted) _fail(failure);
    } on Object catch (error) {
      // Anything else (a message that does not map) still ends the batch.
      if (ref.mounted) _fail(error);
    }
  }

  /// Saves only [audio] (its trim, volume, fades and speed) as an .m4a in
  /// Music. Returns once it is launched; follow [state].
  Future<void> startAudio(AudioClip audio, {DateTime? now}) async {
    if (state is ExportRunning) return;
    final fileName = ExportRequestBuilder.audioFileName(now ?? DateTime.now());
    final batch = _batch = ExportBatch.start(
      const [ExportResolution.original],
      [fileName],
      audioOnly: true,
    );
    state = batch.running();
    final ExportRequest request;
    try {
      request = _builder.buildAudio(audio, fileName);
    } on Object catch (error) {
      _fail(error);
      return;
    }
    await _launch(request);
  }

  /// Shows the export already running in the background (e.g. after the
  /// activity was recreated). Returns whether there is one.
  Future<bool> attachToRunning() async {
    if (state is ExportRunning) return true;
    final ExportStatus? status;
    try {
      status = await ref.read(exportEngineProvider).exportStatus();
    } on Object catch (error) {
      developer.log('Cannot query the running export', error: error);
      return false;
    }
    if (!ref.mounted) return false;
    if (status == null || status.resolutions.isEmpty) return false;
    final (:batch, :percent) = ExportBatch.fromStatus(status);
    _batch = batch;
    state = batch.running(percent);
    return true;
  }

  /// Cancels the running export and skips the rest of the batch.
  Future<void> cancel() {
    _batch = _batch?.cancelRequested();
    return ref.read(exportEngineProvider).cancelExport();
  }

  /// Back to idle once the result has been shown.
  void dismiss() {
    if (state is! ExportRunning) state = const ExportIdle();
  }

  void _onEvent(ExportEvent event) {
    final batch = _batch;
    if (batch == null || state is! ExportRunning) return;
    switch (event) {
      case ExportProgress(:final percent):
        state = batch.running(percent);
      case ExportCompleted(:final warnings):
        _apply(batch.onCompleted(warnings));
      case ExportFailed(:final failure):
        _apply(batch.onFailed(failure));
      case ExportBatchFinished(:final outcomes):
        _apply(batch.onBatchFinished(outcomes));
    }
  }

  void _apply(ExportStep step) {
    _batch = step.batch;
    state = step.state;
  }

  /// Ends the batch with [error], an engine failure or anything else the
  /// request building threw (wrapped as an export failure).
  void _fail(Object error) {
    final audioOnly = _batch?.audioOnly ?? false;
    _batch = null;
    state = ExportError(
      error is EngineFailure
          ? error
          : EngineFailure(EngineFailureKind.exportFailed, '$error'),
      audioOnly: audioOnly,
    );
  }
}

final exportProvider = NotifierProvider<ExportController, ExportState>(
  ExportController.new,
);
