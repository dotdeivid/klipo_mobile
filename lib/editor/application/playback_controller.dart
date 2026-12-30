import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../export/application/export_controller.dart';
import '../../export/domain/export_failure.dart';
import '../../engine/engine_providers.dart';
import '../domain/media_time.dart';
import '../domain/project.dart';
import '../domain/project_edits.dart';
import 'editor_controller.dart';
import 'overlay_gesture_controller.dart';
import 'playback_command_queue.dart';
import 'playback_plan.dart';
import 'playback_state.dart';
import 'preview_diff_applier.dart';
import 'seek_coalescer.dart';
import 'slider_preview_session.dart';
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
  final _seeks = SeekCoalescer();
  late final _slider = SliderPreviewSession(
    isActive: () => ref.mounted,
    onReload: _reloadWith,
  );

  /// What the latest load or live change requested, which may still be
  /// queued. Edits are compared against it, so a new edit never re-sends what
  /// the player is already going to have.
  PreviewSnapshot _requested = PreviewSnapshot(PlaybackPlan(const []));

  /// What the player holds, updated when the queued call runs, so seeks and
  /// reports always use the right items.
  PreviewSnapshot _loaded = PreviewSnapshot(PlaybackPlan(const []));

  /// Video mute last sent to the player; it outlives loads, so a load only
  /// resends it when it differs.
  bool _nativeMuted = false;

  bool _scrubbing = false;

  PlaybackEngine get _engine => ref.read(playbackEngineProvider);

  @override
  PlaybackViewState build() {
    final engine = ref.read(playbackEngineProvider);
    _subscriptions
      ..add(engine.playbackStates.listen(_onPlaybackState))
      ..add(engine.videoSizes.listen(_onVideoSize))
      ..add(engine.failures.listen(_onFailure));
    ref.onDispose(() {
      _slider.dispose();
      for (final subscription in _subscriptions) {
        subscription.cancel();
      }
      engine.disposePreview().ignore();
    });
    ref.listen(editorProvider, _onEditorChanged);
    // The preview stops by itself when an overlay is being moved and while
    // an export runs; it comes back (decoders freed) when the export ends.
    ref.listen(overlayGestureProvider, (previous, next) {
      if (previous == null && next != null) pause();
    });
    ref.listen(exportProvider, _onExportChanged);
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
    final positionUs = ref.read(playbackPositionProvider);
    _load(_snapshotOf(ref.read(editorProvider).project), positionUs);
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
  void scrubTo(TimelineUs positionUs) {
    ref.read(playbackPositionProvider.notifier).set(positionUs);
    if (_seeks.toTimeline(positionUs)) _enqueue(_runSeek);
  }

  void endScrub() {
    _scrubbing = false;
    _enqueue(() => _engine.setScrubbing(false));
  }

  /// Plays [edited], a draft of the editor's project, without editing it, so
  /// a slider is seen and heard while dragged. What does not change the
  /// playlist (filters, adjustments, fades, spans, volumes) is pushed live;
  /// a timing change (speed, ramps) reloads the player, at most once per
  /// [sliderReloadGap] with the latest draft, on the same clip.
  /// [restorePreview] undoes it.
  void previewProject(Project edited) => _preview(edited, live: true);

  void _preview(Project edited, {required bool live}) {
    // A sheet unmounted with the editor may call after the controller died.
    if (!ref.mounted) return;
    final editor = ref.read(editorProvider);
    if (editor.trim != null) return;
    // While a draft is live, cuts the player holds stay, so a drag across a
    // neighbour's value does not turn a live edit into a reload. Restoring
    // goes back to the project's own plan and drops the anchor.
    final plan = live
        ? PlaybackPlan.of(edited, keepCutsOf: _requested.plan)
        : PlaybackPlan.of(edited);
    if (live) {
      _slider.anchor(editor.project, plan, ref.read(playbackPositionProvider));
    } else {
      _slider.clearAnchor();
    }
    final next = _requested.copyWith(
      plan: plan,
      muted: edited.videoMuted,
      canvasRatio: edited.canvasAspectRatio,
    );
    final change = PreviewDiffApplier.apply(
      _requested,
      next,
      onLive: () => _pushLive(next),
      onReload: () => _slider.requestReload(edited),
    );
    // Back on the loaded playlist: a waiting reload no longer applies.
    if (change != PreviewChange.reload) _slider.discardPending();
  }

  /// Plays the editor's project, undoing [previewProject].
  void restorePreview() {
    if (!ref.mounted) return;
    _preview(ref.read(editorProvider).project, live: false);
  }

  /// Silences the whole preview (video and audios) without editing the
  /// project, e.g. while the microphone records. [restorePreview] undoes it.
  void silencePreview() =>
      _pushLive(_requested.copyWith(plan: _requested.plan.silenced()));

  void _onExportChanged(ExportState? previous, ExportState next) {
    final wasRunning = previous is ExportRunning;
    if (!wasRunning && next is ExportRunning) {
      pause();
    } else if (wasRunning && next is! ExportRunning) {
      reload();
    }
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
      _slider.discardPending();
      final currentUs = ref.read(playbackPositionProvider);
      var targetUs = next.focusUs ?? currentUs;
      if (previousTrim != null) {
        endScrub();
        targetUs = _trim.finish(next.project) ?? targetUs;
      }
      final positionUs = targetUs.clamp(
        TimelineUs.zero,
        next.project.timelineEndUs,
      );
      final target = _snapshotOf(next.project);
      // Same playlist (e.g. a clip was only moved on the canvas, or only the
      // sound changed): the player stays as is, at most it changes the live
      // values and the playhead moves.
      final change = PreviewDiffApplier.apply(
        _requested,
        target,
        onLive: () => _pushLive(target),
        onReload: () => _load(target, positionUs),
      );
      if (change != PreviewChange.reload && positionUs != currentUs) {
        scrubTo(positionUs);
      }
    }
  }

  void _beginTrimPreview(TrimSession trim) {
    _scrubbing = true;
    final preview = _trim.begin(trim, ref.read(playbackPositionProvider));
    _enqueue(() async {
      await _engine.pause();
      await _engine.setScrubbing(true);
    });
    _load(
      _requested.copyWith(
        plan: preview.plan,
        canvasRatio: trim.base.canvasAspectRatio,
      ),
      null,
      location: preview.location,
    );
  }

  void _showTrimEdge(TrimSession trim, Project draft) {
    if (_seeks.toLocation(_trim.edgeLocation(trim, draft))) {
      _enqueue(_runSeek);
    }
  }

  /// How the player should hold [project]: its playlist, the video mute and
  /// the canvas shape, all read now, not when the queued call runs.
  PreviewSnapshot _snapshotOf(Project project) => PreviewSnapshot(
    PlaybackPlan.of(project),
    muted: project.videoMuted,
    canvasRatio: project.canvasAspectRatio,
  );

  /// Reloads with the slider draft [project], keeping on the playhead the
  /// frame that was there in the editor's project ([point], where the draft
  /// puts it, e.g. sooner once sped up), never the draft's own position,
  /// which only exists while previewing.
  void _reloadWith(Project project, SourcePoint? point) {
    final positionUs =
        (point == null ? null : project.positionOf(point)) ??
        ref.read(playbackPositionProvider);
    _load(_snapshotOf(project), positionUs);
  }

  /// Loads [snapshot] at the timeline [positionUs], or at an explicit
  /// [location].
  void _load(
    PreviewSnapshot snapshot,
    TimelineUs? positionUs, {
    ClipLocation? location,
  }) {
    if (positionUs != null) {
      ref.read(playbackPositionProvider.notifier).set(positionUs);
    }
    final plan = snapshot.plan;
    final target = location ?? plan.locate(positionUs ?? TimelineUs.zero);
    if (target == null) return;
    _requested = snapshot;
    // Seeks requested for the previous playlist no longer apply.
    _seeks.clear();
    final generation = _queue.nextGeneration();
    _enqueue(() async {
      // A later playlist is already waiting: loading this one is wasted work.
      if (!_queue.isLatest(generation)) return;
      _loaded = snapshot;
      await _engine.setClips(
        plan.items,
        audios: plan.audioItems,
        clipIndex: target.clipIndex,
        positionInClip: target.offsetUs,
        canvasAspectRatio: snapshot.canvasRatio,
      );
      // The mute outlives loads; a change of it that was queued behind this
      // load, and so skipped, is sent here.
      if (snapshot.muted != _nativeMuted) await _sendLive(snapshot);
    });
  }

  /// Applies the live values of [snapshot], whose ranges are the loaded
  /// ones, without reloading.
  void _pushLive(PreviewSnapshot snapshot) {
    _requested = snapshot;
    final generation = _queue.generation;
    _enqueue(() {
      // A load queued after this one carries these values itself, and the
      // counts here may no longer match the playlist the player will hold.
      if (!_queue.isLatest(generation)) return Future.value();
      _loaded = snapshot;
      return _sendLive(snapshot);
    });
  }

  Future<void> _sendLive(PreviewSnapshot snapshot) {
    _nativeMuted = snapshot.muted;
    return _engine.setLiveParams(
      snapshot.plan.items,
      audios: snapshot.plan.audioItems,
      muted: snapshot.muted,
    );
  }

  Future<void> _runSeek() async {
    final target = _seeks.take(_loaded.plan);
    if (target != null) {
      await _engine.seekTo(target.clipIndex, target.offsetUs);
    }
  }

  Future<void> _start() =>
      _enqueue(() async {
        final textureId = await _engine.createPreview();
        if (!ref.mounted) return;
        state = state.copyWith(textureId: textureId);
      }).then((_) {
        if (!ref.mounted) return;
        // A saved project may open with its videos muted: the load sends it.
        _load(_snapshotOf(ref.read(editorProvider).project), TimelineUs.zero);
      });

  Future<void> _enqueue(Future<void> Function() action) =>
      _queue.enqueue(action);

  void _onPlaybackState(EnginePlaybackState message) {
    if (message.isPlaying != state.isPlaying) {
      state = state.copyWith(isPlaying: message.isPlaying);
    }
    // While scrubbing or trimming the UI drives the position; native reports
    // would make it jump back.
    if (_scrubbing) return;
    final plan = _loaded.plan;
    final reportedUs = plan.timelinePosition(
      message.clipIndex,
      message.positionInClip,
    );
    // Past the video's end (over a longer audio) the player rests near the
    // last frame, reporting a slightly earlier position: keep the playhead
    // where the user left it.
    final currentUs = ref.read(playbackPositionProvider);
    if (!message.isPlaying && currentUs > plan.endUs) return;
    ref.read(playbackPositionProvider.notifier).set(reportedUs);
  }

  void _onVideoSize(EngineVideoSize message) {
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
}

final playbackProvider =
    NotifierProvider.autoDispose<PlaybackController, PlaybackViewState>(
      PlaybackController.new,
    );
