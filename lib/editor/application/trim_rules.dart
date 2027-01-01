import '../domain/media_time.dart';
import '../domain/project.dart';
import '../domain/project_edits.dart';

enum TrimEdge { start, end }

/// A handle drag in progress. Edits are computed from [base] so the whole
/// drag becomes a single history step.
class TrimSession {
  const TrimSession({
    required this.clipId,
    required this.edge,
    required this.base,
  });

  final String clipId;
  final TrimEdge edge;
  final Project base;
}

/// The rules of a trim drag. The editor keeps the result as a draft and
/// commits it to history only when the drag ends.
abstract final class TrimRules {
  /// The session dragging [edge] of [clipId] in [project], or null when
  /// [clipId] is neither a clip nor an overlay of it.
  static TrimSession? begin(Project project, String clipId, TrimEdge edge) {
    if (project.findClip(clipId) == null && !project.isOverlay(clipId)) {
      return null;
    }
    return TrimSession(clipId: clipId, edge: edge, base: project);
  }

  /// The project with the dragged edge of a clip or audio moved to [edgeUs]
  /// of its source; overlays locked to what that shifts follow it live.
  static Project draftAt(TrimSession trim, SourceUs edgeUs) =>
      switch (trim.edge) {
        TrimEdge.start => trim.base.trimStart(trim.clipId, edgeUs),
        TrimEdge.end => trim.base.trimEnd(trim.clipId, edgeUs),
      }.followLocked(trim.base);

  /// The project with the dragged edge of an overlay moved to [edgeUs] of
  /// the timeline.
  static Project draftOverlayAt(TrimSession trim, TimelineUs edgeUs) =>
      switch (trim.edge) {
        TrimEdge.start => trim.base.trimOverlayStart(trim.clipId, edgeUs),
        TrimEdge.end => trim.base.trimOverlayEnd(trim.clipId, edgeUs),
      };
}
