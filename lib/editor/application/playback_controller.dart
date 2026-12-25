import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../engine/engine_failure.dart';
import '../../engine/video_engine.dart';
import '../domain/clip.dart';
import '../domain/project.dart';
import '../domain/project_edits.dart';
import 'editor_controller.dart';
import 'playback_plan.dart';

/// Display geometry of the preview texture.
class PreviewGeometry {
  const PreviewGeometry({
    required this.aspectRatio,
    required this.quarterTurns,
  });

  /// Width / height of the video as it must be displayed.
  final double aspectRatio;

  /// Clockwise quarter turns the UI must apply to the texture.
  final int quarterTurns;
}

class PlaybackViewState {
  const PlaybackViewState({
    this.textureId,
    this.geometry,
    this.isPlaying = false,
    this.failure,
  });

  final int? textureId;
  final PreviewGeometry? geometry;
  final bool isPlaying;
  final EngineFailure? failure;

  PlaybackViewState copyWith({
    int? textureId,
    PreviewGeometry? geometry,
    bool? isPlaying,
    EngineFailure? failure,
  }) => PlaybackViewState(
    textureId: textureId ?? this.textureId,
    geometry: geometry ?? this.geometry,
    isPlaying: isPlaying ?? this.isPlaying,
    failure: failure ?? this.failure,
  );
}

/// Drives the native preview for the current project. Lives while the editor
/// is shown: disposing it releases the native player.
///
/// Native calls run one after another through a queue, so a seek can never
/// land on a playlist that was replaced after it was requested. Seeks are
/// coalesced: only the latest requested position is ever sent.
class PlaybackController extends Notifier<PlaybackViewState> {
  final _subscriptions = <StreamSubscription<Object>>[];
  Future<void> _queue = Future.value();

  /// Plan of the playlist currently loaded in the native player. Updated when
  /// the queued load runs, so seeks and reports always use the right items.
  PlaybackPlan _loadedPlan = PlaybackPlan(const []);

  /// Plan of the latest load requested, which may still be queued.
  PlaybackPlan _requestedPlan = PlaybackPlan(const []);

  /// Video mute last sent to the player; it outlives loads.
  bool _requestedMuted = false;

  /// Counts the playlists sent to the engine; only the latest is loaded.
  int _loadGeneration = 0;

  // Latest pending seek: a timeline position, or an explicit item location.
  int? _pendingTimelineUs;
  ClipLocation? _pendingLocation;
  bool _seekQueued = false;
  bool _scrubbing = false;

  /// Frame under the playhead when a trim began: it stays there afterwards
  /// unless the trim removed it.
  SourcePoint? _trimAnchor;

  VideoEngine get _engine => ref.read(videoEngineProvider);

  @override
  PlaybackViewState build() {
    final engine = ref.read(videoEngineProvider);
    _subscriptions
      ..add(engine.playbackStates.listen(_onPlaybackState))
      ..add(engine.videoSizes.listen(_onVideoSize))
      ..add(engine.failures.listen(_onFailure));
    ref.onDispose(() {
      for (final subscription in _subscriptions) {
        subscription.cancel();
      }
      engine.disposePreview().ignore();
    });
    ref.listen(editorProvider, _onEditorChanged);
    _start();
    return const PlaybackViewState();
  }

  Future<void> togglePlay() =>
      state.isPlaying ? pause() : _enqueue(_engine.play);

  Future<void> pause() => _enqueue(_engine.pause);

  /// Prepares the preview again at the current position, e.g. after an
  /// export freed its decoders.
  void reload() {
    final int positionUs = ref.read(playbackPositionProvider);
    _load(PlaybackPlan.of(ref.read(editorProvider).project), positionUs);
  }

  /// Starts a user drag over the timeline: pauses and enables scrubbing.
  void beginScrub() {
    _scrubbing = true;
    _enqueue(() async {
      await _engine.pause();
      await _engine.setScrubbing(true);
    });
  }

  /// Moves the preview to the timeline [positionUs].
  void scrubTo(int positionUs) {
    ref.read(playbackPositionProvider.notifier).set(positionUs);
    _pendingTimelineUs = positionUs;
    _pendingLocation = null;
    _scheduleSeek();
  }

  void endScrub() {
    _scrubbing = false;
    _enqueue(() => _engine.setScrubbing(false));
  }

  void _onEditorChanged(EditorState? previous, EditorState next) {
    final previousTrim = previous?.trim;
    final trim = next.trim;
    if (trim != null && trim.base.isAudio(trim.clipId)) {
      // An audio has no frames to show: the player reloads when it ends.
      return;
    }
    if (previousTrim == null && trim != null) {
      _beginTrimPreview(trim);
    } else if (trim != null) {
      _showTrimEdge(trim, next.project);
    } else if (previousTrim != null ||
        !identical(previous?.project, next.project)) {
      final int currentUs = ref.read(playbackPositionProvider);
      var targetUs = next.focusUs ?? currentUs;
      if (previousTrim != null) {
        endScrub();
        final anchor = _trimAnchor;
        _trimAnchor = null;
        if (anchor != null) {
          targetUs = next.project.positionOf(anchor) ?? targetUs;
        }
      }
      final positionUs = targetUs.clamp(0, next.project.timelineEndUs);
      final plan = PlaybackPlan.of(next.project);
      final muted = next.project.videoMuted;
      if (plan.sameRangesAs(_requestedPlan)) {
        // Same playlist (e.g. a clip was only moved on the canvas, or only
        // the sound changed): keep the player as is, at most move the
        // playhead and change the volumes.
        if (!plan.sameItemsAs(_requestedPlan) || muted != _requestedMuted) {
          _setVolumes(plan, muted);
        }
        if (positionUs != currentUs) scrubTo(positionUs);
        return;
      }
      if (muted != _requestedMuted) _setVolumes(_requestedPlan, muted);
      _load(plan, positionUs);
    }
  }

  /// While a handle is dragged the edited clip plays its whole trimmable
  /// range, so the preview can show frames that are currently trimmed away.
  void _beginTrimPreview(TrimSession trim) {
    _scrubbing = true;
    _trimAnchor = trim.base.sourceAt(ref.read(playbackPositionProvider));
    final index = trim.base.indexOfClip(trim.clipId);
    final clip = trim.base.clips[index];
    final clips = [...trim.base.clips];
    clips[index] = clip.copyWith(
      startUs: clip.limitStartUs,
      endUs: clip.limitEndUs,
    );
    final plan = PlaybackPlan.ofClips(clips, merge: false);
    _enqueue(() async {
      await _engine.pause();
      await _engine.setScrubbing(true);
    });
    _load(
      plan,
      null,
      location: ClipLocation(index, _edgeOffsetUs(clip, clip, trim.edge)),
    );
  }

  void _showTrimEdge(TrimSession trim, Project draft) {
    final base = trim.base.clips[trim.base.indexOfClip(trim.clipId)];
    final clip = draft.clips[draft.indexOfClip(trim.clipId)];
    _pendingLocation = ClipLocation(
      trim.base.indexOfClip(trim.clipId),
      _edgeOffsetUs(base, clip, trim.edge),
    );
    _pendingTimelineUs = null;
    _scheduleSeek();
  }

  /// Timeline offset, inside the expanded [base] clip, of the frame shown
  /// for the dragged edge of [clip]. Edges are in source time, which the
  /// clip's speed shortens or stretches on the timeline.
  static int _edgeOffsetUs(Clip base, Clip clip, TrimEdge edge) {
    final sourceUs = switch (edge) {
      TrimEdge.start => clip.startUs,
      TrimEdge.end => math.max(clip.startUs, clip.endUs - 1000),
    };
    return base.timelineOffset(sourceUs - base.limitStartUs);
  }

  /// Loads [plan] at the timeline [positionUs], or at an explicit [location].
  void _load(PlaybackPlan plan, int? positionUs, {ClipLocation? location}) {
    if (positionUs != null) {
      ref.read(playbackPositionProvider.notifier).set(positionUs);
    }
    final target = location ?? plan.locate(positionUs ?? 0);
    if (target == null) return;
    _requestedPlan = plan;
    // Seeks requested for the previous playlist no longer apply.
    _pendingTimelineUs = null;
    _pendingLocation = null;
    final generation = ++_loadGeneration;
    _enqueue(() async {
      // A later playlist is already waiting: loading this one is wasted work.
      if (generation != _loadGeneration) return;
      _loadedPlan = plan;
      return _engine.setClips(
        _toMessages(plan.items),
        audios: _toMessages(plan.audioItems),
        clipIndex: target.clipIndex,
        positionInClipUs: target.offsetUs,
        canvasAspectRatio: ref.read(editorProvider).project.canvasAspectRatio,
      );
    });
  }

  /// Applies the volumes of [plan], whose ranges are the loaded ones, and
  /// the video mute, without reloading.
  /// Plays clip or audio [clipId] at [volume] without editing the project,
  /// so a volume slider is heard while it is dragged.
  void previewVolume(String clipId, double volume) {
    final project = ref.read(editorProvider).project.setVolume(clipId, volume);
    final plan = PlaybackPlan.of(project);
    // Only the gains change: the playlist being played stays.
    if (plan.sameRangesAs(_requestedPlan)) {
      _setVolumes(plan, project.videoMuted);
    }
  }

  void _setVolumes(PlaybackPlan plan, bool muted) {
    _requestedPlan = plan;
    _requestedMuted = muted;
    _enqueue(() {
      _loadedPlan = plan;
      return _engine.setVolumes(
        [for (final item in plan.items) item.volume],
        audioVolumes: [for (final item in plan.audioItems) item.volume],
        muted: muted,
      );
    });
  }

  void _scheduleSeek() {
    if (_seekQueued) return;
    _seekQueued = true;
    _enqueue(() async {
      _seekQueued = false;
      final target =
          _pendingLocation ??
          switch (_pendingTimelineUs) {
            final positionUs? => _loadedPlan.locate(positionUs),
            null => null,
          };
      _pendingTimelineUs = null;
      _pendingLocation = null;
      if (target != null) {
        await _engine.seekTo(target.clipIndex, target.offsetUs);
      }
    });
  }

  Future<void> _start() =>
      _enqueue(() async {
        final textureId = await _engine.createPreview();
        if (!ref.mounted) return;
        state = state.copyWith(textureId: textureId);
      }).then((_) {
        if (!ref.mounted) return;
        final project = ref.read(editorProvider).project;
        final plan = PlaybackPlan.of(project);
        _load(plan, 0);
        // A saved project may open with its videos muted.
        if (project.videoMuted) _setVolumes(plan, true);
      });

  Future<void> _enqueue(Future<void> Function() action) {
    final next = _queue.then((_) async {
      if (!ref.mounted) return;
      try {
        await action();
      } on EngineFailure catch (failure) {
        if (ref.mounted) _onFailure(failure);
      }
    });
    _queue = next;
    return next;
  }

  void _onPlaybackState(PlaybackStateMessage message) {
    if (message.isPlaying != state.isPlaying) {
      state = state.copyWith(isPlaying: message.isPlaying);
    }
    // While scrubbing or trimming the UI drives the position; native reports
    // would make it jump back.
    if (_scrubbing) return;
    final reportedUs = _loadedPlan.timelinePosition(
      message.clipIndex,
      message.positionInClipUs,
    );
    // Past the video's end (over a longer audio) the player rests near the
    // last frame, reporting a slightly earlier position: keep the playhead
    // where the user left it.
    final int currentUs = ref.read(playbackPositionProvider);
    final videoEndUs = _loadedPlan.timelinePosition(
      _loadedPlan.items.length - 1,
      1 << 62,
    );
    if (!message.isPlaying && currentUs > videoEndUs) return;
    ref.read(playbackPositionProvider.notifier).set(reportedUs);
  }

  void _onVideoSize(VideoSizeMessage message) {
    final ratio = message.width * message.pixelAspectRatio / message.height;
    state = state.copyWith(
      geometry: PreviewGeometry(
        aspectRatio: ratio,
        quarterTurns: message.rotationCorrectionDegrees ~/ 90,
      ),
    );
  }

  void _onFailure(EngineFailure failure) =>
      state = state.copyWith(failure: failure);

  /// Items carry no placement: the preview draws it in Flutter.
  static List<ClipMessage> _toMessages(List<PlaybackItem> items) => [
    for (final item in items) item.toMessage(),
  ];
}

final playbackProvider =
    NotifierProvider.autoDispose<PlaybackController, PlaybackViewState>(
      PlaybackController.new,
    );

/// Current timeline position in microseconds. Kept apart from
/// [playbackProvider] so that position ticks only rebuild what shows time.
/// Auto-disposed with the editor, so each session starts at zero.
class PlaybackPositionController extends Notifier<int> {
  @override
  int build() => 0;

  void set(int positionUs) => state = positionUs;
}

final playbackPositionProvider =
    NotifierProvider.autoDispose<PlaybackPositionController, int>(
      PlaybackPositionController.new,
    );
