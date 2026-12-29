import 'project.dart';

/// Where pieces dragged along a timeline row (audios, texts, pictures) snap.
///
/// Every row shares the same targets (the playhead and the video's cuts:
/// its start, each clip boundary and its end) and adds the edges of the
/// other pieces on its own row.
abstract final class TimelineSnapping {
  /// Timeline positions where a clip starts or ends, in order and without
  /// repeats: 0, every cut between clips and the end of the video.
  static List<int> cutsUs(Project project) {
    final cuts = <int>[0];
    var at = 0;
    for (final clip in project.clips) {
      at += clip.durationUs;
      if (at != cuts.last) cuts.add(at);
    }
    return cuts;
  }

  /// Every point a piece of a row may snap to: the playhead, the video's
  /// cuts and [rowEdgesUs], the edges of the row's other pieces.
  static List<int> targetsUs({
    required Project project,
    required int playheadUs,
    Iterable<int> rowEdgesUs = const [],
  }) => {playheadUs, ...cutsUs(project), ...rowEdgesUs}.toList();
}
