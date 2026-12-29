import 'dart:math' as math;

import 'clip.dart';
import 'overlay.dart';
import 'project.dart';

/// Shortest overlay an edit may produce.
const minOverlayDurationUs = 100000;

/// Length a new overlay gets, shortened to fit the rest of the video.
const defaultOverlayDurationUs = 3000000;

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

  /// Adds an overlay at [startUs] (clamped to 0), on top of the others. It
  /// lasts [durationUs] or, by default, 3 s: cut to the end of the video
  /// when it starts over it (never under [minOverlayDurationUs]), whole when
  /// it starts past it.
  Project addOverlay(
    OverlayContent content, {
    required int startUs,
    int? durationUs,
    OverlayPlacement placement = const OverlayPlacement(),
    String Function() newId = newClipId,
  }) {
    final start = math.max(0, startUs);
    final length =
        durationUs ??
        (start >= this.durationUs
            ? defaultOverlayDurationUs
            : math.min(
                defaultOverlayDurationUs,
                math.max(minOverlayDurationUs, this.durationUs - start),
              ));
    return copyWith(
      overlays: [
        ...overlays,
        Overlay(
          id: newId(),
          content: content,
          startUs: start,
          durationUs: math.max(minOverlayDurationUs, length),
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
  Project moveOverlay(String id, int startUs) => updateOverlay(
    id,
    (overlay) => overlay.copyWith(startUs: math.max(0, startUs)),
  );

  /// Moves the start of overlay [id] to timeline [startUs], keeping its end:
  /// not before 0 nor closer than [minOverlayDurationUs] to the end. What
  /// it shows stays at the same timeline time (see
  /// [OverlayContent.advancedBy]).
  Project trimOverlayStart(String id, int startUs) => updateOverlay(id, (o) {
    final start = startUs
        .clamp(0, math.max(0, o.endUs - minOverlayDurationUs))
        .toInt();
    return o.copyWith(
      startUs: start,
      durationUs: o.endUs - start,
      content: o.content.advancedBy(start - o.startUs),
    );
  });

  /// Moves the end of overlay [id] to timeline [endUs], keeping its start,
  /// at least [minOverlayDurationUs] after it.
  Project trimOverlayEnd(String id, int endUs) => updateOverlay(
    id,
    (o) => o.copyWith(
      durationUs: math.max(o.startUs + minOverlayDurationUs, endUs) - o.startUs,
    ),
  );

  /// Cuts overlay [id] in two at timeline [positionUs]; the left part keeps
  /// the id and the right one goes right after it in the draw order. Does
  /// nothing when a part would be shorter than [minOverlayDurationUs].
  Project splitOverlayAt(
    String id,
    int positionUs, {
    String Function() newId = newClipId,
  }) {
    final index = indexOfOverlay(id);
    if (index < 0) return this;
    final overlay = overlays[index];
    if (positionUs - overlay.startUs < minOverlayDurationUs ||
        overlay.endUs - positionUs < minOverlayDurationUs) {
      return this;
    }
    return copyWith(
      overlays: [
        ...overlays.take(index),
        overlay.copyWith(durationUs: positionUs - overlay.startUs),
        overlay.copyWith(
          id: newId(),
          startUs: positionUs,
          durationUs: overlay.endUs - positionUs,
          content: overlay.content.advancedBy(positionUs - overlay.startUs),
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
