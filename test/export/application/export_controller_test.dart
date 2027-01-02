import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/canvas_format.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/engine/engine_providers.dart';
import 'package:klipo_mobile/engine/message_mapper.dart';
import 'package:klipo_mobile/editor/domain/overlay.dart';
import 'package:klipo_mobile/export/application/export_controller.dart';
import 'package:klipo_mobile/export/application/overlay_png_cache.dart';
import 'package:klipo_mobile/export/application/overlay_renderer.dart';
import 'package:klipo_mobile/export/domain/export_options.dart';
import 'package:klipo_mobile/export/domain/export_resolution.dart';

import '../../helpers/clip_faker.dart';
import '../../helpers/overlay_faker.dart';
import '../../helpers/fake_video_engine.dart';

import 'package:klipo_mobile/export/domain/export_failure.dart';
import 'package:klipo_mobile/export/domain/export_events.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ExportController', () async {
    // Fake renderer: writes a PNG header 960 px wide and returns its path.
    final directory = await Directory.systemTemp.createTemp('klipo_overlays');
    addTearDown(() => directory.delete(recursive: true));
    Future<String> fakeRenderer(
      Overlay overlay,
      Size canvasPx,
      OverlayPngCache png,
    ) async {
      final header = ByteData(24)..setUint32(16, 960);
      final file = File('${directory.path}/${overlay.id}.png');
      await file.writeAsBytes(header.buffer.asUint8List());
      return file.path;
    }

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
          'renders text overlays and passes them with the canvas math':
              (engine, container) async {
                final sticker = fakeOverlay(
                  content: const ImageContent(
                    sourceUri: 'content://sticker',
                    aspectRatio: 0.5,
                  ),
                  placement: const OverlayPlacement(
                    centerX: 0.2,
                    centerY: 0.9,
                    scale: 2,
                    rotationDegrees: 30,
                  ),
                );
                final text = fakeOverlay(
                  placement: const OverlayPlacement(scale: 0.5),
                );
                final late = fakeOverlay(startUs: 10000000);
                await container
                    .read(exportProvider.notifier)
                    .start(
                      Project([fakeClip()])
                          .copyWith(overlays: [text, sticker, late]),
                    );

                final sent = [
                  for (final o in engine.exportRequests.single.overlays)
                    overlayMessageOf(o.overlay, o.export),
                ];
                expect(sent, hasLength(2), reason: 'after the end: dropped');
                // Draw order: pictures first, texts over them.
                final [picture, rendered] = sent;
                // 16:9 canvas of 1080 px short side: 1920 x 1080; the PNG is
                // 960 px wide, at scale 0.5 it covers a quarter of the width.
                expect(
                  (rendered.isImage, rendered.source, rendered.widthFraction),
                  (false, '${directory.path}/${text.id}.png', 0.25),
                );
                expect(
                  (
                    picture.isImage,
                    picture.source,
                    picture.widthFraction,
                    picture.centerX,
                    picture.centerY,
                    picture.rotationDegrees,
                    picture.startUs,
                  ),
                  (
                    true,
                    'content://sticker',
                    0.4 * 0.5 * 2,
                    0.2,
                    0.9,
                    30,
                    1000000,
                  ),
                );
              },
          'sends the output size of each target, computed in Dart':
              (engine, container) async {
                await container
                    .read(exportProvider.notifier)
                    .start(
                      Project([fakeClip()]),
                      resolutions: ExportResolution.values,
                    );
                // A plain 1080p video: the original is written as is.
                expect(
                  [
                    for (final t in engine.exportRequests.single.targets)
                      (t.outputWidth, t.outputHeight, t.pixelRatio),
                  ],
                  [(0, 0, 1.0), (0, 0, 1.0), (1280, 720, 4 / 9)],
                );
              },
          'sends the frame rate and quality to every target':
              (engine, container) async {
                final controller = container.read(exportProvider.notifier);
                await controller.start(
                  Project([fakeClip()]),
                  resolutions: [
                    ExportResolution.original,
                    ExportResolution.p720,
                  ],
                  options: const ExportOptions(
                    frameRate: ExportFrameRate.fps30,
                    quality: ExportQuality.high,
                  ),
                );
                engine.emit(const ExportCompleted('content://a', []));
                engine.emit(const ExportCompleted('content://b', []));
                controller.dismiss();
                // Without options: 60 fps (keeps the original), recommended.
                await controller.start(Project([fakeClip()]));
                expect(
                  [
                    for (final request in engine.exportRequests)
                      for (final t in request.targets)
                        (t.options.frameRate.fps, t.options.quality),
                  ],
                  [
                    (30, ExportQuality.high),
                    (30, ExportQuality.high),
                    (60, ExportQuality.recommended),
                  ],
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
          'runs the resolutions in one request, continuing after a failure':
              (engine, container) async {
                await container
                    .read(exportProvider.notifier)
                    .start(
                      Project([fakeClip()]),
                      resolutions: ExportResolution.values,
                      now: DateTime(2026, 12, 25, 10, 5, 9),
                    );
                // One request carries every target.
                expect(
                  [
                    for (final t in engine.exportRequests.single.targets)
                      (t.resolution.shortSide ?? 0, t.fileName),
                  ],
                  [
                    (0, 'Klipo_20261225_100509.mp4'),
                    (1080, 'Klipo_20261225_100509_1080p.mp4'),
                    (720, 'Klipo_20261225_100509_720p.mp4'),
                  ],
                );
                var running = container.read(exportProvider) as ExportRunning;
                expect((running.index, running.total), (0, 3));

                engine.emit(const ExportCompleted('content://a', []));
                running = container.read(exportProvider) as ExportRunning;
                expect(running.resolution, ExportResolution.p1080);
                engine.emit(
                  ExportFailed(
                    const EngineFailure(EngineFailureKind.exportFailed),
                  ),
                );
                running = container.read(exportProvider) as ExportRunning;
                expect(running.resolution, ExportResolution.p720);
                engine.emit(const ExportCompleted('content://c', []));

                expect(engine.exportRequests, hasLength(1));
                final done = container.read(exportProvider) as ExportDone;
                expect(done.saved, [
                  'Klipo_20261225_100509.mp4',
                  'Klipo_20261225_100509_720p.mp4',
                ]);
                expect(done.failed.single.resolution, ExportResolution.p1080);
              },
          'cancels the rest of the batch and follows a running export':
              (engine, container) async {
                final controller = container.read(exportProvider.notifier);
                await controller.start(
                  Project([fakeClip()]),
                  resolutions: ExportResolution.values,
                );
                engine.emit(const ExportCompleted('content://a', []));
                await controller.cancel();
                final done = container.read(exportProvider) as ExportDone;
                expect((done.saved.length, done.cancelled), (1, true));

                // Reopened app: the native session is still on its 2nd output.
                controller.dismiss();
                engine.status = ExportStatus(
                  resolutions: [ExportResolution.p1080, ExportResolution.p720],
                  fileNames: ['a', 'b'],
                  index: 1,
                  percent: 30,
                  // The 1st output failed while the app was away.
                  outcomes: [
                    ExportNotSaved(
                      0,
                      EngineFailure(EngineFailureKind.noSpace, 'full'),
                    ),
                  ],
                );
                expect(await controller.attachToRunning(), isTrue);
                final running = container.read(exportProvider) as ExportRunning;
                expect(
                  (running.index, running.total, running.percent),
                  (1, 2, 30),
                );
                expect(running.resolution, ExportResolution.p720);

                engine.emit(const ExportCompleted('content://b', []));
                final ended = container.read(exportProvider) as ExportDone;
                expect(ended.saved, ['b']);
                expect(ended.failed.single.resolution, ExportResolution.p1080);
                expect(
                  ended.failed.single.failure.kind,
                  EngineFailureKind.noSpace,
                );
              },
          'reattached between two outputs, follows the next one':
              (engine, container) async {
                // The 1st output ended; the 2nd has not begun natively yet.
                engine.status = ExportStatus(
                  resolutions: [ExportResolution.p1080, ExportResolution.p720],
                  fileNames: ['a', 'b'],
                  index: 0,
                  percent: 100,
                  outcomes: [ExportSaved(0, [])],
                );
                final controller = container.read(exportProvider.notifier);
                expect(await controller.attachToRunning(), isTrue);
                final running = container.read(exportProvider) as ExportRunning;
                expect((running.index, running.percent), (1, 0));

                engine.emit(const ExportCompleted('content://b', []));
                final done = container.read(exportProvider) as ExportDone;
                expect(done.saved, ['a', 'b']);
              },
          'follows an export already running': (engine, container) async {
            engine.startFailure = const EngineFailure(
              EngineFailureKind.exportBusy,
            );
            engine.status = ExportStatus(
              resolutions: [ExportResolution.original],
              fileNames: ['a.mp4'],
              index: 0,
              percent: 5,
              outcomes: [],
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
          'exports one audio as an .m4a from its own start, with no video':
              (engine, container) async {
                // Slid 2 s before 0: the part that hangs is cut off.
                final audio = fakeAudio(timelineStartUs: -2000000);
                await container
                    .read(exportProvider.notifier)
                    .startAudio(audio, now: DateTime(2026, 1, 2, 3, 4, 5));

                final request = engine.exportRequests.single;
                final target = request.targets.single;
                expect(request.clips, isEmpty);
                expect(request.overlays, isEmpty);
                expect(
                  (target.audioOnly, target.fileName),
                  (true, 'Klipo_audio_20260102_030405.m4a'),
                );
                final sent = request.audios.single;
                expect(
                  (sent.timelineStartUs.us, sent.startUs.us),
                  (0, 2000000),
                );
                expect(
                  (container.read(exportProvider) as ExportRunning).audioOnly,
                  isTrue,
                );
                engine.emit(const ExportCompleted('content://music/1', []));
                final done = container.read(exportProvider) as ExportDone;
                expect(done.audioOnly, isTrue);
                expect(done.saved, ['Klipo_audio_20260102_030405.m4a']);
              },
          'cancelled while the request is built, nothing starts':
              (engine, container) async {
                final controller = container.read(exportProvider.notifier);
                final started = controller.start(Project([fakeClip()]));
                await controller.cancel();
                await started;

                expect(engine.exportRequests, isEmpty);
                final error = container.read(exportProvider) as ExportError;
                expect(error.failure.kind, EngineFailureKind.cancelled);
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
        overrides: [
          exportEngineProvider.overrideWithValue(engine),
          mediaProbeProvider.overrideWithValue(engine),
          overlayRendererProvider.overrideWithValue(fakeRenderer),
        ],
      );
      addTearDown(container.dispose);
      await expectLater(run(engine, container), completes, reason: name);
    }
  });
}
