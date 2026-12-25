import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/canvas_format.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/engine/engine_failure.dart';
import 'package:klipo_mobile/engine/engine_providers.dart';
import 'package:klipo_mobile/export/application/export_controller.dart';

import '../../helpers/clip_faker.dart';
import '../../helpers/fake_video_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ExportController', () async {
    final cases =
        <String, Future<void> Function(FakeVideoEngine, ProviderContainer)>{
          'exports contiguous pieces as one cut and reports progress':
              (engine, container) async {
                final left = fakeClip(endUs: 4000000);
                final right = fakeClip(
                  sourceUri: left.sourceUri,
                  startUs: 4000000,
                );
                await container
                    .read(exportProvider.notifier)
                    .start(Project([left, right], CanvasFormat.portrait9x16));

                final request = engine.exportRequests.single;
                expect((request.aspectWidth, request.aspectHeight), (9, 16));
                final sent = request.clips.single;
                expect(
                  (sent.sourceUri, sent.startUs, sent.endUs),
                  (left.sourceUri, 0, 10000000),
                );
                engine.emit(const ExportProgress(40));
                expect(
                  (container.read(exportProvider) as ExportRunning).percent,
                  40,
                );
                engine.emit(
                  const ExportCompleted('content://out', [
                    ResolutionReduced(1080),
                  ]),
                );
                final done = container.read(exportProvider) as ExportDone;
                expect(
                  (done.warnings.single as ResolutionReduced).outputHeight,
                  1080,
                );
              },
          'reports a failure to start': (engine, container) async {
            engine.startFailure = const EngineFailure(
              EngineFailureKind.noSpace,
            );
            await container
                .read(exportProvider.notifier)
                .start(Project([fakeClip()]));

            final error = container.read(exportProvider) as ExportError;
            expect(error.failure.kind, EngineFailureKind.noSpace);
          },
          'follows an export already running': (engine, container) async {
            engine.startFailure = const EngineFailure(
              EngineFailureKind.exportBusy,
            );
            await container
                .read(exportProvider.notifier)
                .start(Project([fakeClip()]));
            expect(container.read(exportProvider), isA<ExportRunning>());

            engine.emit(const ExportProgress(70));
            expect(
              (container.read(exportProvider) as ExportRunning).percent,
              70,
            );
            engine.emit(const ExportCompleted('content://out', []));
            expect(container.read(exportProvider), isA<ExportDone>());
          },
          'ends as cancelled and ignores later events':
              (engine, container) async {
                final controller = container.read(exportProvider.notifier);
                await controller.start(Project([fakeClip()]));
                await controller.cancel();
                engine.emit(const ExportProgress(90));

                final error = container.read(exportProvider) as ExportError;
                expect(error.failure.kind, EngineFailureKind.cancelled);
                controller.dismiss();
                expect(container.read(exportProvider), isA<ExportIdle>());
              },
        };

    for (final MapEntry(key: name, value: run) in cases.entries) {
      final engine = FakeVideoEngine();
      final container = ProviderContainer(
        overrides: [videoEngineProvider.overrideWithValue(engine)],
      );
      addTearDown(container.dispose);
      await expectLater(run(engine, container), completes, reason: name);
    }
  });
}
