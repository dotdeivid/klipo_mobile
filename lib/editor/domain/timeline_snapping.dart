import 'media_time.dart';
import 'project.dart';

/// Where pieces dragged along a timeline row (audios, texts, pictures) snap.
///
/// Every row shares the same targets (the playhead and the video's cuts:
/// its start, each clip boundary and its end) and adds the edges of the
/// other pieces on its own row.
abstract final class TimelineSnapping {
  /// Timeline positions where a clip starts or ends, in order and without
  /// repeats: 0, every cut between clips and the end of the video.
  static List<TimelineUs> cutsUs(Project project) {
    final cuts = <TimelineUs>[TimelineUs.zero];
    var at = TimelineUs.zero;
    for (final clip in project.clips) {
      at += clip.durationUs;
      if (at != cuts.last) cuts.add(at);
    }
    return cuts;
  }

  /// Every point a piece of a row may snap to: the playhead, the video's
  /// cuts and [rowEdgesUs], the edges of the row's other pieces.
  static List<TimelineUs> targetsUs({
    required Project project,
    required TimelineUs playheadUs,
    Iterable<TimelineUs> rowEdgesUs = const [],
  }) => {playheadUs, ...cutsUs(project), ...rowEdgesUs}.toList();
}
