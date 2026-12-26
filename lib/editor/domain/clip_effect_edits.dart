import 'dart:math' as math;

import 'clip.dart';
import 'clip_transform.dart';
import 'project.dart';
import 'project_edit_support.dart';
import 'speed_curve.dart';

/// Speed a new ramp in of [clip] reaches: its own, else the clip's general
/// speed when it is not 1x, else 2x.
double defaultRampInSpeed(Clip clip) => clip.speed.rampInUs > 0
    ? clip.speed.rampInSpeed
    : (clip.speed.base != 1 ? clip.speed.base : 2);

/// Speed a new ramp out of [clip] reaches: its own, else back to 1x from a
/// body at another speed, else 2x from a body at 1x.
double defaultRampOutSpeed(Clip clip) => clip.speed.rampOutUs > 0
    ? clip.speed.rampOutSpeed
    : (clip.curve.bodySpeed != 1 ? 1 : 2);

/// Longest ramp in and ramp out [clip] takes next to each other, with the
/// speeds [setSpeedRamps] would give them (the same numbers the sheet shows).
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
      sourceSpanUs: clip.sourceSpanUs,
      inSpeed: inSpeed,
      inStartSpeed: speed.rampInStartSpeed,
      outUs: speed.rampOutUs,
      outSpeed: outSpeed,
    ),
    maxOutUs: SpeedCurve.maxRampOutUs(
      sourceSpanUs: clip.sourceSpanUs,
      speed: speed.base,
      inUs: speed.rampInUs,
      inSpeed: inSpeed,
      inStartSpeed: speed.rampInStartSpeed,
      outSpeed: outSpeed,
    ),
  );
}

/// Per-clip effects: placement, volume, fades, speed, color filter and the
/// transition into the next clip.
extension ClipEffectEdits on Project {
  /// Places clip [clipId] on the canvas with [transform].
  Project setTransform(String clipId, ClipTransform transform) =>
      replaceItem(clipId, (clip) => clip.copyWith(transform: transform));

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
        final fadeIn = (fadeInUs ?? clip.fades.inUs).clamp(0, clip.durationUs);
        final fadeOut = (fadeOutUs ?? clip.fades.outUs).clamp(
          0,
          clip.durationUs - fadeIn,
        );
        return clip.copyWith(
          fades: ClipFades(inUs: fadeIn, outUs: fadeOut),
        );
      });

  /// Sets the color filter of video clip or picture [clipId]; null removes
  /// it. Audios have no picture to filter.
  Project setFilter(String clipId, String? filter) {
    if (indexOfClip(clipId) < 0) return this;
    return replaceItem(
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
    if (indexOfClip(clipId) < 0) return this;
    return replaceItem(clipId, (clip) => clip.copyWith(adjust: adjust));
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
    return replaceItem(
      clipId,
      (clip) =>
          clip.copyWith(transition: valid, clearTransition: valid == null),
    );
  }

  /// Sets the speed of video clip [clipId], clamped to
  /// [minClipSpeed]..[maxClipSpeed]. Pictures and audios keep theirs.
  Project setSpeed(String clipId, double speed) {
    if (indexOfClip(clipId) < 0) return this;
    return replaceItem(clipId, (clip) => _withSpeed(clip, speed));
  }

  /// Sets the speed effects of video clip [clipId]: a ramp in of [inUs] of
  /// timeline from 1x to [inSpeed], and a ramp out of [outUs] from the body
  /// speed to [outSpeed]; 0 applies the speed at once. The speeds default to
  /// the clip's speed (or 2x at 1x) for a new ramp in, and for a new ramp out
  /// to 1x from a body at another speed or 2x from a body at 1x. Each length
  /// is clamped to what fits next to the other, and
  /// anything not given is kept. Does nothing on pictures and audios.
  Project setSpeedRamps(
    String clipId, {
    int? inUs,
    double? inSpeed,
    int? outUs,
    double? outSpeed,
  }) {
    if (indexOfClip(clipId) < 0) return this;
    return replaceItem(clipId, (clip) {
      if (clip.isImage) return clip;
      double limit(double v) => v.clamp(minClipSpeed, maxClipSpeed);
      final current = clip.speed;
      var rampIn = current.rampInUs;
      var rampOut = current.rampOutUs;
      var speedIn = limit(inSpeed ?? defaultRampInSpeed(clip));
      // A new ramp out always changes something: back to 1x from a faster or
      // slower body, or to 2x from a body at 1x.
      var speedOut = limit(outSpeed ?? defaultRampOutSpeed(clip));
      if (inUs != null) {
        rampIn = inUs.clamp(
          0,
          SpeedCurve.maxRampInUs(
            sourceSpanUs: clip.sourceSpanUs,
            inSpeed: speedIn,
            inStartSpeed: current.rampInStartSpeed,
            outUs: rampOut,
            outSpeed: speedOut,
          ),
        );
      }
      if (outUs != null) {
        rampOut = outUs.clamp(
          0,
          SpeedCurve.maxRampOutUs(
            sourceSpanUs: clip.sourceSpanUs,
            speed: current.base,
            inUs: rampIn,
            inSpeed: speedIn,
            inStartSpeed: current.rampInStartSpeed,
            outSpeed: speedOut,
          ),
        );
      }
      final ramped = clip.copyWith(
        speed: current.copyWith(
          rampInUs: rampIn,
          rampInSpeed: speedIn,
          rampOutUs: rampOut,
          rampOutSpeed: speedOut,
        ),
      );
      // Like a plain speed change, never leave the clip shorter than the
      // minimum: keep the previous ramps instead.
      return ramped.durationUs < minClipDurationUs ? clip : ramped;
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
Clip _withSpeed(Clip clip, double speed) {
  if (clip.isImage) return clip;
  final fastest = math.max(
    1.0,
    math.min(maxClipSpeed, clip.sourceSpanUs / minClipDurationUs),
  );
  return clip.copyWith(
    speed: clip.speed.copyWith(base: speed.clamp(minClipSpeed, fastest)),
  );
}
