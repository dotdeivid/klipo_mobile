import '../domain/media_time.dart';
import '../domain/project.dart';
import 'playback_plan.dart';

/// Coalesces the seeks asked while the player is busy: only the latest
/// requested position is ever sent. A position is a timeline time, or an
/// explicit item location (a trim preview shows frames no plan position
/// maps to).
class SeekCoalescer {
  TimelineUs? _timelineUs;
  ClipLocation? _location;
  bool _queued = false;

  /// Asks for the timeline [positionUs]. Returns whether a seek must be
  /// queued now (none is waiting yet).
  bool toTimeline(TimelineUs positionUs) {
    _timelineUs = positionUs;
    _location = null;
    return _markQueued();
  }

  /// Asks for the item [location]. Returns whether a seek must be queued now.
  bool toLocation(ClipLocation location) {
    _location = location;
    _timelineUs = null;
    return _markQueued();
  }

  /// Forgets the pending position: it was meant for a playlist that is being
  /// replaced. A seek already queued still runs and finds nothing to do.
  void clear() {
    _timelineUs = null;
    _location = null;
  }

  /// Takes the position to seek to, resolved on [loaded] (the plan the
  /// player holds when the queued seek runs), and lets the next request queue
  /// a new seek. Null when nothing is pending.
  ClipLocation? take(PlaybackPlan loaded) {
    _queued = false;
    final target =
        _location ??
        switch (_timelineUs) {
          final positionUs? => loaded.locate(positionUs),
          null => null,
        };
    clear();
    return target;
  }

  bool _markQueued() {
    if (_queued) return false;
    return _queued = true;
  }
}
