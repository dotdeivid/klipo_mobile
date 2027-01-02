import 'canvas_format.dart';
import 'clip.dart';
import 'overlay.dart';

/// Where a timeline position falls: a clip index and an offset inside it.
class ClipLocation {
  const ClipLocation(this.clipIndex, this.offsetUs);

  final int clipIndex;
  final TimelineUs offsetUs;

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
    CanvasFormat canvas = CanvasFormat.original,
    bool videoMuted = false,
    List<AudioClip> audios = const [],
    List<Overlay> overlays = const [],
  ]) : this._(
         List.unmodifiable(clips),
         canvas,
         videoMuted,
         List.unmodifiable(audios),
         List.unmodifiable(overlays),
       );

  /// Takes lists that are already unmodifiable, without copying them again:
  /// an edit changes one list and shares the others with the project it
  /// comes from.
  Project._(
    this.clips,
    this.canvas,
    this.videoMuted,
    this.audios,
    this.overlays,
  );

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
  }) => Project._(
    clips == null ? this.clips : List.unmodifiable(clips),
    canvas ?? this.canvas,
    videoMuted ?? this.videoMuted,
    audios == null ? this.audios : List.unmodifiable(audios),
    overlays == null ? this.overlays : List.unmodifiable(overlays),
  );

  /// Index of every clip and audio by id, built on first use: a drag asks
  /// for several of them on the same project.
  late final Map<String, int> _clipIndexById = {
    for (var i = 0; i < clips.length; i++) clips[i].id: i,
  };
  late final Map<String, int> _audioIndexById = {
    for (var i = 0; i < audios.length; i++) audios[i].id: i,
  };
  late final Map<String, int> _overlayIndexById = {
    for (var i = 0; i < overlays.length; i++) overlays[i].id: i,
  };

  /// Where each video clip starts on the timeline, plus where the last one
  /// ends: [clips].length + 1 values, so positions are found by binary search.
  late final List<TimelineUs> _clipStartsUs = () {
    final starts = List.filled(clips.length + 1, TimelineUs.zero);
    for (var i = 0; i < clips.length; i++) {
      starts[i + 1] = starts[i] + clips[i].durationUs;
    }
    return starts;
  }();

  /// Index of the video clip [clipId] in [clips], or -1.
  int indexOfClip(String clipId) => _clipIndexById[clipId] ?? -1;

  /// Index of the audio [audioId] in [audios], or -1.
  int indexOfAudio(String audioId) => _audioIndexById[audioId] ?? -1;

  /// Index of the overlay [id] in [overlays], or -1.
  int indexOfOverlay(String id) => _overlayIndexById[id] ?? -1;

  /// Timeline position where the clip at [index] starts.
  TimelineUs clipStartUs(int index) => _clipStartsUs[index];

  bool get isEmpty => clips.isEmpty;

  /// [overlays] in paint and export order: pictures under texts. Worked out
  /// once per project: the preview asks for it on every frame.
  late final List<Overlay> overlaysInDrawOrder = List.unmodifiable(
    inDrawOrder(overlays),
  );

  /// Width / height of the frame: the canvas's, or the first video's for
  /// [CanvasFormat.original].
  double get canvasAspectRatio =>
      canvas.aspectRatio ??
      (clips.isEmpty ? 16 / 9 : clips.first.sourceAspectRatio);

  TimelineUs get durationUs => _clipStartsUs.last;

  /// Where the audio row ends (the last audio's end), which may pass the
  /// video's end.
  TimelineUs get audiosDurationUs => audios.isEmpty
      ? TimelineUs.zero
      : audios.last.timelineStartUs + audios.last.durationUs;

  /// How far the timeline can be edited: the video, or the audios when they
  /// are longer. Past the video's end nothing plays nor is exported.
  TimelineUs get timelineEndUs => durationUs.max(audiosDurationUs);

  /// Whether an audio or overlay runs past the video's end, where the export
  /// cuts it.
  bool get hasContentPastVideo =>
      audiosDurationUs > durationUs ||
      overlays.any((o) => o.startUs + o.durationUs > durationUs);

  /// Finds the clip under [positionUs]. A position on a cut belongs to the
  /// clip that starts there; the end of the timeline belongs to the last clip.
  /// Returns null for an empty project.
  ClipLocation? locate(TimelineUs positionUs) {
    if (clips.isEmpty) return null;
    final starts = _clipStartsUs;
    if (positionUs >= starts.last) {
      return ClipLocation(clips.length - 1, clips.last.durationUs);
    }
    if (positionUs.isNegative) return const ClipLocation(0, TimelineUs.zero);
    // The last clip starting at or before the position.
    var low = 0;
    var high = clips.length - 1;
    while (low < high) {
      final mid = (low + high + 1) >> 1;
      if (starts[mid] <= positionUs) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return ClipLocation(low, positionUs - starts[low]);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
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
