import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/canvas_format.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/engine/engine_ports.dart' show MediaInfoMessage;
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
}
