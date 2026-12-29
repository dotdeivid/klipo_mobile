import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../export/domain/export_failure.dart';
import '../../engine/engine_providers.dart';
import '../domain/clip_adjust.dart';
import '../domain/project.dart';
import '../domain/project_edits.dart';
import 'editor_controller.dart';
import 'playback_command_queue.dart';
import 'playback_plan.dart';
import 'playback_state.dart';
import 'trim_preview_session.dart';

export 'playback_state.dart';

/// Drives the native preview for the current project. Lives while the editor
/// is shown: disposing it releases the native player.
///
/// Native calls run one after another through a queue, so a seek can never
/// land on a playlist that was replaced after it was requested. Seeks are
/// coalesced: only the latest requested position is ever sent.
class PlaybackController extends Notifier<PlaybackViewState> {
  final _subscriptions = <StreamSubscription<Object>>[];
  late final _queue = PlaybackCommandQueue(
    isActive: () => ref.mounted,
    onFailure: _onFailure,
  );
  final _trim = TrimPreviewSession();

  /// Plan of the playlist currently loaded in the native player. Updated when
  /// the queued load runs, so seeks and reports always use the right items.
  PlaybackPlan _loadedPlan = PlaybackPlan(const []);

  /// Plan of the latest load requested, which may still be queued.
  PlaybackPlan _requestedPlan = PlaybackPlan(const []);

  /// Video mute last sent to the player; it outlives loads.
  bool _requestedMuted = false;

  // Latest pending seek: a timeline position, or an explicit item location.
  int? _pendingTimelineUs;
  ClipLocation? _pendingLocation;
  bool _seekQueued = false;
  bool _scrubbing = false;

  /// Latest edited project waiting for a throttled reload while a slider
  /// that changes timing is dragged; the latest edit wins.
  Project? _pendingReload;
  Timer? _reloadCooldown;

  /// Shortest time between two reloads of a dragged slider.
  static const _reloadGap = Duration(milliseconds: 250);

  PlaybackEngine get _engine => ref.read(playbackEngineProvider);

  @override
  PlaybackViewState build() {
    final engine = ref.read(playbackEngineProvider);
    _subscriptions
      ..add(engine.playbackStates.listen(_onPlaybackState))
      ..add(engine.videoSizes.listen(_onVideoSize))
      ..add(engine.failures.listen(_onFailure));
    ref.onDispose(() {
      _reloadCooldown?.cancel();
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

  Future<void> play() => _enqueue(_engine.play);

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
    if (trim != null &&
        (trim.base.isAudio(trim.clipId) || trim.base.isOverlay(trim.clipId))) {
      // Audios and overlays have no frames to show: the player keeps its
      // playlist while they are trimmed.
      return;
    }
    if (previousTrim == null && trim != null) {
      _beginTrimPreview(trim);
    } else if (trim != null) {
      _showTrimEdge(trim, next.project);
    } else if (previousTrim != null ||
        !identical(previous?.project, next.project)) {
      // A committed project replaces any slider preview still waiting.
      _pendingReload = null;
      final int currentUs = ref.read(playbackPositionProvider);
      var targetUs = next.focusUs ?? currentUs;
      if (previousTrim != null) {
        endScrub();
        targetUs = _trim.finish(next.project) ?? targetUs;
      }
      final positionUs = targetUs.clamp(0, next.project.timelineEndUs);
      final plan = PlaybackPlan.of(next.project);
      final muted = next.project.videoMuted;
      // The engine composes on the canvas: a new shape needs a reload.
      final sameCanvas =
          previous?.project.canvasAspectRatio == next.project.canvasAspectRatio;
      if (sameCanvas && plan.sameRangesAs(_requestedPlan)) {
        // Same playlist (e.g. a clip was only moved on the canvas, or only
        // the sound changed): keep the player as is, at most move the
        // playhead and change the volumes.
        if (!plan.sameFiltersAs(_requestedPlan)) _setFilters(plan);
        if (!plan.sameAdjustsAs(_requestedPlan)) _setAdjusts(plan);
        if (!plan.sameFadesAs(_requestedPlan)) _setFades(plan);
        if (!plan.sameSpansAs(_requestedPlan)) _setSpans(plan);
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

  void _beginTrimPreview(TrimSession trim) {
    _scrubbing = true;
    final preview = _trim.begin(trim, ref.read(playbackPositionProvider));
    _enqueue(() async {
      await _engine.pause();
      await _engine.setScrubbing(true);
    });
    _load(preview.plan, null, location: preview.location);
  }

  void _showTrimEdge(TrimSession trim, Project draft) {
    _pendingLocation = _trim.edgeLocation(trim, draft);
    _pendingTimelineUs = null;
    _scheduleSeek();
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
    final generation = _queue.nextGeneration();
    _enqueue(() async {
      // A later playlist is already waiting: loading this one is wasted work.
      if (!_queue.isLatest(generation)) return;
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

  /// Plays clip or audio [clipId] at [volume] without editing the project,
  /// so a volume slider is heard while it is dragged.
  void previewVolume(String clipId, double volume) => previewProject(
    ref.read(editorProvider).project.setVolume(clipId, volume),
  );

  /// Plays clip [clipId] (every clip when null) with [adjust] without editing
  /// the project, so the sliders of the color adjustments are seen while
  /// dragged. [restoreAdjust] undoes it.
  void previewAdjust(String? clipId, ClipAdjust adjust) {
    final project = ref.read(editorProvider).project;
    previewProject(
      clipId == null
          ? project.setAdjustOfAll(adjust)
          : project.setAdjust(clipId, adjust),
    );
  }

  /// Plays with the adjustments the project has, undoing [previewAdjust].
  void restoreAdjust() => restorePreview();

  /// Plays [edited], a draft of the editor's project, without editing it, so
  /// a slider is seen and heard while dragged. What does not change the
  /// playlist (filters, adjustments, fades, spans, volumes) is pushed live;
  /// a timing change (speed, ramps) reloads the player, at most once per
  /// [_reloadGap] with the latest draft, on the same clip. [restorePreview]
  /// undoes it.
  void previewProject(Project edited) {
    if (ref.read(editorProvider).trim != null) return;
    final plan = PlaybackPlan.of(edited);
    _anchorPreview(plan);
    final muted = edited.videoMuted;
    if (!plan.sameRangesAs(_requestedPlan)) {
      _pendingReload = edited;
      if (!(_reloadCooldown?.isActive ?? false)) _flushReload();
      return;
    }
    // Back to the loaded playlist: a waiting reload no longer applies.
    _pendingReload = null;
    if (!plan.sameFiltersAs(_requestedPlan)) _setFilters(plan);
    if (!plan.sameAdjustsAs(_requestedPlan)) _setAdjusts(plan);
    if (!plan.sameFadesAs(_requestedPlan)) _setFades(plan);
    if (!plan.sameSpansAs(_requestedPlan)) _setSpans(plan);
    if (!plan.sameItemsAs(_requestedPlan) || muted != _requestedMuted) {
      _setVolumes(plan, muted);
    }
  }

  /// The frame under the playhead in [_PreviewAnchor.base], the editor's
  /// project the drafts of [previewProject] come from.
  _PreviewAnchor? _preview;

  /// Anchors the drafts that change the timing ([plan] differs from the
  /// editor's project in its ranges) to the frame under the playhead; one
  /// that does not lets the playhead move freely again.
  void _anchorPreview(PlaybackPlan plan) {
    final base = ref.read(editorProvider).project;
    if (plan.sameRangesAs(PlaybackPlan.of(base))) {
      _preview = null;
      return;
    }
    if (identical(_preview?.base, base)) return;
    _preview = (
      base: base,
      point: base.sourceAt(ref.read(playbackPositionProvider)),
    );
  }

  /// Plays the editor's project, undoing [previewProject].
  void restorePreview() => previewProject(ref.read(editorProvider).project);

  void _flushReload() {
    final project = _pendingReload;
    _pendingReload = null;
    if (project == null || !ref.mounted) return;
    _reloadCooldown = Timer(_reloadGap, _flushReload);
    final plan = PlaybackPlan.of(project);
    // The frame that was under the playhead in the editor's project, where
    // the draft puts it (e.g. sooner once sped up); never the draft's own
    // position, which only exists while previewing.
    final point = _preview?.point;
    final int positionUs =
        (point == null ? null : project.positionOf(point)) ??
        ref.read(playbackPositionProvider);
    if (project.videoMuted != _requestedMuted) {
      _setVolumes(_requestedPlan, project.videoMuted);
    }
    _load(plan, positionUs);
  }

  /// Plays with the volumes the project has, undoing [previewVolume].
  void restoreVolume() {
    final project = ref.read(editorProvider).project;
    final plan = PlaybackPlan.of(project);
    if (plan.sameRangesAs(_requestedPlan)) {
      _setVolumes(plan, project.videoMuted);
    }
  }

  /// Silences the whole preview (video and audios) without editing the
  /// project, e.g. while the microphone records. [restoreVolume] undoes it.
  void silencePreview() {
    final plan = _requestedPlan;
    _enqueue(
      () => _engine.setVolumes(
        [for (final _ in plan.items) 0.0],
        audioVolumes: [for (final _ in plan.audioItems) 0.0],
        muted: true,
      ),
    );
  }

  /// Applies the volumes of [plan], whose ranges are the loaded ones, and
  /// the video mute, without reloading.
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

  /// Applies the color filters of [plan], whose ranges are the loaded ones,
  /// without reloading.
  void _setFilters(PlaybackPlan plan) {
    _requestedPlan = plan;
    _enqueue(() {
      _loadedPlan = plan;
      return _engine.setFilters([for (final item in plan.items) item.lutAsset]);
    });
  }

  /// Applies the color adjustments of [plan], whose ranges are the loaded
  /// ones, without reloading.
  void _setAdjusts(PlaybackPlan plan) {
    _requestedPlan = plan;
    _enqueue(() {
      _loadedPlan = plan;
      return _engine.setAdjusts([
        for (final item in plan.items) item.adjustMessage,
      ]);
    });
  }

  /// Applies the clip fades of [plan], whose ranges are the loaded ones,
  /// without reloading.
  void _setFades(PlaybackPlan plan) {
    _requestedPlan = plan;
    _enqueue(() {
      _loadedPlan = plan;
      return _engine.setFades(
        [for (final item in plan.items) item.fades.inUs],
        [for (final item in plan.items) item.fades.outUs],
      );
    });
  }

  /// Applies the zoom and blur of [plan] at the ends of its clips, whose
  /// ranges are the loaded ones, without reloading.
  void _setSpans(PlaybackPlan plan) {
    _requestedPlan = plan;
    _enqueue(() {
      _loadedPlan = plan;
      return _engine.setTransitionSpans(
        [for (final item in plan.items) item.spans.zoom.inUs],
        [for (final item in plan.items) item.spans.zoom.outUs],
        [for (final item in plan.items) item.spans.blur.inUs],
        [for (final item in plan.items) item.spans.blur.outUs],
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

  Future<void> _enqueue(Future<void> Function() action) =>
      _queue.enqueue(action);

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

typedef _PreviewAnchor = ({Project base, SourcePoint? point});
