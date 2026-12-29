import '../domain/audio_edits.dart';
import '../domain/clip.dart';
import '../domain/clip_transform.dart';
import '../domain/project.dart';
import '../domain/project_queries.dart';
import 'playback_item.dart';

export 'playback_item.dart';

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
  factory PlaybackPlan.of(Project project) => PlaybackPlan.ofClips(
    project.clipsAsPlayed,
    merge: true,
    spans: project.transitionSpans,
    audios: project.audios,
  );

  /// For the export: contiguous clips are joined only when they are placed
  /// the same way, and each item carries its transform.
  factory PlaybackPlan.forExport(Project project) => PlaybackPlan.ofClips(
    project.clipsAsPlayed,
    merge: true,
    withTransforms: true,
    spans: project.transitionSpans,
    videoMuted: project.videoMuted,
    audios: project.audios,
  );

  /// One item per clip unless [merge] joins contiguous ones. Clips are only
  /// joined when they sound the same.
  factory PlaybackPlan.ofClips(
    List<VisualClip> clips, {
    required bool merge,
    bool withTransforms = false,
    bool videoMuted = false,
    List<AudioClip> audios = const [],
    List<TransitionSpans> spans = const [],
  }) {
    final items = _itemsOf(
      clips,
      merge: merge,
      spans: spans,
      withTransforms: withTransforms,
      volumeOf: (clip) => videoMuted ? 0.0 : clip.volume,
    );
    final videoEndUs = clips.fold(0, (sum, clip) => sum + clip.durationUs);
    final audioItems = <PlaybackItem>[
      for (final item in _itemsOf(
        // An audio slid before the start plays only what is after 0.
        [
          for (final audio in audios)
            if (audio.timelineStartUs + audio.durationUs > 0)
              audioFromZero(audio),
        ],
        merge: merge,
        volumeOf: _ownVolume,
        placed: true,
      ))
        ?_withinVideo(item, videoEndUs),
    ];
    return PlaybackPlan(items, audioItems);
  }

  final List<PlaybackItem> items;
  final List<PlaybackItem> audioItems;

  bool sameItemsAs(PlaybackPlan other) =>
      _sameLists(items, other.items, (a, b) => a == b) &&
      _sameLists(audioItems, other.audioItems, (a, b) => a == b);

  /// Whether both plans play the same ranges, whatever their volumes,
  /// filters, adjustments and clip fades: then those can be applied without loading the
  /// player again. The fades of audios are part of their range.
  bool sameRangesAs(PlaybackPlan other) =>
      _sameLists(items, other.items, _sameRange) &&
      _sameLists(
        audioItems,
        other.audioItems,
        (a, b) => _sameRange(a, b) && a.fades == b.fades,
      );

  static double _ownVolume(Clip clip) => clip.volume;

  /// Audio [item] cut at [videoEndUs], which keeps nothing of a fade out;
  /// null when it starts after it.
  static PlaybackItem? _withinVideo(PlaybackItem item, int videoEndUs) {
    final startUs = item.timelineStartUs;
    if (startUs >= videoEndUs) return null;
    if (startUs + item.durationUs <= videoEndUs) return item;
    return item.cutAt(
      item.startUs + item.sourceOffset(videoEndUs - startUs),
      fadeOutUs: 0,
    );
  }

  static bool _sameRange(PlaybackItem a, PlaybackItem b) =>
      a.sourceUri == b.sourceUri &&
      a.startUs == b.startUs &&
      a.endUs == b.endUs &&
      a.timelineStartUs == b.timelineStartUs &&
      a.transform == b.transform &&
      a.isImage == b.isImage &&
      a.speed == b.speed;

  /// Whether both plans fade the clips the same way, item by item (the
  /// user's fades and the transitions together).
  bool sameFadesAs(PlaybackPlan other) =>
      _sameLists(items, other.items, (a, b) => a.fades == b.fades);

  /// Whether both plans zoom and blur the clips the same way, item by item.
  bool sameSpansAs(PlaybackPlan other) =>
      _sameLists(items, other.items, (a, b) => a.spans == b.spans);

  /// Whether both plans draw the same color filters, item by item.
  bool sameFiltersAs(PlaybackPlan other) =>
      _sameLists(items, other.items, (a, b) => a.filter == b.filter);

  /// Whether both plans adjust the colors the same way, item by item.
  bool sameAdjustsAs(PlaybackPlan other) =>
      _sameLists(items, other.items, (a, b) => a.adjust == b.adjust);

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

  /// What a clip looks like: an audio has no picture to place or color.
  static ({ClipTransform transform, String? filter, ClipAdjust adjust}) _lookOf(
    Clip clip,
  ) => switch (clip) {
    VisualClip() => (
      transform: clip.transform,
      filter: clip.filter,
      adjust: clip.adjust,
    ),
    AudioClip() => (
      transform: ClipTransform.identity,
      filter: null,
      adjust: ClipAdjust.neutral,
    ),
  };

  static List<PlaybackItem> _itemsOf(
    List<Clip> clips, {
    required bool merge,
    bool withTransforms = false,
    required double Function(Clip clip) volumeOf,
    bool placed = false,
    List<TransitionSpans> spans = const [],
  }) {
    final items = <PlaybackItem>[];
    var timelineUs = 0;
    for (var i = 0; i < clips.length; i++) {
      final clip = clips[i];
      final clipSpans = i < spans.length ? spans[i] : TransitionSpans.none;
      // Audios sit at their own start; clips follow each other.
      if (placed && clip is AudioClip) timelineUs = clip.timelineStartUs;
      final look = _lookOf(clip);
      final last = items.isEmpty ? null : items.last;
      final volume = volumeOf(clip);
      if (merge &&
          last != null &&
          // A gap between audios keeps them apart.
          (!placed || last.timelineStartUs + last.durationUs == timelineUs) &&
          !last.isImage &&
          !clip.isImage &&
          last.fades.outUs == 0 &&
          clip.fades.inUs == 0 &&
          last.spans.zoom.outUs == 0 &&
          last.spans.blur.outUs == 0 &&
          clipSpans.zoom.inUs == 0 &&
          clipSpans.blur.inUs == 0 &&
          last.speed.rampOutUs == 0 &&
          clip.speed.rampInUs == 0 &&
          last.sourceUri == clip.sourceUri &&
          last.endUs == clip.startUs &&
          last.bodySpeed == clip.speed.bodySpeed &&
          last.filter == look.filter &&
          last.adjust == look.adjust &&
          last.volume == volume &&
          (!withTransforms || last.transform == look.transform)) {
        items.last = last.cutAt(
          clip.endUs,
          fadeOutUs: clip.fades.outUs,
          rampOutUs: clip.speed.rampOutUs,
          rampOutSpeed: clip.speed.rampOutSpeed,
          endSpans: clipSpans,
        );
      } else {
        items.add(
          PlaybackItem(
            sourceUri: clip.sourceUri,
            sourceDurationUs: clip.sourceDurationUs,
            startUs: clip.startUs,
            endUs: clip.endUs,
            timelineStartUs: timelineUs,
            transform: withTransforms ? look.transform : ClipTransform.identity,
            volume: volume,
            isImage: clip.isImage,
            fades: clip.fades,
            speed: clip.speed,
            filter: look.filter,
            adjust: look.adjust,
            spans: clipSpans,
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
