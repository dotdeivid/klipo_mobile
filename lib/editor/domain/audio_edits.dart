import 'dart:math' as math;

import 'clip.dart';
import 'project.dart';
import 'project_edit_support.dart';

/// Placement of audios on the timeline.
extension AudioEdits on Project {
  /// Moves audio [audioId] to start at [startUs] of the timeline (clamped to
  /// 0). A piece that would start inside the previous audio goes to its end;
  /// the audios it overlaps move right just past it, in cascade, the others
  /// stay.
  Project moveAudio(String audioId, int startUs) {
    final index = indexOfAudio(audioId);
    if (index < 0) return this;
    final rest = [...audios.take(index), ...audios.skip(index + 1)];
    final moved = audios[index].copyWith(timelineStartUs: math.max(0, startUs));
    final placed = placeAudio(rest, moved, relocate: true);
    final edited = copyWith(audios: placed);
    return edited == this ? this : edited;
  }

  /// Adds [newAudios] one after another from the end of the last audio.
  Project appendAudios(List<Clip> newAudios) {
    var endUs = audiosDurationUs;
    final placed = <Clip>[];
    for (final audio in newAudios) {
      placed.add(audio.copyWith(timelineStartUs: endUs));
      endUs += audio.durationUs;
    }
    return copyWith(audios: [...audios, ...placed]);
  }

  /// Adds [audio] starting at [startUs] of the timeline, placed like a moved
  /// audio (see [moveAudio]).
  Project addAudioAt(Clip audio, int startUs) => copyWith(
    audios: placeAudio(
      audios,
      audio.copyWith(timelineStartUs: math.max(0, startUs)),
      relocate: true,
    ),
  );
}
