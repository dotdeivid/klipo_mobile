import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:klipo_mobile/editor/application/canvas_gesture_controller.dart';
import 'package:klipo_mobile/editor/application/editor_controller.dart';
import 'package:klipo_mobile/editor/application/playback_controller.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/editor/domain/transform_snapping.dart';
import 'package:klipo_mobile/editor/presentation/widgets/preview_view.dart';

import '../../helpers/clip_faker.dart';

/// Preview with a texture and no native player behind it.
class _StillPlayback extends PlaybackController {
  @override
  PlaybackViewState build() => const PlaybackViewState(
    textureId: 1,
    geometry: PreviewGeometry(aspectRatio: 16 / 9, quarterTurns: 0),
  );

  @override
  Future<void> pause() async {}
}

void main() {
  testWidgets('twisting two fingers snaps on every right angle', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [playbackProvider.overrideWith(_StillPlayback.new)],
    );
    addTearDown(container.dispose);
    container.read(editorProvider.notifier).open(Project([fakeClip(id: 'a')]));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: PreviewView())),
      ),
    );

    final center = tester.getCenter(find.byType(PreviewView));
    Offset at(double degrees, double sign) {
      final t = degrees * math.pi / 180;
      return center + Offset(math.cos(t), math.sin(t)) * 120 * sign;
    }

    /// Twists from the clip's angle by [degrees] in small steps and returns
    /// what is shown just before lifting the fingers. The first finger is
    /// on the left, where the recognizer's atan2 angle wraps around ±180°.
    Future<SnappedTransform> twist(double degrees) async {
      final left = await tester.startGesture(at(0, -1), pointer: 1);
      final right = await tester.startGesture(at(0, 1), pointer: 2);
      await tester.pump();
      const steps = 40;
      for (var i = 1; i <= steps; i++) {
        final a = degrees * i / steps;
        await left.moveTo(at(a, -1));
        await right.moveTo(at(a, 1));
        await tester.pump();
      }
      final shown = container.read(canvasGestureProvider)!.current;
      await left.up();
      await right.up();
      await tester.pump();
      return shown;
    }

    final cases = <String, (double, double)>{
      'to 90°': (88, 90),
      'to 180°': (91, 180),
      'to 270° (-90°)': (88, -90),
      'back to 0°': (93, 0),
      'counter-clockwise to -90°': (-87, -90),
      'not near a right angle': (-30, -120),
    };
    for (final MapEntry(key: name, value: (degrees, expected))
        in cases.entries) {
      final shown = await twist(degrees);
      expect(
        shown.transform.rotationDegrees,
        closeTo(expected, 0.001),
        reason: name,
      );
      expect(shown.rightAngle, expected % 90 == 0, reason: name);
    }
  });
}
