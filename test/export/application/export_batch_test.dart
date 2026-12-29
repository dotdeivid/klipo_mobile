import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/engine/engine_ports.dart';
import 'package:klipo_mobile/export/application/export_batch.dart';
import 'package:klipo_mobile/export/application/export_state.dart';
import 'package:klipo_mobile/export/domain/export_events.dart';
import 'package:klipo_mobile/export/domain/export_failure.dart';
import 'package:klipo_mobile/export/domain/export_resolution.dart';

/// The rules of a batch of exports, without a controller or an engine: every
/// event returns the next batch and the state to show.
void main() {
  const failed = EngineFailure(EngineFailureKind.exportFailed);
  const noSpace = EngineFailure(EngineFailureKind.noSpace);
  const cancelled = EngineFailure(EngineFailureKind.cancelled);

  ExportBatch threeOutputs() => ExportBatch.start(
    [ExportResolution.original, ExportResolution.p1080, ExportResolution.p720],
    ['a.mp4', 'b.mp4', 'c.mp4'],
  );

  ExportStatus statusAt(int index, List<ExportOutcome> outcomes) =>
      ExportStatus(
        resolutions: [ExportResolution.p1080, ExportResolution.p720],
        fileNames: ['a', 'b'],
        index: index,
        percent: 30,
        outcomes: outcomes,
      );

  ExportOutcome outcome(int index, {required bool saved}) =>
      saved ? ExportSaved(index, const []) : ExportNotSaved(index, noSpace);

  final cases = <String, void Function()>{
    'moves to the next output after each one and ends with the saved ones': () {
      var step = threeOutputs().onCompleted(const [HdrToSdr()]);
      var running = step.state as ExportRunning;
      expect((running.index, running.resolution), (1, ExportResolution.p1080));
      step = step.batch!.onFailed(failed);
      running = step.state as ExportRunning;
      expect(running.resolution, ExportResolution.p720);
      step = step.batch!.onCompleted(const [
        HdrToSdr(),
        ResolutionReduced(720),
      ]);

      final done = step.state as ExportDone;
      expect(step.batch, isNull);
      expect(done.saved, ['a.mp4', 'c.mp4']);
      expect(done.failed.single.resolution, ExportResolution.p1080);
      expect(done.warnings.length, 2, reason: 'a warning is listed once');
      expect(done.cancelled, isFalse);
    },
    'a cancel skips the rest: done if something was saved, else an error': () {
      var step = threeOutputs().onCompleted(const []);
      step = step.batch!.cancelRequested().onFailed(cancelled);
      final done = step.state as ExportDone;
      expect(done.saved, ['a.mp4']);
      expect(done.cancelled, isTrue);
      expect(done.failed, isEmpty, reason: 'a cancel is not a failure');

      step = threeOutputs().onFailed(cancelled);
      expect(
        (step.state as ExportError).failure.kind,
        EngineFailureKind.cancelled,
      );
    },
    'with nothing saved the error is the last failure': () {
      var step = threeOutputs().onFailed(failed);
      step = step.batch!.onFailed(noSpace);
      step = step.batch!.onFailed(failed);
      expect(step.state, isA<ExportError>());
      expect((step.state as ExportError).failure, failed);
    },
    'a finished batch records the outputs that never ran and ends': () {
      // The 1st output ran and failed; the other two were skipped.
      var step = threeOutputs().onFailed(noSpace);
      step = step.batch!.onBatchFinished([
        ExportNotSaved(0, noSpace),
        ExportNotSaved(1, noSpace),
        ExportNotSaved(2, noSpace),
      ]);
      expect(step.batch, isNull);
      final error = step.state as ExportError;
      expect(error.failure, noSpace);

      // Skipped after the 1st was saved: done, with the skipped as failures.
      step = threeOutputs().onCompleted(const []);
      step = step.batch!.onBatchFinished([
        const ExportSaved(0, []),
        ExportNotSaved(1, noSpace),
        ExportNotSaved(2, noSpace),
      ]);
      final done = step.state as ExportDone;
      expect(done.saved, ['a.mp4']);
      expect(done.failed.map((f) => f.resolution), [
        ExportResolution.p1080,
        ExportResolution.p720,
      ]);
    },
    'rebuilds a batch already running, counting what ended while away': () {
      final (:batch, :percent) = ExportBatch.fromStatus(
        statusAt(1, [outcome(0, saved: false)]),
      );
      expect((batch.index, percent), (1, 30));
      final running = batch.running(percent);
      expect(running.resolution, ExportResolution.p720);

      final done = batch.onCompleted(const []).state as ExportDone;
      expect(done.saved, ['b']);
      expect(done.failed.single.failure.kind, EngineFailureKind.noSpace);
    },
    'between two outputs the running one is the first without an outcome': () {
      final (:batch, :percent) = ExportBatch.fromStatus(
        statusAt(0, [outcome(0, saved: true)]),
      );
      expect((batch.index, percent), (1, 0));
      final done = batch.onCompleted(const []).state as ExportDone;
      expect(done.saved, ['a', 'b']);
    },
  };

  test('ExportBatch', () {
    for (final MapEntry(key: name, value: run) in cases.entries) {
      expect(run, returnsNormally, reason: name);
    }
  });
}
