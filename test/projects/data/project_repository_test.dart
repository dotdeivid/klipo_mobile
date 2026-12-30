import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/speed_curve.dart';
import 'package:klipo_mobile/editor/domain/canvas_format.dart';
import 'package:klipo_mobile/editor/domain/clip.dart';
import 'package:klipo_mobile/editor/domain/clip_transform.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/editor/domain/project_edits.dart';
import 'package:klipo_mobile/projects/data/project_codec.dart';
import 'package:klipo_mobile/projects/data/project_repository.dart';
import 'package:klipo_mobile/projects/domain/saved_project.dart';

import '../../helpers/clip_faker.dart';
import '../../helpers/overlay_faker.dart';

void main() {
  test('repository keeps projects newest first and skips bad files', () async {
    final directory = await Directory.systemTemp.createTemp('klipo_projects');
    addTearDown(() => directory.delete(recursive: true));
    final repository = ProjectRepository(() async => directory);

    const placed = ClipTransform(
      scale: 1.5,
      rotationDegrees: 90,
      offsetX: -0.25,
      offsetY: 0.1,
    );
    final edited =
        Project([
              fakeClip(id: 'a', sourceUri: 'content://a'),
            ], CanvasFormat.portrait9x16)
            .splitAt(TimelineUs(4000000), newId: () => 'b')
            .trimEnd('b', SourceUs(8000000))
            .setTransform('b', placed)
            .setVolume('a', 1.5)
            .setVolume('b', 0)
            .copyWith(videoMuted: true)
            .append([
              fakeClip(id: 'p', sourceUri: 'content://p', isImage: true),
            ])
            .setFades('a', fadeInUs: 1000000)
            .setSpeed('b', 1.5)
            .setSpeedRamps(
              'b',
              inUs: 1000000,
              inSpeed: 2,
              outUs: 500000,
              outSpeed: 0.5,
            )
            .appendAudios([
              fakeAudio(id: 'm', sourceUri: 'content://m', name: 'Song'),
            ])
            .setVolume('m', 0.5)
            .setFades('m', fadeOutUs: 2000000)
            // A gap before the audio: its start is saved.
            .moveAudio('m', TimelineUs(3000000))
            .copyWith(
              overlays: [
                fakeOverlay(
                  id: 't',
                  content: const TextContent(
                    text: 'Hola 👋',
                    font: OverlayFont.orbitron,
                    sizeFraction: 0.1,
                    color: 0xFFFF0000,
                    background: 0x80000000,
                  ),
                  placement: const OverlayPlacement(
                    centerX: 0.25,
                    centerY: 0.75,
                    scale: 1.5,
                    rotationDegrees: -20,
                  ),
                ),
                fakeOverlay(
                  id: 's',
                  content: const ImageContent(
                    sourceUri: 'content://sticker',
                    aspectRatio: 0.8,
                  ),
                ),
              ],
            );
    await repository.save(
      SavedProject(id: 'old', updatedAt: DateTime(2026, 1, 1), project: edited),
    );
    await repository.save(
      SavedProject(
        id: 'new',
        updatedAt: DateTime(2026, 2, 1),
        project: Project([fakeClip(id: 'x')]),
      ),
    );
    final cases = <String, String>{
      'not json': '{',
      'missing fields': '{"version": 1}',
      'newer version': '{"version": 99}',
      'invalid range':
          '{"version":1,"id":"r","updatedAt":"2026-01-01T00:00:00Z",'
          '"canvas":"square","clips":[{"id":"c","sourceUri":"u",'
          '"sourceDurationUs":10,"sourceAspectRatio":1,"startUs":5,"endUs":2,'
          '"limitStartUs":0,"limitEndUs":10}]}',
    };
    var n = 0;
    for (final content in cases.values) {
      await File('${directory.path}/bad${n++}.json').writeAsString(content);
    }
    // Saved before clips had sound settings.
    await File('${directory.path}/v1.json').writeAsString(
      '{"version":1,"id":"v1","updatedAt":"2025-01-01T00:00:00Z",'
      '"canvas":"square","clips":[{"id":"c","sourceUri":"u",'
      '"sourceDurationUs":10,"sourceAspectRatio":1,"startUs":0,"endUs":10,'
      '"limitStartUs":0,"limitEndUs":10}]}',
    );

    // Version 4: audios had no start and played back to back from 0.
    const audio =
        '"sourceUri":"u","sourceDurationUs":10,"sourceAspectRatio":1,'
        '"startUs":0,"endUs":10,"limitStartUs":0,"limitEndUs":10';
    await File('${directory.path}/v4.json').writeAsString(
      '{"version":4,"id":"v4","updatedAt":"2024-01-01T00:00:00Z",'
      '"canvas":"square","clips":[{"id":"c",$audio}],'
      '"audios":[{"id":"a1",$audio},{"id":"a2",$audio}]}',
    );

    final listed = await repository.list();
    expect(listed.map((p) => p.id), [
      'new',
      'old',
      'v1',
      'v4',
    ], reason: 'bad files skip');
    expect(listed.last.project.audios.map((a) => (a.id, a.timelineStartUs)), [
      ('a1', 0),
      ('a2', 10),
    ], reason: 'version 4 audios open back to back from 0');
    final restored = listed[1].project;
    expect(restored.canvas, CanvasFormat.portrait9x16);
    expect(
      restored.clips,
      edited.clips,
      reason: 'ranges, transforms, sound, pictures, fades, speed',
    );
    expect(
      (restored.clips[1].speed.rampInUs, restored.clips[1].speed.rampOutSpeed),
      (1000000, 0.5),
      reason: 'version 7 speed ramps',
    );
    expect(
      listed.last.project.clips.single.speed.rampInUs,
      0,
      reason: 'version 4: no ramps',
    );
    expect(restored.audios, edited.audios);
    expect(restored.overlays, edited.overlays, reason: 'version 6 overlays');
    expect(listed.last.project.overlays, isEmpty, reason: 'version 4: none');
    final clean = await Directory.systemTemp.createTemp('klipo_uris');
    addTearDown(() => clean.delete(recursive: true));
    final cleanRepository = ProjectRepository(() async => clean);
    await cleanRepository.save(
      SavedProject(id: 'p', updatedAt: DateTime(2026), project: edited),
    );
    expect(
      await cleanRepository.sourceUris(),
      containsAll(['content://sticker', 'content://p', 'content://m']),
      reason: 'picture overlays keep their read grant',
    );
    final v1 = listed[2].project;
    expect(
      (v1.videoMuted, v1.clips.single.volume, v1.audios.length),
      (false, 1.0, 0),
      reason: 'version 1 files open with the original sound and no audios',
    );

    // Speed ramps save their hold and transition; files without a transition
    // (version 7, 8) read the default one.
    final resumed = VisualClip(
      id: 'r',
      sourceUri: 'u',
      sourceDurationUs: SourceUs(10000000),
      startUs: SourceUs(0),
      endUs: SourceUs(10000000),
      speed: const ClipSpeed(
        rampInUs: 1000000,
        rampInSpeed: 2,
        rampInFadeUs: 400000,
      ),
    );
    final encoded = ProjectCodec.encode(
      SavedProject(
        id: 'r',
        updatedAt: DateTime(2026),
        project: Project([resumed]),
      ),
    );
    expect(encoded['version'], ProjectCodec.version);
    expect(
      ProjectCodec.decode(encoded).project.clips.single.speed.rampInFadeUs,
      400000,
    );
    final v7Clip = Map.of(
      (encoded['clips'] as List).single as Map<String, Object?>,
    )..remove('speedRampInFadeUs');
    final v7 = ProjectCodec.decode({
      ...encoded,
      'version': 7,
      'clips': [v7Clip],
    });
    expect(v7.project.clips.single.speed.rampInFadeUs, speedFadeUs);

    // Every kind of clip round-trips and keeps the file's shape: an audio also
    // writes the visual keys older versions require, a clip writes no audio
    // ones.
    final allKinds = Project(
      [fakeClip(id: 'v'), fakeClip(id: 'p', isImage: true)],
      CanvasFormat.original,
      false,
      [fakeAudio(id: 'm', name: 'Song', timelineStartUs: 2000000)],
    ).setFilter('v', 'warm').setAdjust('p', const ClipAdjust(contrast: 20));
    final kinds = ProjectCodec.encode(
      SavedProject(id: 'k', updatedAt: DateTime(2026), project: allKinds),
    );
    expect(ProjectCodec.decode(kinds).project, allKinds);
    final clipKeys = [
      for (final list in [kinds['clips'], kinds['audios']].cast<List>())
        for (final clip in list) (clip as Map<String, Object?>).keys.toSet(),
    ];
    const shared = {
      'id', 'sourceUri', 'sourceDurationUs', 'startUs', 'endUs', //
      'limitStartUs', 'limitEndUs', 'volume', 'sourceAspectRatio', 'transform',
    };
    expect(clipKeys[0], {...shared, 'filter'});
    expect(clipKeys[1], {...shared, 'image', 'adjust'});
    expect(clipKeys[2], {...shared, 'name', 'timelineStartUs'});

    await repository.delete('new');
    expect((await repository.list()).map((p) => p.id), ['old', 'v1', 'v4']);
    expect(
      () => repository.save(
        SavedProject(id: '../x', updatedAt: DateTime(2026), project: edited),
      ),
      throwsArgumentError,
      reason: 'ids cannot leave the directory',
    );
  });
}
