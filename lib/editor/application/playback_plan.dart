import 'dart:math' as math;

import '../../engine/generated/engine_api.g.dart' show ClipMessage;
import '../domain/clip.dart';
import '../domain/clip_transform.dart';
import '../domain/project.dart';
import '../domain/speed_curve.dart';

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
    this.speedRampInUs = 0,
    this.speedRampInSpeed = 1,
    this.speedRampOutUs = 0,
    this.speedRampOutSpeed = 1,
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
  final int speedRampInUs;
  final double speedRampInSpeed;
  final int speedRampOutUs;
  final double speedRampOutSpeed;

  /// Speed of the middle of the item (see [SpeedCurve.bodySpeed]).
  double get bodySpeed => speedRampInUs > 0 ? speedRampInSpeed : speed;

  /// Length on the timeline, after the [speed] and its ramps.
  int get durationUs => _curve(endUs).durationUs;

  /// Source time covered by [timelineUs] of this item.
  int sourceOffset(int timelineUs) => _curve(endUs).sourceAt(timelineUs);

  /// The speed curve of this item's range cut at [endUs].
  SpeedCurve _curve(int endUs, {int? rampOutUs, double? rampOutSpeed}) =>
      SpeedCurve(
        sourceSpanUs: endUs - startUs,
        speed: speed,
        rampInUs: speedRampInUs,
        rampInSpeed: speedRampInSpeed,
        rampOutUs: rampOutUs ?? speedRampOutUs,
        rampOutSpeed: rampOutSpeed ?? speedRampOutSpeed,
      );

  /// The same item ending at [endUs] of its source, with [fadeOutUs] and
  /// [speedRampOutUs] at its new end; the fade in is shortened if it no
  /// longer fits.
  PlaybackItem cutAt(
    int endUs, {
    required int fadeOutUs,
    int speedRampOutUs = 0,
    double speedRampOutSpeed = 1,
  }) {
    final (rampIn, rampOut) = SpeedCurve.clampRamps(
      sourceSpanUs: endUs - startUs,
      speed: speed,
      inUs: speedRampInUs,
      inSpeed: speedRampInSpeed,
      outUs: speedRampOutUs,
      outSpeed: speedRampOutSpeed,
    );
    final length = _curve(
      endUs,
      rampOutUs: rampOut,
      rampOutSpeed: speedRampOutSpeed,
    ).durationUs;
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
      speedRampInUs: rampIn,
      speedRampInSpeed: speedRampInSpeed,
      speedRampOutUs: rampOut,
      speedRampOutSpeed: speedRampOutSpeed,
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
    speedRampInUs: speedRampInUs,
    speedRampInSpeed: speedRampInSpeed,
    speedRampOutUs: speedRampOutUs,
    speedRampOutSpeed: speedRampOutSpeed,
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
      other.speed == speed &&
      other.speedRampInUs == speedRampInUs &&
      other.speedRampInSpeed == speedRampInSpeed &&
      other.speedRampOutUs == speedRampOutUs &&
      other.speedRampOutSpeed == speedRampOutSpeed;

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
    speedRampInUs,
    speedRampInSpeed,
    speedRampOutUs,
    speedRampOutSpeed,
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
      a.speed == b.speed &&
      a.speedRampInUs == b.speedRampInUs &&
      a.speedRampInSpeed == b.speedRampInSpeed &&
      a.speedRampOutUs == b.speedRampOutUs &&
      a.speedRampOutSpeed == b.speedRampOutSpeed;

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
          last.speedRampOutUs == 0 &&
          clip.speedRampInUs == 0 &&
          last.sourceUri == clip.sourceUri &&
          last.endUs == clip.startUs &&
          last.bodySpeed == clip.curve.bodySpeed &&
          last.volume == volume &&
          (!withTransforms || last.transform == clip.transform)) {
        items.last = last.cutAt(
          clip.endUs,
          fadeOutUs: clip.fadeOutUs,
          speedRampOutUs: clip.speedRampOutUs,
          speedRampOutSpeed: clip.speedRampOutSpeed,
        );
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
            speedRampInUs: clip.speedRampInUs,
            speedRampInSpeed: clip.speedRampInSpeed,
            speedRampOutUs: clip.speedRampOutUs,
            speedRampOutSpeed: clip.speedRampOutSpeed,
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
