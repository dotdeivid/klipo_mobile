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
/// on a [canvas].
class Project {
  Project([List<Clip> clips = const [], this.canvas = CanvasFormat.original])
    : clips = List.unmodifiable(clips);

  final List<Clip> clips;
  final CanvasFormat canvas;

  Project copyWith({List<Clip>? clips, CanvasFormat? canvas}) =>
      Project(clips ?? this.clips, canvas ?? this.canvas);

  bool get isEmpty => clips.isEmpty;

  /// Width / height of the frame: the canvas's, or the first video's for
  /// [CanvasFormat.original].
  double get canvasAspectRatio =>
      canvas.aspectRatio ??
      (clips.isEmpty ? 16 / 9 : clips.first.sourceAspectRatio);

  int get durationUs => clips.fold(0, (sum, clip) => sum + clip.durationUs);

  /// Finds the clip under [positionUs]. A position on a cut belongs to the
  /// clip that starts there; the end of the timeline belongs to the last clip.
  /// Returns null for an empty project.
  ClipLocation? locate(int positionUs) {
    if (clips.isEmpty) return null;
    var clipStartUs = 0;
    for (var i = 0; i < clips.length; i++) {
      final clipEndUs = clipStartUs + clips[i].durationUs;
      if (positionUs < clipEndUs) {
        return ClipLocation(
          i,
          positionUs < clipStartUs ? 0 : positionUs - clipStartUs,
        );
      }
      clipStartUs = clipEndUs;
    }
    return ClipLocation(clips.length - 1, clips.last.durationUs);
  }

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
    if (other is! Project || other.clips.length != clips.length) return false;
    for (var i = 0; i < clips.length; i++) {
      if (other.clips[i] != clips[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(clips);
}
