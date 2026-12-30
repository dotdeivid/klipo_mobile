import '../domain/audio_edits.dart';
import '../domain/clip.dart';
import '../domain/project.dart';
import '../domain/project_queries.dart';
import 'playback_item.dart';

export 'playback_item.dart';

/// What of a plan the player can change while it plays, without loading it
/// again (see [PlaybackPlan.liveChangesFrom]).
enum LiveAspect { filters, adjusts, fades, spans, sound }

/// How a project is played. Consecutive video clips that continue the same
/// source exactly where the previous one ends (a split with nothing removed)
/// become a single item, so playback crosses the cut without seeking; not
/// when a fade sits on the cut. [audioItems] start at their own
/// [PlaybackItem.timelineStartUs], with silence between them, and are cut
/// where the video ends.
class PlaybackPlan {
  PlaybackPlan(
    List<VisualPlaybackItem> items, [
    List<AudioPlaybackItem> audioItems = const [],
  ]) : items = List.unmodifiable(items),
       audioItems = List.unmodifiable(audioItems),
       _visualStarts = null,
       _soundStarts = null;

  PlaybackPlan._(
    List<VisualPlaybackItem> items,
    List<AudioPlaybackItem> audioItems,
    this._visualStarts,
    this._soundStarts,
  ) : items = List.unmodifiable(items),
      audioItems = List.unmodifiable(audioItems);

  /// For the preview, which draws each clip's transform itself and applies
  /// the project's video mute live: items carry neither, so moving a clip or
  /// muting does not reload the player.
  ///
  /// With [keepCutsOf] (the plan the player holds while a slider is dragged),
  /// clips that plan keeps apart stay apart even if the draft makes them
  /// equal again, so crossing a neighbour's value does not change the
  /// playlist: the drag stays a live edit instead of reloading the player.
  factory PlaybackPlan.of(Project project, {PlaybackPlan? keepCutsOf}) =>
      PlaybackPlan._build(
        project.clipsAsPlayed,
        merge: true,
        spans: project.transitionSpans,
        audios: project.audios,
        keep: keepCutsOf,
      );

  /// For the export: contiguous clips are joined only when they are placed
  /// the same way, and each item carries its transform.
  factory PlaybackPlan.forExport(Project project) => PlaybackPlan._build(
    project.clipsAsPlayed,
    merge: true,
    withTransforms: true,
    spans: project.transitionSpans,
    videoMuted: project.videoMuted,
    audios: project.audios,
  );

  /// One item per clip, none joined and no audio: the playlist of a trim
  /// preview.
  factory PlaybackPlan.unmerged(List<VisualClip> clips) =>
      PlaybackPlan._build(clips, merge: false);

  factory PlaybackPlan._build(
    List<VisualClip> clips, {
    required bool merge,
    bool withTransforms = false,
    bool videoMuted = false,
    List<AudioClip> audios = const [],
    List<TransitionSpans> spans = const [],
    PlaybackPlan? keep,
  }) {
    final visuals = [
      for (
        var i = 0, startUs = TimelineUs.zero;
        i < clips.length;
        startUs += clips[i].durationUs, i++
      )
        VisualPlaybackItem.fromClip(
          clips[i],
          timelineStartUs: startUs,
          spans: i < spans.length ? spans[i] : TransitionSpans.none,
          withTransforms: withTransforms,
          videoMuted: videoMuted,
        ),
    ];
    final videoEndUs = clips.fold(
      TimelineUs.zero,
      (sum, clip) => sum + clip.durationUs,
    );
    final sounds = [
      // An audio slid before the start plays only what is after 0.
      for (final audio in audios)
        if ((audio.timelineStartUs + audio.durationUs).isPositive)
          AudioPlaybackItem.fromClip(audioFromZero(audio)),
    ];
    final visualStarts = <int>{};
    final soundStarts = <int>{};
    final keptVisuals = keep?._visualStarts;
    final keptSounds = keep?._soundStarts;
    final mergedVisuals = merge
        ? _merged(
            visuals,
            withTransforms,
            visualStarts,
            keptVisuals?.length == visuals.length ? keptVisuals : null,
          )
        : visuals;
    final mergedSounds = merge
        ? _merged(
            sounds,
            withTransforms,
            soundStarts,
            keptSounds?.length == sounds.length ? keptSounds : null,
          )
        : sounds;
    return PlaybackPlan._(
      mergedVisuals,
      [for (final item in mergedSounds) ?_withinVideo(item, videoEndUs)],
      merge
          ? visuals.indexed.map((e) => visualStarts.contains(e.$1)).toList()
          : null,
      merge
          ? sounds.indexed.map((e) => soundStarts.contains(e.$1)).toList()
          : null,
    );
  }

  /// For each item before joining, whether it starts an item of the plan.
  final List<bool>? _visualStarts;
  final List<bool>? _soundStarts;

  /// [items] with each one that [PlaybackItem.canMergeWith] the previous
  /// joined into it, except where [kept] says the item starts one. Adds to
  /// [starts] the index of each item that starts a joined one.
  static List<T> _merged<T extends PlaybackItem>(
    List<T> items,
    bool withTransforms,
    Set<int> starts,
    List<bool>? kept,
  ) {
    final merged = <T>[];
    for (final (index, item) in items.indexed) {
      final last = merged.isEmpty ? null : merged.last;
      if (last != null &&
          !(kept?[index] ?? false) &&
          last.canMergeWith(item, withTransforms: withTransforms)) {
        merged.last = last.cutAt(
          item.endUs,
          fadeOutUs: item.fades.outUs,
          rampOutUs: item.speed.rampOutUs,
          rampOutSpeed: item.speed.rampOutSpeed,
          rampOutFadeUs: item.speed.rampOutFadeUs,
          endSpans: item is VisualPlaybackItem
              ? item.spans
              : TransitionSpans.none,
        ) as T;
      } else {
        starts.add(index);
        merged.add(item);
      }
    }
    return merged;
  }

  final List<VisualPlaybackItem> items;
  final List<AudioPlaybackItem> audioItems;

  /// The same plan with every item silent, e.g. while the microphone records.
  PlaybackPlan silenced() => PlaybackPlan(
    [for (final item in items) item.withVolume(0)],
    [for (final item in audioItems) item.withVolume(0)],
  );

  /// Whether both plans play the same ranges, whatever their volumes,
  /// filters, adjustments and clip fades (of videos and audios): then those
  /// can be applied without loading the player again.
  bool sameRangesAs(PlaybackPlan other) =>
      _sameLists(items, other.items, _sameRange) &&
      _sameLists(audioItems, other.audioItems, _sameRange);

  /// Whether both plans agree on [aspect], item by item.
  bool sameAspect(LiveAspect aspect, PlaybackPlan other) => switch (aspect) {
    LiveAspect.filters => _sameLists(
      items,
      other.items,
      (a, b) => a.filter == b.filter,
    ),
    LiveAspect.adjusts => _sameLists(
      items,
      other.items,
      (a, b) => a.adjust == b.adjust,
    ),
    LiveAspect.fades =>
      _sameLists(items, other.items, (a, b) => a.fades == b.fades) &&
          _sameLists(
            audioItems,
            other.audioItems,
            (a, b) => a.fades == b.fades,
          ),
    LiveAspect.spans => _sameLists(
      items,
      other.items,
      (a, b) => a.spans == b.spans,
    ),
    LiveAspect.sound =>
      _sameLists(items, other.items, (a, b) => a.volume == b.volume) &&
          _sameLists(
            audioItems,
            other.audioItems,
            (a, b) => a.volume == b.volume,
          ),
  };

  /// The aspects in which this plan differs from [other], which must play
  /// the same ranges ([sameRangesAs]).
  Set<LiveAspect> liveChangesFrom(PlaybackPlan other) => {
    for (final aspect in LiveAspect.values)
      if (!sameAspect(aspect, other)) aspect,
  };

  /// Audio [item] cut at [videoEndUs], which keeps nothing of a fade out;
  /// null when it starts after it.
  static AudioPlaybackItem? _withinVideo(
    AudioPlaybackItem item,
    TimelineUs videoEndUs,
  ) {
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
      a.speed == b.speed &&
      switch ((a, b)) {
        (final VisualPlaybackItem a, final VisualPlaybackItem b) =>
          a.transform == b.transform && a.isImage == b.isImage,
        (AudioPlaybackItem(), AudioPlaybackItem()) => true,
        _ => false,
      };

  static bool _sameLists<T extends PlaybackItem>(
    List<T> a,
    List<T> b,
    bool Function(T a, T b) same,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!same(a[i], b[i])) return false;
    }
    return true;
  }

  /// Item and offset under the timeline [positionUs]. A position on a cut
  /// belongs to the item that starts there; the end belongs to the last item.
  ClipLocation? locate(TimelineUs positionUs) {
    if (items.isEmpty) return null;
    final ends = _endsUs;
    // The first item that ends after the position.
    var low = 0;
    var high = items.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (positionUs < ends[mid]) {
        high = mid;
      } else {
        low = mid + 1;
      }
    }
    if (low == items.length) {
      return ClipLocation(items.length - 1, items.last.durationUs);
    }
    final item = items[low];
    return ClipLocation(
      low,
      (positionUs - item.timelineStartUs).clamp(
        TimelineUs.zero,
        item.durationUs,
      ),
    );
  }

  /// Where each item ends on the timeline, ascending: what [locate] searches.
  late final List<TimelineUs> _endsUs = [
    for (final item in items) item.timelineStartUs + item.durationUs,
  ];

  /// Where the last item ends on the timeline: the end of the video; 0 when
  /// there is nothing to play.
  TimelineUs get endUs => items.isEmpty ? TimelineUs.zero : _endsUs.last;

  /// Timeline position of [offsetUs] inside item [itemIndex], clamped.
  TimelineUs timelinePosition(int itemIndex, TimelineUs offsetUs) {
    if (items.isEmpty) return TimelineUs.zero;
    final item = items[itemIndex.clamp(0, items.length - 1)];
    return item.timelineStartUs +
        offsetUs.clamp(TimelineUs.zero, item.durationUs);
  }
}
