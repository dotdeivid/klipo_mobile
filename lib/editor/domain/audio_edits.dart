import 'clip.dart';
import 'project.dart';
import 'project_edit_support.dart';

/// Part of an audio that stays after 0 when it is slid before the start, so
/// it can still be seen and grabbed.
const minVisibleAudio = TimelineUs(500000);

/// [audio] without what hangs before 0 of the timeline: it starts at 0, from
/// the source time shown there, at the speed it has there (see
/// [ClipSpeed.tailFrom]), with no fade in. Unchanged when nothing hangs.
AudioClip audioFromZero(AudioClip audio) {
  final hidden = -audio.timelineStartUs;
  if (!hidden.isPositive) return audio;
  return audio.copyWith(
    startUs: audio.startUs + audio.sourceOffset(hidden),
    speed: audio.speed.tailFrom(hidden, audio.endUs - audio.startUs),
    fades: audio.fades.copyWith(inUs: 0),
    timelineStartUs: TimelineUs.zero,
  );
}

/// The sounds overlays can follow: the audios, and the video clips heard
/// through [ClipSound]s.
extension SoundLinks on Project {
  /// The sound of each video clip (pictures have none), where it plays.
  List<AudioClip> get clipSounds => [
    for (final (index, clip) in clips.indexed)
      if (!clip.isImage) ClipSound.of(clip, clipStartUs(index)),
  ];

  /// What lyrics and captions can follow: the audios, then the clips.
  List<AudioClip> get followableSounds => [...audios, ...clipSounds];

  /// Sound [id]: an audio, or a video clip as a [ClipSound]; null for none.
  AudioClip? soundOf(String id) {
    final index = indexOfAudio(id);
    if (index >= 0) return audios[index];
    final clipIndex = indexOfClip(id);
    if (clipIndex < 0 || clips[clipIndex].isImage) return null;
    return ClipSound.of(clips[clipIndex], clipStartUs(clipIndex));
  }
}

/// Placement of audios on the timeline.
extension AudioEdits on Project {
  /// Earliest timeline start of an audio of [durationUs]: it may hang before
  /// 0, keeping [minVisibleAudio] (or all of it, if shorter) after 0.
  static TimelineUs minStartUs(TimelineUs duration) =>
      (minVisibleAudio - duration).min(TimelineUs.zero);

  /// Moves audio [audioId] to start at [startUs] of the timeline, at the
  /// earliest [minStartUs]: the part before 0 is cut off (see
  /// [audioFromZero]); trimming its start back recovers it. A piece that would start inside the
  /// previous audio goes to its end; the audios it overlaps move right just
  /// past it, in cascade, the others stay.
  Project moveAudio(String audioId, TimelineUs startUs) {
    final index = indexOfAudio(audioId);
    if (index < 0) return this;
    final rest = [...audios.take(index), ...audios.skip(index + 1)];
    final audio = audios[index];
    final moved = audioFromZero(
      audio.copyWith(
        timelineStartUs: minStartUs(audio.durationUs).max(startUs),
      ),
    );
    final placed = placeAudio(rest, moved, relocate: true);
    final edited = copyWith(audios: placed);
    return edited == this ? this : edited;
  }

  /// Adds [newAudios] one after another from the end of the last audio.
  Project appendAudios(List<AudioClip> newAudios) {
    var end = audiosDurationUs;
    final placed = <AudioClip>[];
    for (final audio in newAudios) {
      placed.add(audio.copyWith(timelineStartUs: end));
      end += audio.durationUs;
    }
    return copyWith(audios: [...audios, ...placed]);
  }

  /// Adds [audio] starting at [startUs] of the timeline, placed like a moved
  /// audio (see [moveAudio]).
  Project addAudioAt(AudioClip audio, TimelineUs startUs) => copyWith(
    audios: placeAudio(
      audios,
      audio.copyWith(timelineStartUs: startUs.max(TimelineUs.zero)),
      relocate: true,
    ),
  );
}
