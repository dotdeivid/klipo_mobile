import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../editor/domain/clip.dart';
import '../../editor/application/editor_controller.dart';
import '../../editor/application/playback_controller.dart';
import '../../editor/domain/project.dart';
import '../../editor/domain/project_edits.dart';
import '../../editor/domain/speed_curve.dart';
import '../../editor/presentation/widgets/live_preview_draft.dart';
import 'edge_effect.dart';
import 'edge_effect_controls.dart';

const _rampName = 'Speed ramp';
const _speedKey = 'Velocidad: velocidad';
const _zoomInName = 'Zoom in';
const _zoomOutName = 'Zoom out';

/// One tab of the effects panel: the fade, zoom and speed ramp at the start
/// ([atStart]) or at the end of clip [clipId].
class EdgeEffectsTab extends ConsumerStatefulWidget {
  const EdgeEffectsTab({
    super.key,
    required this.clipId,
    required this.atStart,
  });

  final String clipId;
  final bool atStart;

  @override
  ConsumerState<EdgeEffectsTab> createState() => _EdgeEffectsTabState();
}

class _EdgeEffectsTabState extends ConsumerState<EdgeEffectsTab>
    with LivePreviewDraft<EdgeEffectsTab, Map<String, int>> {
  // Read eagerly: the deferred restore after dispose cannot touch `ref`.
  late final PlaybackController _playback;

  @override
  void initState() {
    super.initState();
    _playback = ref.read(playbackProvider.notifier);
  }

  bool get _atStart => widget.atStart;
  String get _fadeName => _atStart ? 'Fade in' : 'Fade out';

  /// Plays the project with every value of [values], by effect name.
  @override
  void preview(Map<String, int> values) {
    var project = ref.read(editorProvider).project;
    final id = widget.clipId;
    for (final MapEntry(:key, :value) in values.entries) {
      project = _apply(project, id, key, value);
    }
    _playback.previewProject(project);
  }

  Project _apply(Project project, String id, String key, int value) {
    if (key == _speedKey) {
      final speed = speedStops[value];
      return _atStart
          ? project.setSpeedRamps(id, inSpeed: speed)
          : project.setSpeedRamps(id, outSpeed: speed);
    }
    if (key == _rampName) {
      return _atStart
          ? project.setSpeedRamps(id, inUs: value)
          : project.setSpeedRamps(id, outUs: value);
    }
    if (key == _zoomInName || key == _zoomOutName) {
      final scale = _zoomScale(zoomIn: key == _zoomInName);
      return _atStart
          ? project.setZoom(id, inUs: value, inScale: scale)
          : project.setZoom(id, outUs: value, outScale: scale);
    }
    return _atStart
        ? project.setFades(id, fadeInUs: value)
        : project.setFades(id, fadeOutUs: value);
  }

  /// Scale the zoom in ([zoomIn]) or out reaches at this tab's edge.
  double _zoomScale({required bool zoomIn}) => _atStart
      ? (zoomIn ? zoomInStartScale : zoomOutStartScale)
      : (zoomIn ? zoomInEndScale : zoomOutEndScale);

  @override
  void restore() => _playback.restorePreview();

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(editorProvider.select((s) => s.project));
    final clip = project.findClip(widget.clipId);
    if (clip == null) return const SizedBox.shrink();
    final editor = ref.read(editorProvider.notifier);
    final atStart = _atStart;
    final fadeName = _fadeName;
    void drag(String name, int value) => update({...?draft, name: value});
    final fadeMaxUs = _maxFor(
      math.min(
        maxFadeUs,
        clip.durationUs.us - (atStart ? clip.fades.outUs : clip.fades.inUs),
      ),
    );
    // The same speeds and limits setSpeedRamps applies.
    final limits = speedRampLimits(clip);
    final rampMaxUs = _maxFor(
      math.min(maxFadeUs, atStart ? limits.maxInUs : limits.maxOutUs),
    );
    final rampSpeed = atStart ? limits.inSpeed : limits.outSpeed;
    // Only videos have a speed to ramp.
    final hasRamp = !isStillImage(clip) && project.indexOfClip(clip.id) >= 0;
    // Pictures and videos zoom; an audio has no frame. One zoom per edge:
    // the effect that is on is the one whose scale the edge has. A zoom
    // transition at this edge plays instead of the clip's own zoom.
    final index = project.indexOfClip(clip.id);
    final edgeTransition = atStart
        ? (index > 0 ? project.clips[index - 1].transition : null)
        : (index >= 0 ? project.clips[index].transition : null);
    final transitionZooms =
        edgeTransition?.type == TransitionType.zoom ||
        edgeTransition?.type == TransitionType.zoomOut;
    final zoomEffects = clip is VisualClip
        ? [
            for (final (name, zoomIn) in [
              (_zoomInName, true),
              (_zoomOutName, false),
            ])
              _zoomEffect(
                clip,
                name,
                zoomIn,
                transitionZooms,
                draft?[name],
                drag,
                (value) => commit(() {
                  final scale = _zoomScale(zoomIn: zoomIn);
                  if (atStart) {
                    editor.clips.setZoom(clip.id, inUs: value, inScale: scale);
                  } else {
                    editor.clips.setZoom(
                      clip.id,
                      outUs: value,
                      outScale: scale,
                    );
                  }
                }),
              ),
          ]
        : const <EdgeEffect>[];
    final effects = [
      EdgeEffect(
        name: fadeName,
        valueUs:
            draft?[fadeName] ?? (atStart ? clip.fades.inUs : clip.fades.outUs),
        maxUs: fadeMaxUs,
        defaultUs: defaultFadeUs,
        hint: 'El clip es demasiado corto',
        onChanged: (value) => drag(fadeName, value),
        onCommit: (value) => commit(() {
          final inUs = atStart ? value : null;
          final outUs = atStart ? null : value;
          if (clip is AudioClip) {
            editor.audios.setFades(clip.id, fadeInUs: inUs, fadeOutUs: outUs);
          } else {
            editor.clips.setFades(clip.id, fadeInUs: inUs, fadeOutUs: outUs);
          }
        }),
      ),
      ...zoomEffects,
      if (hasRamp)
        EdgeEffect(
          name: _rampName,
          valueUs: draft?[_rampName] ?? _rampShownUs(clip.speed, atStart),
          maxUs: rampMaxUs,
          defaultUs: defaultSpeedRampUs,
          hint: 'El clip es demasiado corto',
          speedStop: draft?[_speedKey] ?? nearestSpeedStop(rampSpeed),
          onSpeedChanged: (stop) => drag(_speedKey, stop),
          onSpeedCommit: (stop) => commit(() {
            if (atStart) {
              editor.clips.setSpeedRamps(clip.id, inSpeed: speedStops[stop]);
            } else {
              editor.clips.setSpeedRamps(clip.id, outSpeed: speedStops[stop]);
            }
          }),
          onChanged: (value) => drag(_rampName, value),
          onCommit: (value) => commit(() {
            if (atStart) {
              editor.clips.setSpeedRamps(clip.id, inUs: value);
            } else {
              editor.clips.setSpeedRamps(clip.id, outUs: value);
            }
          }),
        ),
    ];

    return EdgeEffects(
      effects: effects,
      onClear: () => commit(
        () => clip is AudioClip
            ? editor.audios.clearEdgeEffects(clip.id, atStart: atStart)
            : editor.clips.clearEdgeEffects(clip.id, atStart: atStart),
      ),
    );
  }

  /// The zoom in or out ([zoomIn]) of [clip] at this edge: on, for the time
  /// of its zoom, only when the edge's scale is the one of that kind.
  EdgeEffect _zoomEffect(
    VisualClip clip,
    String name,
    bool zoomIn,
    bool transitionZooms,
    int? draftUs,
    void Function(String, int) drag,
    ValueChanged<int> onCommit,
  ) {
    final zoom = clip.zoom;
    final atStart = _atStart;
    final (us, scale) = atStart
        ? (zoom.inUs, zoom.inScale)
        : (zoom.outUs, zoom.outScale);
    // Growing from below 1x at the start, or to above 1x at the end.
    final isZoomIn = atStart ? scale < 1 : scale > 1;
    final room = clip.durationUs.us - (atStart ? zoom.outUs : zoom.inUs);
    return EdgeEffect(
      name: name,
      valueUs: transitionZooms
          ? 0
          : draftUs ?? (us > 0 && isZoomIn == zoomIn ? us : 0),
      maxUs: transitionZooms ? 0 : _maxFor(math.min(maxFadeUs, room)),
      defaultUs: defaultZoomUs,
      hint: transitionZooms
          ? 'La transición ya hace zoom en este borde'
          : 'El clip es demasiado corto',
      onChanged: (value) => drag(name, value),
      onCommit: onCommit,
    );
  }

  /// How long the speed of the ramp at that end lasts; a ramp with only its
  /// speed fade left (the rest of a split) shows as on, at the shortest step.
  static int _rampShownUs(ClipSpeed speed, bool atStart) {
    final (on, holdUs) = atStart
        ? (speed.hasRampIn, speed.rampInUs)
        : (speed.hasRampOut, speed.rampOutUs);
    return on ? math.max(holdUs, fadeStepUs) : 0;
  }

  /// [roomUs] on the sliders' steps.
  static int _maxFor(int roomUs) =>
      math.max(0, roomUs) ~/ fadeStepUs * fadeStepUs;
}
