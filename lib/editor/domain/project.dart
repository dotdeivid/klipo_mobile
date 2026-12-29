import 'dart:math' as math;

import 'canvas_format.dart';
import 'clip.dart';
import 'overlay.dart';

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
/// [audios] sit on one row at their [Clip.timelineStartUs], sorted by start
/// and never overlapping, with silent gaps between them; they are mixed with
/// the videos' sound and cut where the video ends.
/// [overlays] (texts and pictures) are drawn over the video in list order;
/// they may overlap in time, and like the audios they are cut where the video
/// ends: they never lengthen the project.
class Project {
  Project([
    List<VisualClip> clips = const [],
    this.canvas = CanvasFormat.original,
    this.videoMuted = false,
    List<AudioClip> audios = const [],
    List<Overlay> overlays = const [],
  ]) : clips = List.unmodifiable(clips),
       audios = List.unmodifiable(audios),
       overlays = List.unmodifiable(overlays);

  final List<VisualClip> clips;
  final CanvasFormat canvas;
  final bool videoMuted;
  final List<AudioClip> audios;
  final List<Overlay> overlays;

  Project copyWith({
    List<VisualClip>? clips,
    CanvasFormat? canvas,
    bool? videoMuted,
    List<AudioClip>? audios,
    List<Overlay>? overlays,
  }) => Project(
    clips ?? this.clips,
    canvas ?? this.canvas,
    videoMuted ?? this.videoMuted,
    audios ?? this.audios,
    overlays ?? this.overlays,
  );

  bool get isEmpty => clips.isEmpty;

  /// [overlays] in paint and export order: pictures under texts.
  List<Overlay> get overlaysInDrawOrder => inDrawOrder(overlays);

  /// Width / height of the frame: the canvas's, or the first video's for
  /// [CanvasFormat.original].
  double get canvasAspectRatio =>
      canvas.aspectRatio ??
      (clips.isEmpty ? 16 / 9 : clips.first.sourceAspectRatio);

  int get durationUs => clips.fold(0, (sum, clip) => sum + clip.durationUs);

  /// Where the audio row ends (the last audio's end), which may pass the
  /// video's end.
  int get audiosDurationUs =>
      audios.isEmpty ? 0 : audios.last.timelineStartUs + audios.last.durationUs;

  /// How far the timeline can be edited: the video, or the audios when they
  /// are longer. Past the video's end nothing plays nor is exported.
  int get timelineEndUs => math.max(durationUs, audiosDurationUs);

  /// Whether an audio or overlay runs past the video's end, where the export
  /// cuts it.
  bool get hasContentPastVideo =>
      audiosDurationUs > durationUs ||
      overlays.any((o) => o.startUs + o.durationUs > durationUs);

  /// Finds the clip under [positionUs]. A position on a cut belongs to the
  /// clip that starts there; the end of the timeline belongs to the last clip.
  /// Returns null for an empty project.
  ClipLocation? locate(int positionUs) => locateIn(clips, positionUs);

  @override
  bool operator ==(Object other) {
    if (other is! Project ||
        other.canvas != canvas ||
        other.videoMuted != videoMuted ||
        other.clips.length != clips.length ||
        other.audios.length != audios.length ||
        other.overlays.length != overlays.length) {
      return false;
    }
    for (var i = 0; i < clips.length; i++) {
      if (other.clips[i] != clips[i]) return false;
    }
    for (var i = 0; i < audios.length; i++) {
      if (other.audios[i] != audios[i]) return false;
    }
    for (var i = 0; i < overlays.length; i++) {
      if (other.overlays[i] != overlays[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    canvas,
    videoMuted,
    Object.hashAll(clips),
    Object.hashAll(audios),
    Object.hashAll(overlays),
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
