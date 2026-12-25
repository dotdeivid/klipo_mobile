import '../domain/clip.dart';
import '../domain/clip_transform.dart';
import '../domain/project.dart';

/// One item of the native playlist: a range of a source and where it starts
/// on the timeline.
class PlaybackItem {
  const PlaybackItem({
    required this.sourceUri,
    required this.startUs,
    required this.endUs,
    required this.timelineStartUs,
    this.transform = ClipTransform.identity,
  });

  final String sourceUri;
  final int startUs;
  final int endUs;
  final int timelineStartUs;
  final ClipTransform transform;

  int get durationUs => endUs - startUs;

  @override
  bool operator ==(Object other) =>
      other is PlaybackItem &&
      other.sourceUri == sourceUri &&
      other.startUs == startUs &&
      other.endUs == endUs &&
      other.timelineStartUs == timelineStartUs &&
      other.transform == transform;

  @override
  int get hashCode =>
      Object.hash(sourceUri, startUs, endUs, timelineStartUs, transform);
}

/// How a project is played. Consecutive clips that continue the same source
/// exactly where the previous one ends (a split with nothing removed) become a
/// single item, so playback crosses the cut without seeking.
class PlaybackPlan {
  PlaybackPlan(List<PlaybackItem> items) : items = List.unmodifiable(items);

  /// For the preview, which draws each clip's transform itself: items do
  /// not carry it, so moving a clip does not reload the player.
  factory PlaybackPlan.of(Project project) =>
      PlaybackPlan.ofClips(project.clips, merge: true);

  /// For the export: contiguous clips are joined only when they are placed
  /// the same way, and each item carries its transform.
  factory PlaybackPlan.forExport(Project project) =>
      PlaybackPlan.ofClips(project.clips, merge: true, withTransforms: true);

  /// One item per clip unless [merge] joins contiguous ones.
  factory PlaybackPlan.ofClips(
    List<Clip> clips, {
    required bool merge,
    bool withTransforms = false,
  }) {
    final items = <PlaybackItem>[];
    var timelineUs = 0;
    for (final clip in clips) {
      final last = items.isEmpty ? null : items.last;
      if (merge &&
          last != null &&
          last.sourceUri == clip.sourceUri &&
          last.endUs == clip.startUs &&
          (!withTransforms || last.transform == clip.transform)) {
        items.last = PlaybackItem(
          sourceUri: last.sourceUri,
          startUs: last.startUs,
          endUs: clip.endUs,
          timelineStartUs: last.timelineStartUs,
          transform: last.transform,
        );
      } else {
        items.add(
          PlaybackItem(
            sourceUri: clip.sourceUri,
            startUs: clip.startUs,
            endUs: clip.endUs,
            timelineStartUs: timelineUs,
            transform: withTransforms ? clip.transform : ClipTransform.identity,
          ),
        );
      }
      timelineUs += clip.durationUs;
    }
    return PlaybackPlan(items);
  }

  final List<PlaybackItem> items;

  bool sameItemsAs(PlaybackPlan other) {
    if (other.items.length != items.length) return false;
    for (var i = 0; i < items.length; i++) {
      if (other.items[i] != items[i]) return false;
    }
    return true;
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
