import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/canvas_format.dart';
import 'package:klipo_mobile/editor/domain/clip.dart';
import 'package:klipo_mobile/editor/domain/clip_transform.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/editor/domain/overlay.dart';

import '../../helpers/overlay_faker.dart';

/// Clips and projects compare field by field, by hand. A field added to a
/// class and forgotten in its `==` / `hashCode` is a silent bug (an edit that
/// does not count as a change), so every field is changed here, one at a
/// time, and must make the value unequal.
void main() {
  /// Every field of a [VisualClip], each defaulting to the base value.
  VisualClip visual({
    String id = 'v',
    String sourceUri = 'content://v',
    int sourceDurationUs = 10000000,
    int startUs = 2000000,
    int endUs = 8000000,
    int limitStartUs = 1000000,
    int limitEndUs = 9000000,
    double volume = 0.5,
    ClipFades fades = const ClipFades(inUs: 100000, outUs: 200000),
    ClipSpeed speed = const ClipSpeed(base: 2),
    double sourceAspectRatio = 1,
    ClipTransform transform = const ClipTransform(scale: 2),
    bool isImage = false,
    String? filter = 'f',
    ClipAdjust adjust = const ClipAdjust(contrast: 5),
    ClipTransition? transition = const ClipTransition.zoom(500000),
    ClipZoom zoom = const ClipZoom(inUs: 100000, inScale: 0.6),
  }) => VisualClip(
    id: id,
    sourceUri: sourceUri,
    sourceDurationUs: SourceUs(sourceDurationUs),
    startUs: SourceUs(startUs),
    endUs: SourceUs(endUs),
    limitStartUs: SourceUs(limitStartUs),
    limitEndUs: SourceUs(limitEndUs),
    volume: volume,
    fades: fades,
    speed: speed,
    sourceAspectRatio: sourceAspectRatio,
    transform: transform,
    isImage: isImage,
    filter: filter,
    adjust: adjust,
    transition: transition,
    zoom: zoom,
  );

  AudioClip audio({
    String id = 'a',
    String sourceUri = 'content://a',
    int sourceDurationUs = 10000000,
    int startUs = 2000000,
    int endUs = 8000000,
    int limitStartUs = 1000000,
    int limitEndUs = 9000000,
    double volume = 0.5,
    ClipFades fades = const ClipFades(inUs: 100000, outUs: 200000),
    ClipSpeed speed = const ClipSpeed(base: 2),
    String? name = 'song',
    int timelineStartUs = 3000000,
  }) => AudioClip(
    id: id,
    sourceUri: sourceUri,
    sourceDurationUs: SourceUs(sourceDurationUs),
    startUs: SourceUs(startUs),
    endUs: SourceUs(endUs),
    limitStartUs: SourceUs(limitStartUs),
    limitEndUs: SourceUs(limitEndUs),
    volume: volume,
    fades: fades,
    speed: speed,
    name: name,
    timelineStartUs: TimelineUs(timelineStartUs),
  );

  Project project({
    CanvasFormat canvas = CanvasFormat.square,
    bool videoMuted = false,
    VisualClip? clip,
    AudioClip? sound,
    bool withOverlay = true,
  }) => Project([clip ?? visual()], canvas, videoMuted, [sound ?? audio()], [
    if (withOverlay)
      fakeOverlay(
        id: 'o',
        content: const TextContent(text: 'o'),
      ),
  ]);

  test('every field takes part in == and hashCode', () {
    final cases = <String, (Object base, Map<String, Object> changed)>{
      'VisualClip': (
        visual(),
        {
          'id': visual(id: 'v2'),
          'sourceUri': visual(sourceUri: 'content://x'),
          'sourceDurationUs': visual(sourceDurationUs: 11000000),
          'startUs': visual(startUs: 3000000),
          'endUs': visual(endUs: 7000000),
          'limitStartUs': visual(limitStartUs: 0),
          'limitEndUs': visual(limitEndUs: 10000000),
          'volume': visual(volume: 0.6),
          'fades': visual(fades: const ClipFades(inUs: 1, outUs: 200000)),
          'speed': visual(speed: const ClipSpeed(base: 1.5)),
          'sourceAspectRatio': visual(sourceAspectRatio: 2),
          'transform': visual(transform: const ClipTransform(scale: 3)),
          'isImage': visual(isImage: true),
          'filter': visual(filter: 'g'),
          'adjust': visual(adjust: const ClipAdjust(contrast: 6)),
          'transition': visual(transition: const ClipTransition.blur(500000)),
          'zoom': visual(zoom: const ClipZoom(inUs: 100000, inScale: 1.4)),
        },
      ),
      'AudioClip': (
        audio(),
        {
          'id': audio(id: 'a2'),
          'sourceUri': audio(sourceUri: 'content://x'),
          'sourceDurationUs': audio(sourceDurationUs: 11000000),
          'startUs': audio(startUs: 3000000),
          'endUs': audio(endUs: 7000000),
          'limitStartUs': audio(limitStartUs: 0),
          'limitEndUs': audio(limitEndUs: 10000000),
          'volume': audio(volume: 0.6),
          'fades': audio(fades: const ClipFades(inUs: 1, outUs: 200000)),
          'speed': audio(speed: const ClipSpeed(base: 1.5)),
          'name': audio(name: 'other'),
          'timelineStartUs': audio(timelineStartUs: 4000000),
        },
      ),
      'Project': (
        project(),
        {
          'canvas': project(canvas: CanvasFormat.portrait9x16),
          'videoMuted': project(videoMuted: true),
          'clips': project(clip: visual(volume: 0.6)),
          'audios': project(sound: audio(volume: 0.6)),
          'overlays': project(withOverlay: false),
        },
      ),
    };

    for (final MapEntry(key: type, value: (base, changed)) in cases.entries) {
      expect(base, switch (base) {
        VisualClip() => visual(),
        AudioClip() => audio(),
        _ => project(),
      }, reason: '$type: equal fields compare equal');
      for (final MapEntry(key: field, value: other) in changed.entries) {
        expect(other, isNot(base), reason: '$type.$field in ==');
        expect(
          other.hashCode,
          isNot(base.hashCode),
          reason: '$type.$field in hashCode',
        );
      }
    }
  });

  test(
    'UnknownContent compares its JSON fields deeply, whatever the order',
    () {
      const a = UnknownContent(
        type: 'x',
        fields: {
          'a': 1,
          'b': {
            'c': [1, 2],
            'd': null,
          },
        },
      );
      const sameReordered = UnknownContent(
        type: 'x',
        fields: {
          'b': {
            'd': null,
            'c': [1, 2],
          },
          'a': 1,
        },
      );
      expect(a, sameReordered);
      expect(a.hashCode, sameReordered.hashCode);
      for (final other in [
        const UnknownContent(type: 'y', fields: {'a': 1}),
        const UnknownContent(
          type: 'x',
          fields: {
            'a': 1,
            'b': {
              'c': [2, 1],
              'd': null,
            },
          },
        ),
        const UnknownContent(type: 'x', fields: {'a': 1}),
      ]) {
        expect(a == other, isFalse);
      }
    },
  );
}
