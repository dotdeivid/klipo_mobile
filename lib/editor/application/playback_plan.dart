import 'dart:math' as math;

import '../../engine/generated/engine_api.g.dart' show ClipMessage;
import '../domain/clip.dart';
import '../domain/clip_transform.dart';
import '../domain/project.dart';

/// One item of the native playlist: a range of a source (or a picture),
/// where it starts on the timeline, its speed, the gain of its sound and
/// its fades (in timeline time).
class PlaybackItem {
  const PlaybackItem({
    required this.sourceUri,
    required this.sourceDurationUs,
    required this.startUs,
    required this.endUs,
    required this.timelineStartUs,
    this.transform = ClipTransform.identity,
    this.volume = 1,
    this.isImage = false,
    this.fadeInUs = 0,
    this.fadeOutUs = 0,
    this.speed = 1,
  });

  final String sourceUri;
  final int sourceDurationUs;
  final int startUs;
  final int endUs;
  final int timelineStartUs;
  final ClipTransform transform;
  final double volume;
  final bool isImage;
  final int fadeInUs;
  final int fadeOutUs;
  final double speed;

  /// Length on the timeline, after the [speed].
  int get durationUs => _timeline(endUs - startUs);

  /// Source time covered by [timelineUs] of this item.
  int sourceOffset(int timelineUs) =>
      speed == 1 ? timelineUs : (timelineUs * speed).round();

  int _timeline(int sourceUs) =>
      speed == 1 ? sourceUs : (sourceUs / speed).round();

  /// The same item ending at [endUs] of its source, with [fadeOutUs] at its
  /// new end; the fade in is shortened if it no longer fits.
  PlaybackItem cutAt(int endUs, {required int fadeOutUs}) {
    final length = _timeline(endUs - startUs);
    final fadeOut = math.min(fadeOutUs, length);
    return PlaybackItem(
      sourceUri: sourceUri,
      sourceDurationUs: sourceDurationUs,
      startUs: startUs,
      endUs: endUs,
      timelineStartUs: timelineStartUs,
      transform: transform,
      volume: volume,
      isImage: isImage,
      fadeInUs: math.min(fadeInUs, length - fadeOut),
      fadeOutUs: fadeOut,
      speed: speed,
    );
  }

  /// The message sent to the engine.
  ClipMessage toMessage() => ClipMessage(
    sourceUri: sourceUri,
    sourceDurationUs: sourceDurationUs,
    startUs: startUs,
    endUs: endUs,
    volume: volume,
    scale: transform.scale,
    rotationDegrees: transform.rotationDegrees,
    offsetX: transform.offsetX,
    offsetY: transform.offsetY,
    isImage: isImage,
    fadeInUs: fadeInUs,
    fadeOutUs: fadeOutUs,
    speed: speed,
    timelineStartUs: timelineStartUs,
  );

  @override
  bool operator ==(Object other) =>
      other is PlaybackItem &&
      other.sourceUri == sourceUri &&
      other.startUs == startUs &&
      other.endUs == endUs &&
      other.timelineStartUs == timelineStartUs &&
      other.transform == transform &&
      other.volume == volume &&
      other.isImage == isImage &&
      other.fadeInUs == fadeInUs &&
      other.fadeOutUs == fadeOutUs &&
      other.speed == speed;

  @override
  int get hashCode => Object.hash(
    sourceUri,
    startUs,
    endUs,
    timelineStartUs,
    transform,
    volume,
    isImage,
    fadeInUs,
    fadeOutUs,
    speed,
  );
}

/// How a project is played. Consecutive video clips that continue the same
/// source exactly where the previous one ends (a split with nothing removed)
/// become a single item, so playback crosses the cut without seeking; not
/// when a fade sits on the cut. [audioItems] start at their own
/// [PlaybackItem.timelineStartUs], with silence between them, and are cut
/// where the video ends.
class PlaybackPlan {
  PlaybackPlan(
    List<PlaybackItem> items, [
    List<PlaybackItem> audioItems = const [],
  ]) : items = List.unmodifiable(items),
       audioItems = List.unmodifiable(audioItems);

  /// For the preview, which draws each clip's transform itself and applies
  /// the project's video mute live: items carry neither, so moving a clip or
  /// muting does not reload the player.
  factory PlaybackPlan.of(Project project) =>
      PlaybackPlan.ofClips(project.clips, merge: true, audios: project.audios);

  /// For the export: contiguous clips are joined only when they are placed
  /// the same way, and each item carries its transform.
  factory PlaybackPlan.forExport(Project project) => PlaybackPlan.ofClips(
    project.clips,
    merge: true,
    withTransforms: true,
    videoMuted: project.videoMuted,
    audios: project.audios,
  );

  /// One item per clip unless [merge] joins contiguous ones. Clips are only
  /// joined when they sound the same.
  factory PlaybackPlan.ofClips(
    List<Clip> clips, {
    required bool merge,
    bool withTransforms = false,
    bool videoMuted = false,
    List<Clip> audios = const [],
  }) {
    final items = _itemsOf(
      clips,
      merge: merge,
      withTransforms: withTransforms,
      volumeOf: (clip) => videoMuted ? 0.0 : clip.volume,
    );
    final videoEndUs = clips.fold(0, (sum, clip) => sum + clip.durationUs);
    final audioItems = <PlaybackItem>[
      for (final item in _itemsOf(
        audios,
        merge: merge,
        volumeOf: _ownVolume,
        placed: true,
      ))
        if (item.timelineStartUs < videoEndUs)
          item.timelineStartUs + item.durationUs <= videoEndUs
              ? item
              // Cut at the video's end, which keeps nothing of a fade out.
              : item.cutAt(
                  item.startUs +
                      item.sourceOffset(videoEndUs - item.timelineStartUs),
                  fadeOutUs: 0,
                ),
    ];
    return PlaybackPlan(items, audioItems);
  }

  final List<PlaybackItem> items;
  final List<PlaybackItem> audioItems;

  bool sameItemsAs(PlaybackPlan other) =>
      _sameLists(items, other.items, (a, b) => a == b) &&
      _sameLists(audioItems, other.audioItems, (a, b) => a == b);

  /// Whether both plans play the same ranges, whatever their volumes: then
  /// a volume change can be applied without loading the player again.
  bool sameRangesAs(PlaybackPlan other) =>
      _sameLists(items, other.items, _sameRange) &&
      _sameLists(audioItems, other.audioItems, _sameRange);

  static double _ownVolume(Clip clip) => clip.volume;

  static bool _sameRange(PlaybackItem a, PlaybackItem b) =>
      a.sourceUri == b.sourceUri &&
      a.startUs == b.startUs &&
      a.endUs == b.endUs &&
      a.timelineStartUs == b.timelineStartUs &&
      a.transform == b.transform &&
      a.isImage == b.isImage &&
      a.fadeInUs == b.fadeInUs &&
      a.fadeOutUs == b.fadeOutUs &&
      a.speed == b.speed;

  static bool _sameLists(
    List<PlaybackItem> a,
    List<PlaybackItem> b,
    bool Function(PlaybackItem a, PlaybackItem b) same,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!same(a[i], b[i])) return false;
    }
    return true;
  }

  static List<PlaybackItem> _itemsOf(
    List<Clip> clips, {
    required bool merge,
    bool withTransforms = false,
    required double Function(Clip clip) volumeOf,
    bool placed = false,
  }) {
    final items = <PlaybackItem>[];
    var timelineUs = 0;
    for (final clip in clips) {
      // Audios sit at their own start; clips follow each other.
      if (placed) timelineUs = clip.timelineStartUs;
      final last = items.isEmpty ? null : items.last;
      final volume = volumeOf(clip);
      if (merge &&
          last != null &&
          // A gap between audios keeps them apart.
          (!placed || last.timelineStartUs + last.durationUs == timelineUs) &&
          !last.isImage &&
          !clip.isImage &&
          last.fadeOutUs == 0 &&
          clip.fadeInUs == 0 &&
          last.sourceUri == clip.sourceUri &&
          last.endUs == clip.startUs &&
          last.speed == clip.speed &&
          last.volume == volume &&
          (!withTransforms || last.transform == clip.transform)) {
        items.last = last.cutAt(clip.endUs, fadeOutUs: clip.fadeOutUs);
      } else {
        items.add(
          PlaybackItem(
            sourceUri: clip.sourceUri,
            sourceDurationUs: clip.sourceDurationUs,
            startUs: clip.startUs,
            endUs: clip.endUs,
            timelineStartUs: timelineUs,
            transform: withTransforms ? clip.transform : ClipTransform.identity,
            volume: volume,
            isImage: clip.isImage,
            fadeInUs: clip.fadeInUs,
            fadeOutUs: clip.fadeOutUs,
            speed: clip.speed,
          ),
        );
      }
      timelineUs += clip.durationUs;
    }
    return items;
  }

  /// Item and offset under the timeline [positionUs]. A position on a cut
  /// belongs to the item that starts there; the end belongs to the last item.
  ClipLocation? locate(int positionUs) {
    if (items.isEmpty) return null;
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (positionUs < item.timelineStartUs + item.durationUs) {
        return ClipLocation(
          i,
          (positionUs - item.timelineStartUs).clamp(0, item.durationUs),
        );
      }
    }
    return ClipLocation(items.length - 1, items.last.durationUs);
  }

  /// Timeline position of [offsetUs] inside item [itemIndex], clamped.
  int timelinePosition(int itemIndex, int offsetUs) {
    if (items.isEmpty) return 0;
    final item = items[itemIndex.clamp(0, items.length - 1)];
    return item.timelineStartUs + offsetUs.clamp(0, item.durationUs);
  }
}
