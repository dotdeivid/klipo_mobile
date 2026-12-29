import 'audio_edits.dart';
import 'clip.dart';
import 'project.dart';
import 'project_queries.dart';

export 'project_queries.dart';

/// Shortest clip an edit may produce.
const minClipDurationUs = 100000;

/// Shared helpers of the edit extensions; not part of the public API.
extension ProjectEditSupport on Project {
  /// Applies [edit] to the clip or audio [clipId].
  Project replaceItem(String clipId, Clip Function(Clip clip) edit) {
    final slot = locateItem(clipId);
    if (slot == null) return this;
    final edited = replaceItemIn(slot.track, slot.index, edit);
    if (edited == null) return this;
    return slot.isAudio
        ? copyWith(audios: keepAudiosVisible(edited))
        : copyWith(clips: edited);
  }
}

/// [audios] with the first one moved right if an edit that shortened it
/// (speed, trim, split) left less of it after 0 than
/// [AudioEdits.minStartUs] allows; the audios it then reaches move along.
List<Clip> keepAudiosVisible(List<Clip> audios) {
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
List<Clip>? replaceItemIn(
  List<Clip> track,
  int index,
  Clip Function(Clip clip) edit,
) {
  final edited = edit(track[index]);
  if (edited == track[index]) return null;
  return [...track.take(index), edited, ...track.skip(index + 1)];
}

/// [audios] (sorted, not overlapping) with [piece] inserted at its
/// [Clip.timelineStartUs]. With [relocate], a piece starting inside the
/// previous audio goes to that audio's end. Audios the piece overlaps move
/// right just past it, in cascade; the first one it does not touch stops it.
List<Clip> placeAudio(List<Clip> audios, Clip piece, {required bool relocate}) {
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
