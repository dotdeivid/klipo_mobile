import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/overlay_motion.dart';
import 'package:klipo_mobile/overlays/overlay_motion_scene.dart';
import 'package:klipo_mobile/overlays/sprite_scene.dart';

void main() {
  test('each effect poses the piece at its start, middle and end', () {
    const duration = 4000000;
    const length = 1000000;
    // (name, motion, time, expected pose of the only sprite; null = hidden)
    SpritePose? poseAt(OverlayMotionScene built, int timeUs) =>
        built.scene.frameAt(timeUs)?.sprites.single.pose;
    OverlayMotionScene build(OverlayMotion motion) =>
        overlayMotionScene(motion: motion, durationUs: duration);
    const rest = SpritePose();

    for (final kind in [
      OverlayMotionKind.fade,
      OverlayMotionKind.slide,
      OverlayMotionKind.zoomIn,
      OverlayMotionKind.zoomOut,
    ]) {
      final built = build(
        OverlayMotion(
          entry: MotionEdge(kind, length),
          exit: MotionEdge(kind, length),
        ),
      );
      expect(poseAt(built, 0), isNull, reason: '$kind starts hidden');
      expect(poseAt(built, duration - 1)!.alpha, lessThan(0.01));
      expect(poseAt(built, 2000000), rest, reason: '$kind rests in between');
      final middle = poseAt(built, length ~/ 2)!;
      expect(middle.alpha, closeTo(0.5, 1e-9), reason: '$kind half way in');
      switch (kind) {
        case OverlayMotionKind.slide:
          expect(middle.cy, greaterThan(0.5));
          expect(built.scaleY, greaterThan(1));
        case OverlayMotionKind.zoomIn:
          expect(middle.sx, closeTo((zoomSmall + 1) / 2, 1e-9));
          expect(poseAt(built, duration - length ~/ 2)!.sx, greaterThan(1));
        case OverlayMotionKind.zoomOut:
          expect(middle.sx, closeTo((zoomBig + 1) / 2, 1e-9));
          expect(poseAt(built, duration - length ~/ 2)!.sx, lessThan(1));
        default:
          expect((built.scaleX, built.scaleY), (1, 1));
      }
    }
  });

  test('letters appear one by one and disappear last first', () {
    final letters = [
      for (var i = 0; i < 4; i++) Rect.fromLTRB(i / 4, 0, (i + 1) / 4, 1),
    ];
    const edge = MotionEdge(OverlayMotionKind.letters, 1000000);
    final built = overlayMotionScene(
      motion: const OverlayMotion(entry: edge, exit: edge),
      durationUs: 4000000,
      letters: letters,
    );
    List<int> shownAt(int timeUs) => [
      for (final s in built.scene.frameAt(timeUs)?.sprites ?? <SpriteState>[])
        letters.indexOf(s.clip.single),
    ];
    // Typing takes 1 s for 4 letters; erasing starts at 3 s.
    expect(shownAt(0), [0]);
    expect(shownAt(300000), [0, 1]);
    expect(shownAt(900000), [0, 1, 2, 3]);
    expect(shownAt(2000000), [0, 1, 2, 3]);
    expect(shownAt(3000000), [0, 1, 2]);
    expect(shownAt(3600000), [0]);
    // Without letters to reveal (a picture) it is a fade.
    final fade = overlayMotionScene(
      motion: const OverlayMotion(entry: edge),
      durationUs: 4000000,
    );
    expect(fade.scene.frameAt(500000)!.sprites.single.pose.alpha, 0.5);
  });

  test('the last letter rests before it is erased after a filling entry', () {
    final letters = [
      for (var i = 0; i < 4; i++) Rect.fromLTRB(i / 4, 0, (i + 1) / 4, 1),
    ];
    // (entry, exit) fill the whole 2 s: the entry ends where the erasing starts.
    for (final entry in [OverlayMotionKind.fade, OverlayMotionKind.letters]) {
      final built = overlayMotionScene(
        motion: OverlayMotion(
          entry: MotionEdge(entry, 1500000),
          exit: const MotionEdge(OverlayMotionKind.letters, 500000),
        ),
        durationUs: 2000000,
        letters: letters,
      );
      var seen = false;
      for (var t = 1400000; t < 2000000; t += 10000) {
        final shown = built.scene.frameAt(t)?.sprites ?? <SpriteState>[];
        seen |= shown.any((s) => s.clip.single == letters.last);
      }
      expect(seen, isTrue, reason: '$entry: the last letter shows');
    }
  });
}
