import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/engine/message_mapper.dart';
import 'package:klipo_mobile/editor/application/playback_plan.dart';
import 'package:klipo_mobile/editor/domain/clip.dart';
import 'package:klipo_mobile/editor/domain/canvas_format.dart';
import 'package:klipo_mobile/editor/domain/project.dart';
import 'package:klipo_mobile/editor/domain/project_edits.dart';

import '../../helpers/clip_faker.dart';

void main() {
  // Clip "a" shows [2s, 8s] of a 10 s source.
  VisualClip trimmed() => fakeClip(id: 'a', startUs: 2000000, endUs: 8000000);

  test('trimStart and trimEnd trim, recover and clamp to the source', () {
    final original = trimmed();
    final project = Project([original]);
    final cases = <String, (Project, int, int)>{
      'start inward': (
        project.trimStart('a', SourceUs(3000000)),
        3000000,
        8000000,
      ),
      'start outward recovers': (
        project.trimStart('a', SourceUs(500000)),
        500000,
        8000000,
      ),
      'start stops at source start': (
        project.trimStart('a', SourceUs(-9)),
        0,
        8000000,
      ),
      'start keeps the minimum length': (
        project.trimStart('a', SourceUs(9000000)),
        8000000 - minClipDurationUs,
        8000000,
      ),
      'end inward': (project.trimEnd('a', SourceUs(7000000)), 2000000, 7000000),
      'end outward recovers': (
        project.trimEnd('a', SourceUs(9500000)),
        2000000,
        9500000,
      ),
      'end stops at source end': (
        project.trimEnd('a', SourceUs(99000000)),
        2000000,
        10000000,
      ),
      'end keeps the minimum length': (
        project.trimEnd('a', SourceUs(0)),
        2000000,
        2000000 + minClipDurationUs,
      ),
    };
    for (final MapEntry(key: name, value: (result, start, end))
        in cases.entries) {
      expect(result.clips.single.startUs, start, reason: name);
      expect(result.clips.single.endUs, end, reason: name);
    }
    expect(
      identical(project.trimStart('missing', SourceUs(0)), project),
      isTrue,
    );
    expect(identical(project.trimEnd('a', SourceUs(8000000)), project), isTrue);
    expect(
      (original.startUs, original.endUs),
      (2000000, 8000000),
      reason: 'original untouched',
    );
  });

  test('splitAt cuts inside a clip and refuses edges', () {
    // Timeline: "a" = [0, 6s), "b" = [6s, 16s].
    final project = Project([trimmed(), fakeClip(id: 'b')]);
    final split = project.splitAt(TimelineUs(1500000), newId: () => 'a2');
    expect(split.clips.map((c) => c.id), ['a', 'a2', 'b']);
    expect((split.clips[0].startUs, split.clips[0].endUs), (2000000, 3500000));
    expect((split.clips[1].startUs, split.clips[1].endUs), (3500000, 8000000));
    expect(split.clips[1].sourceUri, split.clips[0].sourceUri);
    expect(split.durationUs, project.durationUs);
    expect(
      (split.clips[0].limitEndUs, split.clips[1].limitStartUs),
      (3500000, 3500000),
      reason: 'each part is bounded by the cut',
    );
    final regrown = split
        .trimEnd('a', SourceUs(9000000))
        .trimStart('a2', SourceUs(0));
    expect(
      (regrown.clips[0].endUs, regrown.clips[1].startUs),
      (3500000, 3500000),
      reason: 'trims cannot grow a part past the cut',
    );

    final noOps = <String, int>{
      'start of timeline': 0,
      'on the cut between clips': 6000000,
      'end of timeline': 16000000,
      'too close to a clip start': 6000000 + minClipDurationUs - 1,
      'too close to a clip end': 6000000 - minClipDurationUs + 1,
    };
    for (final MapEntry(key: name, value: position) in noOps.entries) {
      expect(
        identical(project.splitAt(TimelineUs(position)), project),
        isTrue,
        reason: name,
      );
    }
  });

  test('remove deletes a clip without leaving gaps', () {
    final project = Project([
      fakeClip(id: 'a'),
      fakeClip(id: 'b', startUs: 1000000, endUs: 4000000),
      fakeClip(id: 'c'),
    ]);
    final removed = project.remove('b');
    expect(removed.clips.map((c) => c.id), ['a', 'c']);
    expect(removed.durationUs, 20000000);
    expect(
      removed.locate(TimelineUs(10000000))?.clipIndex,
      1,
      reason: '"c" moved back',
    );
    expect(identical(project.remove('missing'), project), isTrue);
    final single = Project([fakeClip(id: 'only')]);
    expect(
      identical(single.remove('only'), single),
      isTrue,
      reason: 'last clip',
    );
  });

  test('sourceAt and positionOf keep a frame across trims', () {
    final first = fakeClip(id: 'a', endUs: 4000000);
    final second = fakeClip(id: 'b', startUs: 2000000, endUs: 8000000);
    final project = Project([first, second]);
    // 5 s on the timeline is 1 s into "b", i.e. its source at 3 s.
    final point = project.sourceAt(TimelineUs(5000000))!;
    expect((point.clipId, point.sourceUs), ('b', 3000000));

    final cases = <String, (Project, int?)>{
      'earlier clip trimmed: frame moves with it': (
        project.trimStart('a', SourceUs(1000000)),
        4000000,
      ),
      'own clip trimmed before the frame': (
        project.trimStart('b', SourceUs(2500000)),
        4500000,
      ),
      'frame trimmed away: closest kept frame': (
        project.trimStart('b', SourceUs(3500000)),
        4000000,
      ),
      'frame trimmed from the end: last frame': (
        project.trimEnd('b', SourceUs(2500000)),
        4499000,
      ),
      'clip removed': (project.remove('b'), null),
    };
    for (final MapEntry(key: name, value: (edited, expected))
        in cases.entries) {
      expect(edited.positionOf(point), expected, reason: name);
    }
  });

  test('edits keep the project canvas', () {
    final project = Project([fakeClip(id: 'a')], CanvasFormat.portrait9x16);
    final edited = <String, Project>{
      'trimStart': project.trimStart('a', SourceUs(1000000)),
      'trimEnd': project.trimEnd('a', SourceUs(9000000)),
      'splitAt': project.splitAt(TimelineUs(5000000), newId: () => 'b'),
    };
    for (final MapEntry(key: name, value: result) in edited.entries) {
      expect(result.canvas, CanvasFormat.portrait9x16, reason: name);
    }
  });

  test('append adds clips at the end', () {
    final first = fakeClip(id: 'a', endUs: 4000000);
    final project = Project([first], CanvasFormat.square);
    final added = [fakeClip(id: 'b'), fakeClip(id: 'c')];

    final appended = project.append(added);
    expect(appended.clips.map((c) => c.id), ['a', 'b', 'c']);
    expect(appended.durationUs, 24000000);
    expect(appended.canvas, CanvasFormat.square);
    expect(project.append([]).clips, project.clips);
  });

  test('setVolume changes the sound of one clip', () {
    final project = Project([fakeClip(id: 'a'), fakeClip(id: 'b')]);
    final cases = <String, (double, double)>{
      'lower': (0.4, 0.4),
      'zero silences': (0, 0),
      'louder is capped': (5, maxClipVolume),
      'never negative': (-1, 0),
    };
    for (final MapEntry(key: name, value: (requested, expected))
        in cases.entries) {
      final edited = project.setVolume('a', requested);
      expect(edited.clips.first.volume, expected, reason: name);
      expect(edited.clips.last, project.clips.last, reason: '$name: b intact');
    }
    expect(
      identical(project.setVolume('a', 1), project),
      isTrue,
      reason: 'no change returns the same project',
    );
  });

  test('audio edits change only the audio row', () {
    // Video: one 10 s clip. Audios: m [0, 6s) then n [6s, 10s).
    final project = Project([fakeClip(id: 'v')]).appendAudios([
      fakeAudio(id: 'm', sourceDurationUs: 6000000, name: 'Song'),
      fakeAudio(id: 'n', sourceDurationUs: 4000000),
    ]);
    final cases = <String, (Project, List<(String, int, int)>)>{
      'split cuts the audio under the position': (
        project.splitAudioAt(TimelineUs(2000000), newId: () => 'm2'),
        [('m', 0, 2000000), ('m2', 2000000, 6000000), ('n', 0, 4000000)],
      ),
      'split on a cut does nothing': (
        project.splitAudioAt(TimelineUs(6000000)),
        [('m', 0, 6000000), ('n', 0, 4000000)],
      ),
      'trim works on audios': (
        project.trimEnd('m', SourceUs(3000000)),
        [('m', 0, 3000000), ('n', 0, 4000000)],
      ),
      'every audio can be removed': (project.remove('m').remove('n'), []),
    };
    for (final MapEntry(key: name, value: (edited, expected))
        in cases.entries) {
      expect(
        edited.audios.map((a) => (a.id, a.startUs, a.endUs)),
        expected,
        reason: name,
      );
      expect(edited.clips, project.clips, reason: '$name: video intact');
    }
    final louder = project.setVolume('n', 1.5);
    expect(louder.audios.last.volume, 1.5);
    expect(louder.audios.first.name, 'Song');
    expect(project.remove('v'), same(project), reason: 'last video stays');
  });

  test('audios sit at their start; edits leave gaps and push as needed', () {
    // Audios of 3 s each: a [0,3), b [3,6), c [8,11) after moving it.
    final project = Project([fakeClip(id: 'v')])
        .appendAudios([
          for (final id in ['a', 'b', 'c'])
            fakeAudio(id: id, sourceDurationUs: 3000000),
        ])
        .moveAudio('c', TimelineUs(8000000));
    List<(String, int)> row(Project p) => [
      for (final a in p.audios) (a.id, a.timelineStartUs.us),
    ];
    expect(row(project), [('a', 0), ('b', 3000000), ('c', 8000000)]);
    expect(project.audiosDurationUs, 11000000);
    expect(project.audioStartUs(2), 8000000);

    final cases = <String, (Project, List<(String, int)>)>{
      'remove leaves a gap': (project.remove('b'), [('a', 0), ('c', 8000000)]),
      'move into free space moves nothing else': (
        project.moveAudio('b', TimelineUs(5000000)),
        [('a', 0), ('b', 5000000), ('c', 8000000)],
      ),
      'move pushing a neighbour cascades only as far as it touches': (
        project.moveAudio('a', TimelineUs(6000000)),
        [('b', 3000000), ('a', 6000000), ('c', 9000000)],
      ),
      'move past the end is free': (
        project.moveAudio('c', TimelineUs(20000000)),
        [('a', 0), ('b', 3000000), ('c', 20000000)],
      ),
      'move before 0 cuts what hangs off, pushing what it reaches': (
        project.moveAudio('b', TimelineUs(-1000000)),
        [('b', 0), ('a', 2000000), ('c', 8000000)],
      ),
      'move before 0 keeps 0.5 s after 0': (
        project.moveAudio('b', TimelineUs(-5000000)),
        [('b', 0), ('a', 500000), ('c', 8000000)],
      ),
      'move inside the previous piece goes to its end': (
        project.moveAudio('c', TimelineUs(4000000)),
        [('a', 0), ('b', 3000000), ('c', 6000000)],
      ),
      'move before the next pushes it, the rest stay': (
        project.moveAudio('a', TimelineUs(2000000)),
        [('a', 2000000), ('b', 5000000), ('c', 8000000)],
      ),
      'duplicate pushes what follows just as needed': (
        project.duplicate('b', newId: () => 'b2'),
        [('a', 0), ('b', 3000000), ('b2', 6000000), ('c', 9000000)],
      ),
      'duplicate into free space moves nothing': (
        project.duplicate('c', newId: () => 'c2'),
        [('a', 0), ('b', 3000000), ('c', 8000000), ('c2', 11000000)],
      ),
      'split puts the second part where the first ends': (
        project.splitAudioAt(TimelineUs(9000000), newId: () => 'c2'),
        [('a', 0), ('b', 3000000), ('c', 8000000), ('c2', 9000000)],
      ),
      'split on a gap does nothing': (
        project.splitAudioAt(TimelineUs(7000000)),
        row(project),
      ),
      'trim start keeps the right end': (
        project.trimStart('c', SourceUs(1000000)),
        [('a', 0), ('b', 3000000), ('c', 9000000)],
      ),
      'trim start recovers up to the previous end': (
        project.trimStart('c', SourceUs(1000000)).trimStart('c', SourceUs(0)),
        [('a', 0), ('b', 3000000), ('c', 8000000)],
      ),
      'replace keeps the start (a shorter file leaves a gap)': (
        project.replaceSource(
          'b',
          fakeClip(id: 'x', sourceDurationUs: 2000000),
        ),
        [('a', 0), ('b', 3000000), ('c', 8000000)],
      ),
    };
    for (final MapEntry(key: name, value: (edited, expected))
        in cases.entries) {
      expect(row(edited), expected, reason: name);
      expect(edited.clips, project.clips, reason: '$name: video intact');
    }

    // Released before 0, the part that hung off is gone: sliding it back
    // right does not bring it back, and its duration shows what is left.
    final back = project
        .moveAudio('a', TimelineUs(-2000000))
        .moveAudio('a', TimelineUs(0));
    expect(back.audios.first.durationUs, 1000000);
    expect(back.audios.first.startUs, 2000000);

    // Trims stop at the neighbours: b ends where c starts.
    final blocked = project.moveAudio('c', TimelineUs(6000000));
    expect(
      blocked.trimEnd('b', SourceUs(1000000)).audios[1].durationUs,
      1000000,
    );
    expect(
      blocked
          .trimEnd('b', SourceUs(1000000))
          .trimEnd('b', SourceUs(3000000))
          .audios[1]
          .endUs,
      3000000,
    );
    final shortened = project
        .trimEnd('b', SourceUs(1000000))
        .moveAudio('c', TimelineUs(4000000));
    expect(
      shortened.trimEnd('b', SourceUs(3000000)).audios[1].durationUs,
      1000000,
      reason: 'the end cannot pass the next start',
    );
    expect(blocked.trimStart('c', SourceUs(-1000000)), same(blocked));
    expect(
      project
          .splitAudioAt(TimelineUs(1000000), newId: () => 'a2')
          .trimEnd('a', SourceUs(3000000))
          .audios
          .first
          .endUs,
      1000000,
      reason: 'a split part cannot recover past the cut',
    );
    expect(project.locateAudio(TimelineUs(7000000)), isNull, reason: 'a gap');
    expect(project.locateAudio(TimelineUs(9000000))?.clipIndex, 2);
  });

  test('fades fit the clip and stay at its edges', () {
    // A 10 s video and a 3 s picture.
    final project = Project([
      fakeClip(id: 'v'),
      fakeClip(id: 'p', isImage: true),
    ]).setFades('v', fadeInUs: 4000000, fadeOutUs: 4000000);
    final cases = <String, (Project, String, (int, int))>{
      'fades are kept': (project, 'v', (4000000, 4000000)),
      'a fade never passes the other': (
        project.setFades('v', fadeOutUs: 9000000),
        'v',
        (4000000, 6000000),
      ),
      'a trim shortens both fades alike': (
        project.trimEnd('v', SourceUs(4000000)),
        'v',
        (2000000, 2000000),
      ),
      'the first piece keeps the fade in': (
        project.splitAt(TimelineUs(5000000), newId: () => 'v2'),
        'v',
        (4000000, 0),
      ),
      'the second piece keeps the fade out': (
        project.splitAt(TimelineUs(5000000), newId: () => 'v2'),
        'v2',
        (0, 4000000),
      ),
    };
    for (final MapEntry(key: name, value: (edited, id, expected))
        in cases.entries) {
      final clip = edited.findClip(id)!;
      expect((clip.fades.inUs, clip.fades.outUs), expected, reason: name);
    }

    // Pieces of a picture can still be stretched, unlike a video's.
    final split = project.splitAt(TimelineUs(11000000), newId: () => 'p2');
    expect(
      [
        for (final clip in split.clips.skip(1))
          (clip.isImage, clip.limitStartUs, clip.limitEndUs),
      ],
      [(true, 0, maxImageDuration.us), (true, 0, maxImageDuration.us)],
    );
    expect(
      split.trimEnd('p', SourceUs(20000000)).clips[1].durationUs,
      20000000,
    );
  });

  test('speed, duplicate and move rearrange the strip', () {
    // A 10 s video, a 3 s picture and a 4 s video.
    final project = Project([
      fakeClip(id: 'a'),
      fakeClip(id: 'p', isImage: true),
      fakeClip(id: 'b', sourceDurationUs: 4000000),
    ]);
    String strip(Project p) => p.clips.map((c) => c.id).join();

    final fast = project.setSpeed('a', 2);
    expect(
      (fast.clips.first.durationUs, fast.clips.first.endUs, fast.durationUs),
      (5000000, 10000000, 12000000),
      reason: 'a faster clip lasts less and keeps its source range',
    );
    expect(project.setSpeed('p', 2), same(project), reason: 'pictures');
    expect(project.setSpeed('a', 9).clips.first.speed.base, maxClipSpeed);
    expect(
      fast
          .splitAt(TimelineUs(2000000), newId: () => 'a2')
          .clips
          .take(2)
          .map((c) => (c.startUs, c.endUs, c.durationUs)),
      [(0, 4000000, 2000000), (4000000, 10000000, 3000000)],
      reason: '2 s of a 2x clip are 4 s of its source',
    );
    expect(
      fast.positionOf(fast.sourceAt(TimelineUs(3000000))!),
      3000000,
      reason: 'source points round trip through the speed',
    );

    // At 0.25x a trim may keep 100 ms of the timeline, but never less than
    // 100 ms of the source, so a faster speed cannot go below 100 ms either.
    final short = project
        .setSpeed('a', 0.25)
        .trimEnd('a', SourceUs(0))
        .setSpeedOfAll(maxClipSpeed);
    expect(
      (short.clips.first.sourceSpanUs, short.clips.first.durationUs),
      (minClipDurationUs, minClipDurationUs),
      reason: 'a short clip is only sped up while it lasts 100 ms',
    );

    final all = project.setSpeedOfAll(0.5);
    expect(
      [for (final c in all.clips) c.speed.base],
      [0.5, 1.0, 0.5],
      reason: 'every video, not pictures',
    );
    expect((all.commonSpeed, fast.commonSpeed), (0.5, null));

    final copied = project.duplicate('p', newId: () => 'q');
    expect(strip(copied), 'apqb');
    expect(copied.clips[2].isImage, isTrue);

    final cases = <String, (Project, String)>{
      'to the start': (project.moveClip('b', 0), 'bap'),
      'to the end': (project.moveClip('a', 2), 'pba'),
      'past the end is clamped': (project.moveClip('a', 9), 'pba'),
      'same place does nothing': (project.moveClip('p', 1), 'apb'),
    };
    for (final MapEntry(key: name, value: (moved, expected)) in cases.entries) {
      expect(strip(moved), expected, reason: name);
    }
    expect(project.moveClip('p', 1), same(project));
  });

  test('replaceSource relinks a clip and keeps its edits', () {
    // "a" shows [2s, 8s] of a 10 s video at 2x, with volume and fades.
    final edited = Project([trimmed(), fakeClip(id: 'b')])
        .setSpeed('a', 2)
        .setVolume('a', 0.5)
        .setFades('a', fadeInUs: 500000, fadeOutUs: 500000)
        .setTransition('a', const ClipTransition.fadeBlack(1000000));
    VisualClip video(int durationUs) =>
        fakeClip(id: 'new', sourceUri: 'moved', sourceDurationUs: durationUs);

    // (source, expected (start, end, speed, length on the timeline)).
    final cases = <String, (Clip, (int, int, double, int))>{
      'the same file moved keeps the trim': (
        video(10000000),
        (2000000, 8000000, 2.0, 3000000),
      ),
      'a longer video keeps the length from the same point': (
        video(20000000),
        (2000000, 8000000, 2.0, 3000000),
      ),
      'a video too short from that point starts at 0': (
        video(7000000),
        (0, 6000000, 2.0, 3000000),
      ),
      'a shorter video makes the clip shorter': (
        video(4000000),
        (0, 4000000, 2.0, 2000000),
      ),
      'a picture keeps the length at its own speed': (
        fakeClip(id: 'new', sourceUri: 'moved', isImage: true),
        (0, 3000000, 1.0, 3000000),
      ),
    };
    for (final MapEntry(key: name, value: (source, expected))
        in cases.entries) {
      final clip = edited.replaceSource('a', source).clips.first;
      expect(
        (clip.startUs, clip.endUs, clip.speed.base, clip.durationUs),
        expected,
        reason: name,
      );
      expect(
        (clip.id, clip.sourceUri, clip.volume, clip.isImage),
        ('a', 'moved', 0.5, isStillImage(source)),
        reason: '$name: same clip, new file, same volume',
      );
      expect(clip.fades.inUs + clip.fades.outUs <= clip.durationUs.us, isTrue);
      if (!isStillImage(source)) {
        expect(
          clip.transition,
          const ClipTransition.fadeBlack(1000000),
          reason: '$name: the transition stays',
        );
      }
    }
    expect(
      edited.replaceSource('b', video(4000000)).clips.first,
      edited.clips.first,
      reason: 'other clips are untouched',
    );
    expect(edited.replaceSource('missing', video(1)), same(edited));

    // An audio showing [1s, 4s] of a 5 s song, relinked or swapped.
    final withAudio = edited.copyWith(
      audios: [fakeAudio(id: 's', startUs: 1000000, endUs: 4000000)],
    );
    AudioClip song(int durationUs) => fakeAudio(
      id: 'new',
      sourceUri: 'song',
      sourceDurationUs: durationUs,
      name: 'Tema',
    );
    final audioCases = <String, (Clip, (int, int))>{
      'the same song moved keeps the trim': (
        song(10000000),
        (1000000, 4000000),
      ),
      'another song keeps the length from the same point': (
        song(20000000),
        (1000000, 4000000),
      ),
    };
    for (final MapEntry(key: name, value: (source, expected))
        in audioCases.entries) {
      final replaced = withAudio.replaceSource('s', source);
      final audio = replaced.audios.single;
      expect((audio.startUs, audio.endUs), expected, reason: name);
      expect(
        (audio.id, audio.sourceUri, audio.name),
        ('s', 'song', 'Tema'),
        reason: '$name: same audio, new file and name',
      );
      expect(replaced.clips, withAudio.clips, reason: '$name: clips');
    }
  });

  test('speed ramps are clamped and follow splits, trims and speed', () {
    // 10 s at 2x with effects of 2 s at 1x (and 1 s transitions) at both
    // ends: 7.5 s on the timeline.
    final project = Project([fakeClip(id: 'a')])
        .setSpeed('a', 2)
        .setSpeedRamps('a', inUs: 2000000, outUs: 2000000);
    Clip clip(Project p, String id) => p.findClip(id)!;
    expect(clip(project, 'a').durationUs, 7500000);

    // The sheet's limits (speedRampLimits) are exactly what setSpeedRamps
    // clamps to, for a plain clip, a ramped one and one whose ramp starts
    // from another speed.
    final plain = Project([fakeClip(id: 'p')]);
    for (final (name, base) in [
      ('plain 1x', plain),
      ('2x body', plain.setSpeed('p', 2)),
      ('ramped', plain.setSpeedRamps('p', inUs: 1000000, outUs: 1000000)),
    ]) {
      final limits = speedRampLimits(base.findClip('p')!);
      final huge = base.setSpeedRamps('p', outUs: 99000000).findClip('p')!;
      expect(huge.speed.rampOutUs, limits.maxOutUs, reason: '$name: out');
      final hugeIn = base.setSpeedRamps('p', inUs: 99000000).findClip('p')!;
      expect(hugeIn.speed.rampInUs, limits.maxInUs, reason: '$name: in');
    }

    final split = project.splitAt(TimelineUs(3500000), newId: () => 'b');
    final inRampIn = project.splitAt(TimelineUs(1000000), newId: () => 'b');
    final inRampOut = project.splitAt(TimelineUs(5000000), newId: () => 'b');
    // Cut inside the 1 s speed fade after the 2 s hold: the second part keeps
    // only the rest of the fade, from the speed of the cut.
    final inFade = project.splitAt(TimelineUs(2500000), newId: () => 'b');
    int milli(double speed) => (speed * 1000).round();
    final cases = <String, (int actual, int expected)>{
      'editing the end keeps the speed of a fade left by a split': (
        milli(
          clip(
            inFade.setSpeedRamps('b', outUs: 1000000),
            'b',
          ).speed.rampInSpeed,
        ),
        milli(clip(inFade, 'b').speed.rampInSpeed),
      ),
      // 10 s of source minus what the ramp out uses (1.5 + 2 s), at 1x.
      'a ramp too long is clamped': (
        clip(project.setSpeedRamps('a', inUs: 99000000), 'a').speed.rampInUs,
        6500000,
      ),
      'split: the first part keeps the ramp in': (
        clip(split, 'a').speed.rampInUs,
        2000000,
      ),
      'split: the first part loses the ramp out': (
        clip(split, 'a').speed.rampOutUs,
        0,
      ),
      'split: the second part keeps the ramp out': (
        clip(split, 'b').speed.rampOutUs,
        2000000,
      ),
      'split: the second part loses the ramp in': (
        clip(split, 'b').speed.rampInUs,
        0,
      ),
      'a trim shrinks ramps that no longer fit': (
        clip(project.trimEnd('a', SourceUs(3000000)), 'a').speed.rampInUs,
        1500000,
      ),
      'the general speed plays outside the effects': (
        clip(project.setSpeed('a', 1), 'a').durationUs.us,
        10000000,
      ),
      'a ramp out speed is kept': (
        (clip(
                  project.setSpeedRamps('a', outSpeed: 0.5),
                  'a',
                ).speed.rampOutSpeed *
                100)
            .round(),
        50,
      ),
      'a new ramp works at 1x and defaults to 2x': (
        (clip(
                  Project([fakeClip(id: 'a')])
                      .setSpeedRamps('a', inUs: 1000000),
                  'a',
                ).speed.rampInSpeed *
                10)
            .round(),
        20,
      ),
      'a new ramp out also defaults to 2x': (
        (clip(
                  Project([fakeClip(id: 'a')])
                      .setSpeedRamps('a', outUs: 1000000),
                  'a',
                ).speed.rampOutSpeed *
                10)
            .round(),
        20,
      ),
      'a ramp that would shrink the clip below the minimum is ignored': (
        Project([fakeClip(id: 'a', endUs: 150000)])
            .setSpeedRamps('a', inUs: 100000, inSpeed: 4)
            .clips
            .first
            .durationUs
            .us,
        150000,
      ),
      'a split keeps the body speed in the second part': (
        (clip(split, 'b').speed.base * 10).round(),
        20,
      ),
      // Cut 1 s into the 2 s hold at 1x: the first part keeps that stretch.
      'a cut inside the hold keeps the speed in the first part': (
        (clip(inRampIn, 'a').speed.rampInSpeed * 10).round(),
        10,
      ),
      'a cut inside the hold keeps its stretch length': (
        clip(inRampIn, 'a').durationUs.us,
        1000000,
      ),
      // The second part carries on the rest of the hold and the transition.
      'a cut inside the hold leaves the rest of it to the second part': (
        clip(inRampIn, 'b').speed.rampInUs,
        1000000,
      ),
      'a cut inside the hold keeps the whole transition': (
        clip(inRampIn, 'b').speed.rampInFadeUs,
        1000000,
      ),
      'a cut inside the hold keeps the total length': (
        ((clip(inRampIn, 'a').durationUs.us +
                    clip(inRampIn, 'b').durationUs.us) /
                1000)
            .round(),
        7500,
      ),
      // Cut 0.5 s into the 1 s transition out (2x to 1x): both parts follow
      // the curve, so the total length does not change.
      'a cut inside the ramp out keeps the total length': (
        ((clip(inRampOut, 'a').durationUs.us +
                    clip(inRampOut, 'b').durationUs.us) /
                1000)
            .round(),
        7500,
      ),
      'a cut inside the ramp out starts the second part at the speed there': (
        (clip(inRampOut, 'b').speed.base * 10).round(),
        15,
      ),
      'a copy keeps the ramps': (
        clip(project.duplicate('a', newId: () => 'c'), 'c').speed.rampOutUs,
        2000000,
      ),
    };
    for (final entry in cases.entries) {
      expect(entry.value.$1, entry.value.$2, reason: entry.key);
    }
  });

  test(
    'filters are set per clip or for all and follow split and duplicate',
    () {
      final project = Project([fakeClip(id: 'a'), fakeClip(id: 'b')]);
      List<String?> filters(Project p) => [for (final c in p.clips) c.filter];

      final one = project.setFilter('a', 'bw_1');
      expect(filters(one), ['bw_1', null]);
      expect(filters(one.setFilter('a', null)), [null, null]);
      expect(filters(project.setFilterOfAll('mood_2')), ['mood_2', 'mood_2']);
      expect(project.setFilter('missing', 'bw_1'), project);

      final split = one.splitAt(TimelineUs(4000000), newId: () => 'a2');
      expect(filters(split), ['bw_1', 'bw_1', null]);
      expect(filters(one.duplicate('a', newId: () => 'a3')), [
        'bw_1',
        'bw_1',
        null,
      ]);

      // Parts of a split keep playing as one item only with the same filter.
      expect(PlaybackPlan.of(split).items, hasLength(2));
      final differing = split.setFilter('a2', 'bw_2');
      expect(PlaybackPlan.of(differing).items, hasLength(3));
      expect(
        clipMessageOf(PlaybackPlan.of(differing).items[1]).lutAsset,
        'assets/filters/luts/bw_2.png',
      );
    },
  );

  test(
    'adjustments are set per clip or for all and follow split and duplicate',
    () {
      final project = Project([fakeClip(id: 'a'), fakeClip(id: 'b')]);
      const warm = ClipAdjust(brightness: 20, temperature: 40, vignette: 30);
      List<ClipAdjust> adjusts(Project p) => [
        for (final c in p.clips) c.adjust,
      ];

      final one = project.setAdjust('a', warm);
      expect(adjusts(one), [warm, ClipAdjust.neutral]);
      expect(adjusts(one.setAdjust('a', ClipAdjust.neutral)), [
        ClipAdjust.neutral,
        ClipAdjust.neutral,
      ]);
      expect(adjusts(project.setAdjustOfAll(warm)), [warm, warm]);
      expect(project.setAdjustOfAll(ClipAdjust.neutral), project);
      expect(project.setAdjust('missing', warm), project);
      expect(warm.copyWith(contrast: 900, vignette: -4).contrast, 100);
      expect(warm.copyWith(vignette: -4).vignette, 0);

      final split = one.splitAt(TimelineUs(4000000), newId: () => 'a2');
      expect(adjusts(split), [warm, warm, ClipAdjust.neutral]);
      expect(adjusts(one.duplicate('a', newId: () => 'a3')), [
        warm,
        warm,
        ClipAdjust.neutral,
      ]);

      // Parts of a split keep playing as one item only with the same
      // adjustments; each item sends its own to the engine.
      expect(PlaybackPlan.of(split).items, hasLength(2));
      final differing = split.setAdjust('a2', const ClipAdjust(contrast: -10));
      final plan = PlaybackPlan.of(differing);
      expect(plan.items, hasLength(3));
      expect(clipMessageOf(plan.items[1]).adjust?.contrast, -10);
      expect(clipMessageOf(plan.items[0]).adjust?.vignette, 30);
      // Only the adjustments differ: the player needs no reload.
      final tweaked = PlaybackPlan.of(
        differing.setAdjust('a2', const ClipAdjust(contrast: 5)),
      );
      expect(plan.sameRangesAs(tweaked), isTrue);
      expect(plan.sameAspect(LiveAspect.adjusts, tweaked), isFalse);
    },
  );

  test(
    'a fade-to-black transition is clamped, plays as fades and follows edits',
    () {
      // "a" and "b" are 10 s each, "short" is 1 s, "c" closes the strip.
      final project = Project([
        fakeClip(id: 'a'),
        fakeClip(id: 'b'),
        fakeClip(id: 'short', endUs: 1000000),
        fakeClip(id: 'c'),
      ]);
      int? durationOf(Project p, String id) =>
          p.clips.firstWhere((c) => c.id == id).transition?.durationUs;

      final set = <String, (Project, int?)>{
        'kept': (
          project.setTransition('a', const ClipTransition.fadeBlack(1000000)),
          1000000,
        ),
        'capped at 5 s': (
          project.setTransition('a', const ClipTransition.fadeBlack(9000000)),
          maxTransitionUs,
        ),
        'raised to the minimum': (
          project.setTransition('a', const ClipTransition.fadeBlack(1)),
          minTransitionUs,
        ),
        'capped by the shorter clip': (
          project.setTransition('b', const ClipTransition.fadeBlack(2000000)),
          1000000,
        ),
        // "short" (1 s) gives 0.6 s of its start to the transition from "b".
        'capped by the other end': (
          project
              .setTransition('b', const ClipTransition.fadeBlack(600000))
              .setTransition('short', const ClipTransition.fadeBlack(2000000)),
          400000,
        ),
        'removed': (
          project
              .setTransition('a', const ClipTransition.fadeBlack(1000000))
              .setTransition('a', null),
          null,
        ),
      };
      for (final MapEntry(key: name, value: (edited, expected))
          in set.entries) {
        expect(
          durationOf(edited, switch (name) {
            'capped by the shorter clip' => 'b',
            'capped by the other end' => 'short',
            _ => 'a',
          }),
          expected,
          reason: name,
        );
      }
      expect(
        durationOf(
          project.setTransition('c', const ClipTransition.fadeBlack(1000000)),
          'c',
        ),
        isNull,
        reason: 'the last clip has none',
      );

      // Fades played: at least the transition on each side of the cut,
      // never below the user's own fades, which stay stored unchanged.
      final withOwn = project
          .setFades('a', fadeOutUs: 800000)
          .setFades('b', fadeInUs: 100000)
          .setTransition('a', const ClipTransition.fadeBlack(1000000));
      (int, int) fades(Project p, int i) =>
          (p.effectiveFadesAt(i).inUs, p.effectiveFadesAt(i).outUs);
      expect(fades(withOwn, 0), (0, 1000000), reason: 'the whole on the left');
      expect(fades(withOwn, 1), (
        1000000,
        0,
      ), reason: 'and the whole on the next clip');
      expect(
        withOwn.clips[1].fades.inUs,
        100000,
        reason: 'stored fades untouched',
      );
      final items = PlaybackPlan.forExport(withOwn).items;
      expect(
        (clipMessageOf(items[1]).fadeInUs, clipMessageOf(items[0]).fadeOutUs),
        (1000000, 1000000),
      );

      // A change of transition or fades alone never changes the played ranges.
      final base = PlaybackPlan.of(project);
      for (final edited in [
        withOwn,
        project.setFades('b', fadeOutUs: 300000),
      ]) {
        final plan = PlaybackPlan.of(edited);
        expect(plan.sameRangesAs(base), isTrue);
        expect(plan.sameAspect(LiveAspect.fades, base), isFalse);
      }

      // Structure edits drop the junctions they touch.
      final linked = project
          .setTransition('a', const ClipTransition.fadeBlack(1000000))
          .setTransition('b', const ClipTransition.fadeBlack(500000));
      final split = linked.splitAt(TimelineUs(4000000), newId: () => 'a2');
      expect(
        (durationOf(split, 'a'), durationOf(split, 'a2')),
        (null, 1000000),
        reason: 'split',
      );
      expect(
        (
          durationOf(linked.remove('b'), 'a'),
          durationOf(linked.remove('a'), 'b'),
        ),
        (null, 500000),
        reason: 'remove',
      );
      final copy = linked.duplicate('a', newId: () => 'a2');
      expect(
        (durationOf(copy, 'a'), durationOf(copy, 'a2')),
        (null, 1000000),
        reason: 'duplicate',
      );
      // [b, short, a, c]: "b" still meets "short", the rest meet new clips.
      final moved = linked.moveClip('a', 2);
      expect(moved.clips.map((c) => c.transition?.durationUs), [
        500000,
        null,
        null,
        null,
      ], reason: 'move');
    },
  );

  test('zoom and blur transitions play as spans, not fades, and apply live', () {
    final project = Project([
      fakeClip(id: 'a'),
      fakeClip(id: 'b'),
      fakeClip(id: 'c'),
    ]);
    // transition on "a", then (zoom, blur) spans of clips a, b, c as (in, out).
    final cases =
        <String, (ClipTransition, List<(int, int)>, List<(int, int)>)>{
          'zoom': (
            const ClipTransition.zoom(1000000),
            [(0, 1000000), (1000000, 0), (0, 0)],
            [(0, 0), (0, 0), (0, 0)],
          ),
          'zoom out': (
            const ClipTransition.zoomOut(1000000),
            [(0, 1000000), (1000000, 0), (0, 0)],
            [(0, 0), (0, 0), (0, 0)],
          ),
          'blur': (
            const ClipTransition.blur(600000),
            [(0, 0), (0, 0), (0, 0)],
            [(0, 600000), (600000, 0), (0, 0)],
          ),
          'fade to black stays a fade': (
            const ClipTransition.fadeBlack(1000000),
            [(0, 0), (0, 0), (0, 0)],
            [(0, 0), (0, 0), (0, 0)],
          ),
        };
    for (final MapEntry(key: name, value: (transition, zoom, blur))
        in cases.entries) {
      final edited = project.setTransition('a', transition);
      (int, int) pair(ClipFades f) => (f.inUs, f.outUs);
      final spans = edited.transitionSpans;
      expect(spans.map((s) => (s.zoom.inUs, s.zoom.outUs)), zoom, reason: name);
      expect(spans.map((s) => pair(s.blur)), blur, reason: name);
      expect(
        pair(edited.effectiveFadesAt(0)),
        transition.type == TransitionType.fadeBlack ? (0, 1000000) : (0, 0),
        reason: '$name: fades',
      );
      // Spans reach the engine message and change without a reload.
      final plan = PlaybackPlan.of(edited);
      final base = PlaybackPlan.of(project);
      expect(plan.sameRangesAs(base), isTrue, reason: name);
      expect(
        plan.sameAspect(LiveAspect.spans, base),
        transition.type == TransitionType.fadeBlack,
      );
      final message = clipMessageOf(PlaybackPlan.forExport(edited).items[0]);
      expect((message.zoomOutUs, message.blurOutUs), (zoom[0].$2, blur[0].$2));
    }
  });

  test('a clip\'s own zoom plays at its ends, a zoom transition wins', () {
    final project = Project([fakeClip(id: 'a'), fakeClip(id: 'b')]);
    // Each case edits the project; expected zoom of clip "a" and "b" as
    // (inUs, inScale, outUs, outScale).
    (int, double, int, double) shown(Project p, int i) {
      final z = p.transitionSpansAt(i).zoom;
      return (z.inUs, z.inScale, z.outUs, z.outScale);
    }

    final cases =
        <
          String,
          (Project, (int, double, int, double), (int, double, int, double))
        >{
          'zoom in at the start, zoom out at the end': (
            project
                .setZoom('a', inUs: 1000000, inScale: zoomInStartScale)
                .setZoom('a', outUs: 500000, outScale: zoomOutEndScale),
            (1000000, 0.6, 500000, 0.6),
            (0, 1, 0, 1),
          ),
          'a length of 0 drops the scale': (
            project
                .setZoom('a', inUs: 1000000, inScale: zoomOutStartScale)
                .setZoom('a', inUs: 0),
            (0, 1, 0, 1),
            (0, 1, 0, 1),
          ),
          'zoom transition wins at the cut': (
            project
                .setZoom('a', outUs: 2000000, outScale: zoomOutEndScale)
                .setZoom('b', inUs: 2000000, inScale: zoomInStartScale)
                .setTransition('a', const ClipTransition.zoom(1000000)),
            (0, 1, 1000000, 1.4),
            (1000000, 1.4, 0, 1),
          ),
          'zoom out transition wins at the cut': (
            project
                .setZoom('a', outUs: 2000000, outScale: zoomInEndScale)
                .setTransition('a', const ClipTransition.zoomOut(1000000)),
            (0, 1, 1000000, 0.6),
            (1000000, 0.6, 0, 1),
          ),
        };
    for (final MapEntry(key: name, value: (edited, first, second))
        in cases.entries) {
      expect(shown(edited, 0), first, reason: '$name: a');
      expect(shown(edited, 1), second, reason: '$name: b');
      final message = clipMessageOf(PlaybackPlan.forExport(edited).items[0]);
      expect(
        (message.zoomInUs, message.zoomInScale, message.zoomOutUs),
        (first.$1, first.$2, first.$3),
        reason: '$name: message',
      );
    }

    // A split keeps the zoom in on the first half and the zoom out on the
    // second; a shorter clip shortens them.
    final zoomed = Project([fakeClip(id: 'a')])
        .setZoom('a', inUs: 1000000, inScale: zoomInStartScale)
        .setZoom('a', outUs: 1000000, outScale: zoomOutEndScale);
    final split = zoomed.splitAt(TimelineUs(5000000), newId: () => 'b');
    expect(split.clips.map((c) => (c.zoom.inUs, c.zoom.outUs)), [
      (1000000, 0),
      (0, 1000000),
    ]);
  });
}
