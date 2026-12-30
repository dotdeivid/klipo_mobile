import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/clip_adjust.dart';
import 'package:klipo_mobile/editor/domain/clip_transition.dart';
import 'package:klipo_mobile/editor/domain/clip_zoom.dart';
import 'package:klipo_mobile/projects/data/clip_adjust_codec.dart';
import 'package:klipo_mobile/projects/data/project_codec.dart';

void main() {
  test('a v8 project written by the app encodes back to the same JSON', () {
    Map<String, Object?> clip({
      required String id,
      required Map<String, Object?> extra,
    }) => {
      'id': id,
      'sourceUri': 'content://$id',
      'sourceDurationUs': 10000000,
      'sourceAspectRatio': 1.5,
      'startUs': 1000000,
      'endUs': 9000000,
      'limitStartUs': 0,
      'limitEndUs': 10000000,
      'volume': 0.5,
      ...extra,
      'transform': {
        'scale': 1.25,
        'rotationDegrees': 90.0,
        'offsetX': 0.1,
        'offsetY': -0.2,
      },
    };
    final json = <String, Object?>{
      'version': 13,
      'id': 'p',
      'updatedAt': '2026-01-02T03:04:05.000Z',
      'canvas': 'portrait9x16',
      'videoMuted': true,
      'clips': [
        clip(
          id: 'ramped',
          extra: {
            'fadeInUs': 500000,
            'fadeOutUs': 250000,
            'zoomInUs': 800000,
            'zoomInScale': 0.6,
            'zoomOutUs': 600000,
            'zoomOutScale': 1.4,
            'speed': 1.5,
            'speedRampInUs': 1000000,
            'speedRampInSpeed': 2.0,
            'speedRampInFadeUs': 400000,
            'speedRampOutFadeUs': 300000,
            'speedRampOutUs': 800000,
            'speedRampOutSpeed': 0.5,
          },
        ),
        clip(
          id: 'plain',
          extra: {
            'image': true,
            'filter': 'cinematic_3',
            'adjust': {'brightness': -20, 'saturation': 35, 'vignette': 40},
            'transition': {'type': 'fadeBlack', 'durationUs': 1000000},
          },
        ),
      ],
      'audios': [
        {
          ...clip(
            id: 'song',
            // Slid before the start: what hangs before 0 is kept.
            extra: {
              'sourceAspectRatio': 16 / 9,
              'name': 'song.mp3',
              'timelineStartUs': -2000000,
            },
          ),
          // An audio has no placement or aspect ratio; files keep writing the
          // default ones.
          'transform': {
            'scale': 1.0,
            'rotationDegrees': 0.0,
            'offsetX': 0.0,
            'offsetY': 0.0,
          },
        },
      ],
      'overlays': [
        {
          'id': 't',
          'startUs': 0,
          'durationUs': 1000000,
          'centerX': 0.5,
          'centerY': 0.25,
          'scale': 1.0,
          'rotationDegrees': 15.0,
          'type': 'text',
          'text': 'Hi',
          'font': 'sansSerif',
          'sizeFraction': 0.1,
          'color': 0xFFFFFFFF,
          'background': 0xFF000000,
        },
        // A text saved without a weight is regular; any other is kept.
        {
          'id': 'w',
          'startUs': 0,
          'durationUs': 1000000,
          'centerX': 0.5,
          'centerY': 0.75,
          'scale': 1.0,
          'rotationDegrees': 0.0,
          'type': 'text',
          'text': 'Bold',
          'font': 'montserrat',
          'weight': 'black',
          'sizeFraction': 0.1,
          'color': 0xFF000000,
        },
        {
          'id': 'i',
          'startUs': 500000,
          'durationUs': 2000000,
          'centerX': 0.5,
          'centerY': 0.5,
          'scale': 2.0,
          'rotationDegrees': 0.0,
          'type': 'image',
          'sourceUri': 'content://sticker',
          'aspectRatio': 1.0,
        },
        {
          'id': 'l',
          'startUs': 1000000,
          'durationUs': 4000000,
          'centerX': 0.5,
          'centerY': 0.7,
          'scale': 1.0,
          'rotationDegrees': 0.0,
          'type': 'lyrics',
          'lrc': '[00:01.00]<00:01.00>Hola <00:01.50>mundo',
          'style': 'block',
          'font': 'poppins',
          'sizeFraction': 0.05,
          'color': 0xFFFFFFFF,
          'songOffsetUs': 2000000,
          'audioId': 'm',
        },
      ],
    };

    expect(ProjectCodec.encode(ProjectCodec.decode(json)), json);

    // Older versions still read (and are saved as the current one); newer
    // ones do not. Before 12 a transition counted both sides of the cut, so
    // it reads halved and old projects play as they did.
    final old = (jsonDecode(jsonEncode(json)) as Map<String, Object?>)
      ..['version'] = 8;
    final resaved = jsonDecode(jsonEncode(json)) as Map<String, Object?>;
    ((resaved['clips'] as List)[1] as Map)['transition'] = {
      'type': 'fadeBlack',
      'durationUs': 500000,
    };
    expect(ProjectCodec.encode(ProjectCodec.decode(old)), resaved);
    expect(
      () => ProjectCodec.decode({...json, 'version': 14}),
      throwsFormatException,
    );

    // Zoom: keys round trip; a clip without them has no zoom.
    final zoomed = ProjectCodec.decode(json).project.clips;
    expect(
      zoomed[0].zoom,
      const ClipZoom(inUs: 800000, inScale: 0.6, outUs: 600000, outScale: 1.4),
    );
    expect(zoomed[1].zoom, ClipZoom.none);

    // Adjustments: absent is neutral; bad or out-of-range fields are cleaned.
    final decoded = ProjectCodec.decode(json).project.clips;
    expect(decoded[0].adjust, ClipAdjust.neutral);
    expect(
      decoded[1].adjust,
      const ClipAdjust(brightness: -20, saturation: 35, vignette: 40),
    );
    expect(
      ClipAdjustCodec.decode({
        'adjust': {'brightness': 'x', 'contrast': 500, 'vignette': -5},
      }),
      const ClipAdjust(contrast: 100),
    );

    // Every transition type survives a round trip.
    for (final type in TransitionType.values) {
      final clips = (jsonDecode(jsonEncode(json)) as Map)['clips'] as List;
      (clips[1] as Map)['transition'] = {
        'type': type.name,
        'durationUs': 700000,
      };
      final typed = {...json, 'clips': clips};
      expect(ProjectCodec.encode(ProjectCodec.decode(typed)), typed);
      expect(
        ProjectCodec.decode(typed).project.clips[1].transition?.type,
        type,
      );
    }

    // A transition type from a newer version reads as none.
    final clips = (jsonDecode(jsonEncode(json)) as Map)['clips'] as List;
    (clips[1] as Map)['transition'] = {'type': 'sparkle', 'durationUs': 1};
    final unknown = ProjectCodec.decode({...json, 'clips': clips});
    expect(unknown.project.clips[1].transition, isNull);
  });
}
