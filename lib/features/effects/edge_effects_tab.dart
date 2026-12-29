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

/// One tab of the effects panel: the fade and the speed ramp at the start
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
  late final PlaybackController _playback = ref.read(playbackProvider.notifier);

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
    return _atStart
        ? project.setFades(id, fadeInUs: value)
        : project.setFades(id, fadeOutUs: value);
  }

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
          if (atStart) {
            editor.clips.setFades(clip.id, fadeInUs: value);
          } else {
            editor.clips.setFades(clip.id, fadeOutUs: value);
          }
        }),
      ),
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
        () => editor.clips.clearEdgeEffects(clip.id, atStart: atStart),
      ),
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
