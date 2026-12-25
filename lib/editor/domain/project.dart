import 'dart:math' as math;

import 'canvas_format.dart';
import 'clip.dart';

/// Where a timeline position falls: a clip index and an offset inside it.
class ClipLocation {
  const ClipLocation(this.clipIndex, this.offsetUs);

  final int clipIndex;
  final int offsetUs;

  @override
  bool operator ==(Object other) =>
      other is ClipLocation &&
      other.clipIndex == clipIndex &&
      other.offsetUs == offsetUs;

  @override
  int get hashCode => Object.hash(clipIndex, offsetUs);

  @override
  String toString() => 'ClipLocation($clipIndex, $offsetUs)';
}

/// The edited sequence: clips played back to back, without gaps, composed
/// on a [canvas]. [videoMuted] silences the sound of every video at once.
/// [audios] play back to back from the start, mixed with the videos' sound,
/// and are cut where the video ends.
class Project {
  Project([
    List<Clip> clips = const [],
    this.canvas = CanvasFormat.original,
    this.videoMuted = false,
    List<Clip> audios = const [],
  ]) : clips = List.unmodifiable(clips),
       audios = List.unmodifiable(audios);

  final List<Clip> clips;
  final CanvasFormat canvas;
  final bool videoMuted;
  final List<Clip> audios;

  Project copyWith({
    List<Clip>? clips,
    CanvasFormat? canvas,
    bool? videoMuted,
    List<Clip>? audios,
  }) => Project(
    clips ?? this.clips,
    canvas ?? this.canvas,
    videoMuted ?? this.videoMuted,
    audios ?? this.audios,
  );

  bool get isEmpty => clips.isEmpty;

  /// Width / height of the frame: the canvas's, or the first video's for
  /// [CanvasFormat.original].
  double get canvasAspectRatio =>
      canvas.aspectRatio ??
      (clips.isEmpty ? 16 / 9 : clips.first.sourceAspectRatio);

  int get durationUs => clips.fold(0, (sum, clip) => sum + clip.durationUs);

  /// Length of all the audios together, which may pass the video's end.
  int get audiosDurationUs =>
      audios.fold(0, (sum, audio) => sum + audio.durationUs);

  /// How far the timeline can be edited: the video, or the audios when they
  /// are longer. Past the video's end nothing plays nor is exported.
  int get timelineEndUs => math.max(durationUs, audiosDurationUs);

  /// Finds the clip under [positionUs]. A position on a cut belongs to the
  /// clip that starts there; the end of the timeline belongs to the last clip.
  /// Returns null for an empty project.
  ClipLocation? locate(int positionUs) => locateIn(clips, positionUs);

  /// Timeline position of [offsetUs] inside the clip at [clipIndex].
  /// Out-of-range values are clamped.
  int globalPosition(int clipIndex, int offsetUs) {
    if (clips.isEmpty) return 0;
    final index = clipIndex.clamp(0, clips.length - 1);
    var positionUs = 0;
    for (var i = 0; i < index; i++) {
      positionUs += clips[i].durationUs;
    }
    return positionUs + offsetUs.clamp(0, clips[index].durationUs);
  }

  @override
  bool operator ==(Object other) {
    if (other is! Project ||
        other.canvas != canvas ||
        other.videoMuted != videoMuted ||
        other.clips.length != clips.length ||
        other.audios.length != audios.length) {
      return false;
    }
    for (var i = 0; i < clips.length; i++) {
      if (other.clips[i] != clips[i]) return false;
    }
    for (var i = 0; i < audios.length; i++) {
      if (other.audios[i] != audios[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    canvas,
    videoMuted,
    Object.hashAll(clips),
    Object.hashAll(audios),
  );
}

/// Finds the item of [track] (clips played back to back) under
/// [positionUs]. A position on a cut belongs to the item that starts there;
/// past the end, to the last item. Null for an empty track.
ClipLocation? locateIn(List<Clip> track, int positionUs) {
  if (track.isEmpty) return null;
  var startUs = 0;
  for (var i = 0; i < track.length; i++) {
    final endUs = startUs + track[i].durationUs;
    if (positionUs < endUs) {
      return ClipLocation(i, positionUs < startUs ? 0 : positionUs - startUs);
    }
    startUs = endUs;
  }
  return ClipLocation(track.length - 1, track.last.durationUs);
}
