import 'audio_edits.dart';
import 'clip.dart';
import 'overlay.dart';
import 'overlay_motion.dart';
import 'project.dart';

/// Shortest overlay an edit may produce.
const minOverlayDuration = TimelineUs(100000);

/// Length a new overlay gets wherever it starts; what passes the video's end
/// is shown dimmed and not exported.
const defaultOverlayDuration = TimelineUs(3000000);

/// Edits of the overlays. Each returns a new [Project], or the same
/// instance when the edit does not apply. Overlays may overlap in time, so
/// no edit pushes another overlay.
extension OverlayEdits on Project {
  int indexOfOverlay(String id) => overlays.indexWhere((o) => o.id == id);

  bool isOverlay(String id) => indexOfOverlay(id) >= 0;

  Overlay? findOverlay(String id) {
    final index = indexOfOverlay(id);
    return index < 0 ? null : overlays[index];
  }

  /// The overlays that belong to audio [audioId]: linked to it or to a part
  /// split from it, or from which it was split (see [audioParts]).
  Iterable<Overlay> linkedTo(String audioId) => overlays.where((o) {
    final linked = o.content.linkedAudioId;
    return linked != null &&
        audioParts(audios, linked).any((a) => a.id == audioId);
  });

  /// The overlays that belong to audio [audioId] (see [linkedTo]) placed
  /// over its span on the timeline, every split part included: same start
  /// and length, as when they were added (what passes the video's end is not
  /// exported). A part before the timeline's start is left out. Pieces
  /// split from one overlay move as a run: their cuts stay, the run starting
  /// with the song and its last piece ending with it. What they show stays
  /// at the same time.
  Project syncLinkedOverlays(String audioId) {
    final linked = linkedTo(audioId).toList();
    if (linked.isEmpty) return this;
    // Over every part of a split song, from the first to the last.
    final parts = audioParts(audios, linked.first.content.linkedAudioId!);
    var songStartUs = parts.first.timelineStartUs;
    var songEndUs = songStartUs + parts.first.durationUs;
    for (final part in parts.skip(1)) {
      songStartUs = songStartUs.min(part.timelineStartUs);
      songEndUs = songEndUs.max(part.timelineStartUs + part.durationUs);
    }
    songStartUs = songStartUs.max(TimelineUs.zero);
    if (songEndUs - songStartUs <= TimelineUs.zero) return this;
    // Runs of pieces one after another (a split); overlapping ones (lyrics
    // and captions of one audio) each make their own.
    linked.sort((a, b) => (a.startUs - b.startUs).us.sign);
    final runs = <List<Overlay>>[];
    for (final overlay in linked) {
      final run = runs
          .where((r) => r.last.endUs <= overlay.startUs)
          .firstOrNull;
      run == null ? runs.add([overlay]) : run.add(overlay);
    }
    var result = this;
    for (final run in runs) {
      final deltaUs = songStartUs - run.first.startUs;
      for (final overlay in run) {
        final startUs = overlay.startUs + deltaUs;
        final durationUs = identical(overlay, run.last)
            ? songEndUs - startUs
            : overlay.durationUs;
        if (durationUs < minOverlayDuration) continue;
        if (startUs == overlay.startUs && durationUs == overlay.durationUs) {
          continue;
        }
        result = result.updateOverlay(
          overlay.id,
          // What it shows stays at the same time; its motion fits its length.
          (o) => o.copyWith(
            startUs: startUs,
            durationUs: durationUs,
            content: o.content.advancedBy(startUs - o.startUs),
            motion: o.motion.fittedTo(durationUs.us),
          ),
        );
      }
    }
    return result;
  }

  /// Adds an overlay at [startUs] (clamped to 0), on top of the others. It
  /// lasts [durationUs] or, by default, [defaultOverlayDuration], even
  /// near or past the video's end.
  Project addOverlay(
    OverlayContent content, {
    required TimelineUs startUs,
    TimelineUs? durationUs,
    OverlayPlacement placement = const OverlayPlacement(),
    String Function() newId = newClipId,
  }) {
    final start = startUs.max(TimelineUs.zero);
    final length = durationUs ?? defaultOverlayDuration;
    return copyWith(
      overlays: [
        ...overlays,
        Overlay(
          id: newId(),
          content: content,
          startUs: start,
          durationUs: minOverlayDuration.max(length),
          placement: placement,
        ),
      ],
    );
  }

  /// Applies [edit] to overlay [id]; the id and the range stay valid.
  Project updateOverlay(String id, Overlay Function(Overlay overlay) edit) {
    final index = indexOfOverlay(id);
    if (index < 0) return this;
    final edited = edit(overlays[index]).copyWith(id: id);
    if (edited == overlays[index]) return this;
    return copyWith(
      overlays: [...overlays.take(index), edited, ...overlays.skip(index + 1)],
    );
  }

  /// Moves overlay [id] to start at [startUs] (clamped to 0).
  Project moveOverlay(String id, TimelineUs startUs) => updateOverlay(
    id,
    (overlay) => overlay.copyWith(startUs: startUs.max(TimelineUs.zero)),
  );

  /// Moves the start of overlay [id] to timeline [startUs], keeping its end:
  /// not before 0 nor closer than [minOverlayDuration] to the end. What
  /// it shows stays at the same timeline time (see
  /// [OverlayContent.advancedBy]).
  Project trimOverlayStart(String id, TimelineUs startUs) =>
      updateOverlay(id, (o) {
        final start = startUs.clamp(
          TimelineUs.zero,
          (o.endUs - minOverlayDuration).max(TimelineUs.zero),
        );
        final duration = o.endUs - start;
        return o.copyWith(
          startUs: start,
          durationUs: duration,
          content: o.content.advancedBy(start - o.startUs),
          motion: o.motion.fittedTo(duration.us),
        );
      });

  /// Moves the end of overlay [id] to timeline [endUs], keeping its start,
  /// at least [minOverlayDuration] after it.
  Project trimOverlayEnd(String id, TimelineUs endUs) => updateOverlay(id, (o) {
    final duration = (o.startUs + minOverlayDuration).max(endUs) - o.startUs;
    return o.copyWith(
      durationUs: duration,
      motion: o.motion.fittedTo(duration.us),
    );
  });

  /// Cuts overlay [id] in two at timeline [positionUs]; the left part keeps
  /// the id and the right one goes right after it in the draw order. Does
  /// nothing when a part would be shorter than [minOverlayDuration].
  Project splitOverlayAt(
    String id,
    TimelineUs positionUs, {
    String Function() newId = newClipId,
  }) {
    final index = indexOfOverlay(id);
    if (index < 0) return this;
    final overlay = overlays[index];
    if (positionUs - overlay.startUs < minOverlayDuration ||
        overlay.endUs - positionUs < minOverlayDuration) {
      return this;
    }
    final head = positionUs - overlay.startUs;
    final tail = overlay.endUs - positionUs;
    // The entry stays with the first part and the exit goes to the second.
    return copyWith(
      overlays: [
        ...overlays.take(index),
        overlay.copyWith(
          durationUs: head,
          motion: OverlayMotion(entry: overlay.motion.entry).fittedTo(head.us),
        ),
        overlay.copyWith(
          id: newId(),
          startUs: positionUs,
          durationUs: tail,
          content: overlay.content.advancedBy(head),
          motion: OverlayMotion(exit: overlay.motion.exit).fittedTo(tail.us),
        ),
        ...overlays.skip(index + 1),
      ],
    );
  }

  /// Places a copy of overlay [id] right after it in time, on top of it in
  /// the draw order. It may overlap what is there.
  Project duplicateOverlay(String id, {String Function() newId = newClipId}) {
    final index = indexOfOverlay(id);
    if (index < 0) return this;
    final overlay = overlays[index];
    return copyWith(
      overlays: [
        ...overlays.take(index + 1),
        overlay.copyWith(id: newId(), startUs: overlay.endUs),
        ...overlays.skip(index + 1),
      ],
    );
  }

  Project removeOverlay(String id) => indexOfOverlay(id) < 0
      ? this
      : copyWith(
          overlays: [
            for (final o in overlays)
              if (o.id != id) o,
          ],
        );
}
