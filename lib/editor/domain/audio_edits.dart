import 'dart:math' as math;

import 'clip.dart';
import 'project.dart';
import 'project_edit_support.dart';

/// Part of an audio that stays after 0 when it is slid before the start, so
/// it can still be seen and grabbed.
const minVisibleAudioUs = 500000;

/// [audio] without what hangs before 0 of the timeline: it starts at 0, from
/// the source time shown there, at the speed it has there (see
/// [ClipSpeed.tailFrom]), with no fade in. Unchanged when nothing hangs.
AudioClip audioFromZero(AudioClip audio) {
  final hiddenUs = -audio.timelineStartUs;
  if (hiddenUs <= 0) return audio;
  return audio.copyWith(
    startUs: audio.startUs + audio.sourceOffset(hiddenUs),
    speed: audio.speed.tailFrom(hiddenUs, audio.endUs - audio.startUs),
    fades: audio.fades.copyWith(inUs: 0),
    timelineStartUs: 0,
  );
}

/// Placement of audios on the timeline.
extension AudioEdits on Project {
  /// Earliest timeline start of an audio of [durationUs]: it may hang before
  /// 0, keeping [minVisibleAudioUs] (or all of it, if shorter) after 0.
  static int minStartUs(int durationUs) =>
      math.min(0, minVisibleAudioUs - durationUs);

  /// Moves audio [audioId] to start at [startUs] of the timeline, at the
  /// earliest [minStartUs]: the part before 0 is cut off (see
  /// [audioFromZero]); trimming its start back recovers it. A piece that would start inside the
  /// previous audio goes to its end; the audios it overlaps move right just
  /// past it, in cascade, the others stay.
  Project moveAudio(String audioId, int startUs) {
    final index = indexOfAudio(audioId);
    if (index < 0) return this;
    final rest = [...audios.take(index), ...audios.skip(index + 1)];
    final audio = audios[index];
    final moved = audioFromZero(
      audio.copyWith(
        timelineStartUs: math.max(minStartUs(audio.durationUs), startUs),
      ),
    );
    final placed = placeAudio(rest, moved, relocate: true);
    final edited = copyWith(audios: placed);
    return edited == this ? this : edited;
  }

  /// Adds [newAudios] one after another from the end of the last audio.
  Project appendAudios(List<AudioClip> newAudios) {
    var endUs = audiosDurationUs;
    final placed = <AudioClip>[];
    for (final audio in newAudios) {
      placed.add(audio.copyWith(timelineStartUs: endUs));
      endUs += audio.durationUs;
    }
    return copyWith(audios: [...audios, ...placed]);
  }

  /// Adds [audio] starting at [startUs] of the timeline, placed like a moved
  /// audio (see [moveAudio]).
  Project addAudioAt(AudioClip audio, int startUs) => copyWith(
    audios: placeAudio(
      audios,
      audio.copyWith(timelineStartUs: math.max(0, startUs)),
      relocate: true,
    ),
  );
}
