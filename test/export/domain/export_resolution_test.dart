import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/canvas_format.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/engine/engine_ports.dart'
    show ClipMessage, MediaInfoMessage;
import 'package:klipo_mobile/export/domain/export_resolution.dart';

import '../../helpers/clip_faker.dart';

void main() {
  MediaInfoMessage info(
    String uri,
    int w,
    int h, {
    int rotation = 0,
    bool isImage = false,
  }) => MediaInfoMessage(
    uri: uri,
    durationUs: 1000000,
    width: w,
    height: h,
    rotationDegrees: rotation,
    hasAudio: true,
    isImage: isImage,
  );

  test('export resolution sizing', () {
    final a = fakeClip(sourceUri: 'a');
    final b = fakeClip(sourceUri: 'b');
    final infos = {
      'a': info('a', 1920, 1080),
      // Rotated phone video: displayed 1080x1920.
      'b': info('b', 1920, 1080, rotation: 90),
    };
    // Canvas formats take the largest short side; original follows the
    // largest video.
    expect(nativeShortSide(Project([a], CanvasFormat.original), infos), 1080);
    expect(
      nativeShortSide(Project([a, b], CanvasFormat.portrait9x16), infos),
      1080,
    );
    expect(nativeShortSide(Project([a]), {}), isNull);
    // Only pictures: they set the size, reduced to a 1920 px long side;
    // with a video, the video does.
    final photo = fakeClip(sourceUri: 'p', isImage: true);
    final photos = {'p': info('p', 4000, 3000, isImage: true), ...infos};
    expect(nativeShortSide(Project([photo]), photos), 1440);
    expect(nativeShortSide(Project([photo, a]), photos), 1080);

    const cases = <(ExportResolution, int?, bool)>[
      (ExportResolution.original, 1080, true),
      (ExportResolution.p1080, 1080, true),
      (ExportResolution.p1080, 720, false),
      (ExportResolution.p720, 720, true),
      (ExportResolution.p720, null, true),
    ];
    for (final (resolution, native, available) in cases) {
      expect(
        isResolutionAvailable(resolution, native),
        available,
        reason: '${resolution.label} at $native',
      );
    }
    expect(ExportResolution.p720.fileSuffix, '_720p');
  });

  test('exportOutputFor works out the frame the engine writes', () {
    ClipMessage clip(String uri, {bool isImage = false, double scale = 1}) =>
        ClipMessage(
          sourceUri: uri,
          sourceDurationUs: 1000000,
          startUs: 0,
          endUs: 1000000,
          volume: 1,
          scale: scale,
          rotationDegrees: 0,
          offsetX: 0,
          offsetY: 0,
          isImage: isImage,
          fadeInUs: 0,
          fadeOutUs: 0,
          zoomInUs: 0,
          zoomOutUs: 0,
          blurInUs: 0,
          blurOutUs: 0,
          speed: 1,
          durationUs: 1000000,
          maxSpeed: 1,
          speedSteps: const [],
          timelineStartUs: 0,
        );
    final infos = {
      'land': info('land', 1920, 1080),
      'phone': info('phone', 1920, 1080, rotation: 90),
      'small': info('small', 1280, 720),
      'photo': info('photo', 4000, 3000, isImage: true),
    };
    // (clips, canvas w, canvas h, target short side) -> (w, h, pixel ratio);
    // 0 x 0 writes the video as is.
    final cases =
        <String, (List<ClipMessage>, int, int, int?, (int, int, double))>{
          'a plain video at its size is written as is': (
            [clip('land')],
            0,
            0,
            null,
            (0, 0, 1),
          ),
          'a target above the native size changes nothing': (
            [clip('land')],
            0,
            0,
            1080,
            (0, 0, 1),
          ),
          'a smaller target scales the video': (
            [clip('land')],
            0,
            0,
            720,
            (1280, 720, 4 / 9),
          ),
          'a rotated video is scaled by its displayed short side': (
            [clip('phone')],
            0,
            0,
            720,
            (720, 1280, 4 / 9),
          ),
          'a canvas takes the largest short side': (
            [clip('land')],
            9,
            16,
            null,
            (1080, 1920, 1),
          ),
          'a canvas is scaled too': (
            [clip('land')],
            1,
            1,
            720,
            (720, 720, 4 / 9),
          ),
          'different sizes are drawn on the largest frame': (
            [clip('small'), clip('land')],
            0,
            0,
            null,
            (1920, 1080, 1),
          ),
          'a placed clip needs a frame': (
            [clip('land', scale: 1.5)],
            0,
            0,
            null,
            (1920, 1080, 1),
          ),
          'pictures alone set a size reduced to 1920 px': (
            [clip('photo', isImage: true)],
            0,
            0,
            null,
            (1920, 1440, 1),
          ),
          'videos set the size over pictures': (
            [clip('photo', isImage: true), clip('land')],
            0,
            0,
            null,
            (1920, 1080, 1),
          ),
        };
    for (final entry in cases.entries) {
      final (clips, canvasW, canvasH, target, expected) = entry.value;
      final output = exportOutputFor(
        clips: clips,
        infos: infos,
        canvasAspectWidth: canvasW,
        canvasAspectHeight: canvasH,
        targetShortSide: target,
      );
      expect(
        (output.width, output.height, output.pixelRatio),
        expected,
        reason: entry.key,
      );
    }
  });
}
