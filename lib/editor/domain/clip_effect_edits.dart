import 'dart:math' as math;

import 'clip.dart';
import 'clip_transform.dart';
import 'project.dart';
import 'project_edit_support.dart';
import 'speed_curve.dart';

/// Speed a new ramp in of [clip] has: its own (also when only the rest of
/// its speed fade is left, after a split), else 1x when the clip's general
/// speed is another one, else 2x.
double defaultRampInSpeed(Clip clip) => clip.speed.hasRampIn
    ? clip.speed.rampInSpeed
    : (clip.speed.base != 1 ? 1 : 2);

/// Speed a new ramp out of [clip] reaches: its own (also when only its
/// speed fade is left), else 1x from a clip at another speed, else 2x from a
/// clip at 1x.
double defaultRampOutSpeed(Clip clip) => clip.speed.hasRampOut
    ? clip.speed.rampOutSpeed
    : (clip.curve.bodySpeed != 1 ? 1 : 2);

/// Longest speed effect (how long its speed lasts) [clip] takes next to the
/// other, with the speeds [setSpeedRamps] would give them (the same numbers
/// the sheet shows). The transitions shrink to make room.
({double inSpeed, double outSpeed, int maxInUs, int maxOutUs}) speedRampLimits(
  Clip clip,
) {
  final speed = clip.speed;
  final inSpeed = defaultRampInSpeed(clip);
  final outSpeed = defaultRampOutSpeed(clip);
  return (
    inSpeed: inSpeed,
    outSpeed: outSpeed,
    maxInUs: SpeedCurve.maxRampInUs(
      sourceSpan: clip.sourceSpanUs,
      speed: speed.base,
      inSpeed: inSpeed,
      outUs: speed.rampOutUs,
      outSpeed: outSpeed,
      outFadeUs: speed.rampOutFadeUs,
    ),
    maxOutUs: SpeedCurve.maxRampOutUs(
      sourceSpan: clip.sourceSpanUs,
      speed: speed.base,
      inUs: speed.rampInUs,
      inSpeed: inSpeed,
      inFadeUs: speed.rampInFadeUs,
      outSpeed: outSpeed,
    ),
  );
}

/// Per-clip effects: placement, volume, fades, speed, color filter and the
/// transition into the next clip.
extension ClipEffectEdits on Project {
  /// Places clip [clipId] on the canvas with [transform].
  Project setTransform(String clipId, ClipTransform transform) =>
      replaceVisual(clipId, (clip) => clip.copyWith(transform: transform));

  /// Sets the volume of a clip or audio, clamped to [0, maxClipVolume]; 0
  /// silences it.
  Project setVolume(String clipId, double volume) => replaceItem(
    clipId,
    (clip) => clip.copyWith(volume: volume.clamp(0, maxClipVolume)),
  );

  /// Sets the fades of a clip or audio. Each is clamped so that together
  /// they fit in the clip; a fade not given is kept.
  Project setFades(String clipId, {int? fadeInUs, int? fadeOutUs}) =>
      replaceItem(clipId, (clip) {
        final duration = clip.durationUs.us;
        final fadeIn = (fadeInUs ?? clip.fades.inUs).clamp(0, duration).toInt();
        final fadeOut = (fadeOutUs ?? clip.fades.outUs)
            .clamp(0, duration - fadeIn)
            .toInt();
        return clip.copyWith(
          fades: ClipFades(inUs: fadeIn, outUs: fadeOut),
        );
      });

  /// Sets the zoom at the ends of video clip or picture [clipId]: each end
  /// zooms for [inUs] / [outUs] of timeline (0 for none) from [inScale] /
  /// [outScale] (to and from 1x). Lengths are clamped so that together they
  /// fit in the clip; anything not given is kept.
  Project setZoom(
    String clipId, {
    int? inUs,
    double? inScale,
    int? outUs,
    double? outScale,
  }) => replaceVisual(clipId, (clip) {
    final duration = clip.durationUs.us;
    final zoomIn = (inUs ?? clip.zoom.inUs).clamp(0, duration).toInt();
    final zoomOut = (outUs ?? clip.zoom.outUs)
        .clamp(0, duration - zoomIn)
        .toInt();
    double limit(double scale) => scale.clamp(minZoomScale, maxZoomScale);
    return clip.copyWith(
      zoom: clip.zoom.copyWith(
        inUs: zoomIn,
        inScale: limit(inScale ?? clip.zoom.inScale),
        outUs: zoomOut,
        outScale: limit(outScale ?? clip.zoom.outScale),
      ),
    );
  });

  /// Sets the color filter of video clip or picture [clipId]; null removes
  /// it. Audios have no picture to filter.
  Project setFilter(String clipId, String? filter) {
    return replaceVisual(
      clipId,
      (clip) => clip.copyWith(filter: filter, clearFilter: filter == null),
    );
  }

  /// Sets the color filter of every video clip and picture.
  Project setFilterOfAll(String? filter) {
    final edited = [
      for (final clip in clips)
        clip.copyWith(filter: filter, clearFilter: filter == null),
    ];
    for (var i = 0; i < clips.length; i++) {
      if (edited[i] != clips[i]) return copyWith(clips: edited);
    }
    return this;
  }

  /// Sets the color adjustments of video clip or picture [clipId].
  Project setAdjust(String clipId, ClipAdjust adjust) {
    return replaceVisual(clipId, (clip) => clip.copyWith(adjust: adjust));
  }

  /// Sets the color adjustments of every video clip and picture.
  Project setAdjustOfAll(ClipAdjust adjust) {
    final edited = [for (final clip in clips) clip.copyWith(adjust: adjust)];
    for (var i = 0; i < clips.length; i++) {
      if (edited[i] != clips[i]) return copyWith(clips: edited);
    }
    return this;
  }

  /// Sets the transition of video clip [clipId] into the next one; null
  /// removes it. Its duration is clamped to [minTransitionUs] up to what
  /// [ProjectQueries.transitionLimitAt] allows; where none fits (the last
  /// clip, or clips too short) it is removed.
  Project setTransition(String clipId, ClipTransition? transition) {
    final index = indexOfClip(clipId);
    if (index < 0) return this;
    final limitUs = transitionLimitAt(index);
    final ClipTransition? valid =
        transition == null || limitUs < minTransitionUs
        ? null
        : transition.copyWith(
            durationUs: transition.durationUs.clamp(minTransitionUs, limitUs),
          );
    return replaceVisual(
      clipId,
      (clip) =>
          clip.copyWith(transition: valid, clearTransition: valid == null),
    );
  }

  /// Sets the speed of video clip [clipId], clamped to
  /// [minClipSpeed]..[maxClipSpeed]. Pictures and audios keep theirs.
  Project setSpeed(String clipId, double speed) {
    return replaceVisual(clipId, (clip) => _withSpeed(clip, speed));
  }

  /// Sets the speed effects of video clip [clipId]: a ramp in that starts the
  /// clip at [inSpeed] and holds it for [inUs] of timeline, then goes back to
  /// the general speed over a second; and a ramp out that goes from the
  /// general speed to [outSpeed] over a second and holds it for the last
  /// [outUs]; 0 turns the effect off. The speeds default to 1x for a clip at
  /// another speed, else 2x. Each length is clamped to what fits next to the
  /// other (the transitions shrink first), and anything not given is kept.
  /// Does nothing on pictures and audios.
  Project setSpeedRamps(
    String clipId, {
    int? inUs,
    double? inSpeed,
    int? outUs,
    double? outSpeed,
  }) {
    return replaceVisual(clipId, (clip) {
      if (clip.isImage) return clip;
      double limit(double v) => v.clamp(minClipSpeed, maxClipSpeed);
      final current = clip.speed;
      var rampIn = current.rampInUs;
      var rampOut = current.rampOutUs;
      var fadeIn = current.rampInFadeUs;
      var fadeOut = current.rampOutFadeUs;
      var speedIn = limit(inSpeed ?? defaultRampInSpeed(clip));
      // A new ramp out always changes something: back to 1x from a faster or
      // slower clip, or to 2x from a clip at 1x.
      var speedOut = limit(outSpeed ?? defaultRampOutSpeed(clip));
      if (inUs != null) {
        rampIn = inUs.clamp(
          0,
          SpeedCurve.maxRampInUs(
            sourceSpan: clip.sourceSpanUs,
            speed: current.base,
            inSpeed: speedIn,
            outUs: rampOut,
            outSpeed: speedOut,
            outFadeUs: fadeOut,
          ),
        );
        fadeIn = rampIn > 0 ? speedFadeUs : 0;
      }
      if (outUs != null) {
        rampOut = outUs.clamp(
          0,
          SpeedCurve.maxRampOutUs(
            sourceSpan: clip.sourceSpanUs,
            speed: current.base,
            inUs: rampIn,
            inSpeed: speedIn,
            inFadeUs: fadeIn,
            outSpeed: speedOut,
          ),
        );
        fadeOut = rampOut > 0 ? speedFadeUs : 0;
      }
      final ramped = clip.copyWith(
        speed: ClipSpeed(
          base: current.base,
          rampInUs: rampIn,
          rampInSpeed: speedIn,
          rampInFadeUs: fadeIn,
          rampOutUs: rampOut,
          rampOutSpeed: speedOut,
          rampOutFadeUs: fadeOut,
        ).fitTo(clip.sourceSpanUs),
      );
      // Like a plain speed change, never leave the clip shorter than the
      // minimum: keep the previous ramps instead.
      return ramped.durationUs < minClipTimeline ? clip : ramped;
    });
  }

  /// Sets the speed of every video clip; pictures keep theirs.
  Project setSpeedOfAll(double speed) {
    final edited = [for (final clip in clips) _withSpeed(clip, speed)];
    for (var i = 0; i < clips.length; i++) {
      if (edited[i] != clips[i]) return copyWith(clips: edited);
    }
    return this;
  }
}

/// [clip] at [speed], clamped so it stays at least [minClipDurationUs]
/// long; a picture keeps its own.
VisualClip _withSpeed(VisualClip clip, double speed) {
  if (clip.isImage) return clip;
  final fastest = math.max(
    1.0,
    math.min(maxClipSpeed, clip.sourceSpanUs.us / minClipDurationUs),
  );
  return clip.copyWith(
    speed: clip.speed.copyWith(base: speed.clamp(minClipSpeed, fastest)),
  );
}
