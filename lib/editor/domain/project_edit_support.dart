import 'audio_edits.dart';
import 'clip.dart';
import 'project.dart';
import 'project_queries.dart';

export 'project_queries.dart';

/// Shortest clip an edit may produce, in plain microseconds; a clip keeps
/// it both on the timeline ([minClipTimeline]) and in its source
/// ([minClipSource]).
const minClipDurationUs = 100000;
const minClipTimeline = TimelineUs(minClipDurationUs);
const minClipSource = SourceUs(minClipDurationUs);

/// Shared helpers of the edit extensions; not part of the public API.
extension ProjectEditSupport on Project {
  /// Applies [edit] to the clip or audio [clipId].
  Project replaceItem(String clipId, Clip Function(Clip clip) edit) {
    final slot = locateItem(clipId);
    if (slot == null) return this;
    if (slot.isAudio) {
      final edited = replaceItemIn(audios, slot.index, edit);
      return edited == null
          ? this
          : copyWith(audios: keepAudiosVisible(edited));
    }
    final edited = replaceItemIn(clips, slot.index, edit);
    return edited == null ? this : copyWith(clips: edited);
  }

  /// Applies [edit] to the video clip or picture [clipId]; an audio has no
  /// picture to edit, so nothing changes for it.
  Project replaceVisual(
    String clipId,
    VisualClip Function(VisualClip clip) edit,
  ) {
    final index = indexOfClip(clipId);
    if (index < 0) return this;
    final edited = replaceItemIn(clips, index, edit);
    return edited == null ? this : copyWith(clips: edited);
  }
}

/// [audios] with the first one moved right if an edit that shortened it
/// (speed, trim, split) left less of it after 0 than
/// [AudioEdits.minStartUs] allows; the audios it then reaches move along.
List<AudioClip> keepAudiosVisible(List<AudioClip> audios) {
  if (audios.isEmpty) return audios;
  final first = audios.first;
  final minStartUs = AudioEdits.minStartUs(first.durationUs);
  if (first.timelineStartUs >= minStartUs) return audios;
  return placeAudio(
    audios.skip(1).toList(),
    first.copyWith(timelineStartUs: minStartUs),
    relocate: false,
  );
}

/// [track] with the item at [index] edited, or null when nothing changes.
///
/// [edit] keeps the kind of the clip it gets (a copy of it), so [track] keeps
/// its type.
List<T>? replaceItemIn<T extends Clip>(
  List<T> track,
  int index,
  Clip Function(T clip) edit,
) {
  final edited = edit(track[index]) as T;
  if (edited == track[index]) return null;
  return [...track.take(index), edited, ...track.skip(index + 1)];
}

/// [audios] (sorted, not overlapping) with [piece] inserted at its
/// [AudioClip.timelineStartUs]. With [relocate], a piece starting inside the
/// previous audio goes to that audio's end. Audios the piece overlaps move
/// right just past it, in cascade; the first one it does not touch stops it.
List<AudioClip> placeAudio(
  List<AudioClip> audios,
  AudioClip piece, {
  required bool relocate,
}) {
  var startUs = piece.timelineStartUs;
  final before = audios.where((a) => a.timelineStartUs < startUs).toList();
  if (relocate && before.isNotEmpty) {
    final previous = before.last;
    final previousEndUs = previous.timelineStartUs + previous.durationUs;
    if (startUs < previousEndUs) startUs = previousEndUs;
  }
  final result = [...before, piece.copyWith(timelineStartUs: startUs)];
  var cursorUs = startUs + piece.durationUs;
  var pushing = true;
  for (final audio in audios.skip(before.length)) {
    if (pushing && audio.timelineStartUs < cursorUs) {
      result.add(audio.copyWith(timelineStartUs: cursorUs));
      cursorUs += audio.durationUs;
    } else {
      pushing = false;
      result.add(audio);
    }
  }
  return result;
}
