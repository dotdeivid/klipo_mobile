import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/time/time_format.dart';
import '../../editor/application/editor_controller.dart';
import '../../editor/domain/overlay.dart';
import '../../editor/domain/overlay_edits.dart';
import '../../editor/domain/overlay_motion.dart';
import '../../editor/presentation/widgets/choice_tile.dart';
import '../../editor/presentation/widgets/editor_panel.dart';
import '../../editor/presentation/widgets/live_preview_draft.dart';
import '../../editor/presentation/widgets/sheet_scaffold.dart';
import '../../overlays/overlay_motion_draft.dart';

/// Lets the user choose how overlay [overlayId] enters and leaves: the
/// "Inicio" tab holds the effect at its start, "Final" the one at its end.
Future<void> showOverlayEffectsSheet(
  BuildContext context,
  WidgetRef ref,
  String overlayId,
) => showEditorPanel<void>(
  context,
  builder: (context) => _OverlayEffectsSheet(overlayId: overlayId),
);

class _OverlayEffectsSheet extends ConsumerStatefulWidget {
  const _OverlayEffectsSheet({required this.overlayId});

  final String overlayId;

  @override
  ConsumerState<_OverlayEffectsSheet> createState() =>
      _OverlayEffectsSheetState();
}

class _OverlayEffectsSheetState extends ConsumerState<_OverlayEffectsSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this)
    ..addListener(() => setState(() {}));

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final exists = ref.watch(
      editorProvider.select(
        (s) => s.project.findOverlay(widget.overlayId) != null,
      ),
    );
    if (!exists) return const SizedBox.shrink();
    return SheetScaffold(
      scrollable: true,
      children: [
        TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'Inicio'),
            Tab(text: 'Final'),
          ],
        ),
        const SizedBox(height: 16),
        OverlayEdgeEffects(
          // Keeps the slider's drag state apart per tab.
          key: ValueKey(_tabs.index == 0),
          overlayId: widget.overlayId,
          atStart: _tabs.index == 0,
        ),
      ],
    );
  }
}

/// What each kind is called at the start and at the end of an overlay.
String effectLabel(OverlayMotionKind kind, {required bool atStart}) =>
    switch (kind) {
      OverlayMotionKind.fade => atStart ? 'Aparecer' : 'Desaparecer',
      OverlayMotionKind.slide => 'Deslizar',
      OverlayMotionKind.zoomIn => 'Zoom in',
      OverlayMotionKind.zoomOut => 'Zoom out',
      OverlayMotionKind.letters => atStart ? 'Escribir' : 'Borrar',
    };

/// The effect of one end of overlay [overlayId]: its tiles (one effect per
/// end, or "Ninguno") and the length of the chosen one.
class OverlayEdgeEffects extends ConsumerStatefulWidget {
  const OverlayEdgeEffects({
    super.key,
    required this.overlayId,
    required this.atStart,
  });

  final String overlayId;
  final bool atStart;

  @override
  ConsumerState<OverlayEdgeEffects> createState() => _OverlayEdgeEffectsState();
}

class _OverlayEdgeEffectsState extends ConsumerState<OverlayEdgeEffects>
    with LivePreviewDraft<OverlayEdgeEffects, int> {
  // Read eagerly: the deferred restore after dispose cannot touch `ref`.
  late final OverlayMotionDraftController _drafts;

  @override
  void initState() {
    super.initState();
    _drafts = ref.read(overlayMotionDraftProvider.notifier);
  }

  bool get _atStart => widget.atStart;

  MotionEdge? _edgeOf(OverlayMotion motion) =>
      _atStart ? motion.entry : motion.exit;

  MotionEdge? _otherOf(OverlayMotion motion) =>
      _atStart ? motion.exit : motion.entry;

  OverlayMotion _with(OverlayMotion motion, MotionEdge? edge) => _atStart
      ? motion.copyWith(entry: edge, setEntry: true)
      : motion.copyWith(exit: edge, setExit: true);

  /// Plays the motion with the length [lengthUs] for the chosen effect.
  @override
  void preview(int lengthUs) {
    final overlay = ref
        .read(editorProvider)
        .project
        .findOverlay(widget.overlayId);
    final edge = overlay == null ? null : _edgeOf(overlay.motion);
    if (overlay == null || edge == null) return;
    _drafts.show(
      OverlayMotionDraft(
        overlay.id,
        _with(overlay.motion, MotionEdge(edge.kind, lengthUs)),
      ),
    );
  }

  @override
  void restore() {
    // May run while the panel is unmounted, when providers cannot change.
    Future.microtask(_drafts.clear);
  }

  /// Applies [edge] (null for none) to the project.
  void _apply(MotionEdge? edge) => commit(() {
    ref
        .read(editorProvider.notifier)
        .overlays
        .updateOverlay(
          widget.overlayId,
          (o) => o.copyWith(
            motion: _with(o.motion, edge).fittedTo(o.durationUs.us),
          ),
        );
    _drafts.clear();
  });

  /// [roomUs] on the slider's steps.
  static int _onSteps(int roomUs) =>
      math.max(0, roomUs) ~/ motionStepUs * motionStepUs;

  @override
  Widget build(BuildContext context) {
    final overlay = ref.watch(
      editorProvider.select((s) => s.project.findOverlay(widget.overlayId)),
    );
    if (overlay == null) return const SizedBox.shrink();
    final atStart = _atStart;
    final edge = _edgeOf(overlay.motion);
    final maxUs = _onSteps(
      overlay.durationUs.us - (_otherOf(overlay.motion)?.lengthUs ?? 0),
    );
    final lengthUs = draft ?? edge?.lengthUs ?? 0;
    final kinds = [
      for (final kind in OverlayMotionKind.values)
        // Letters need a text to reveal.
        if (kind != OverlayMotionKind.letters || overlay.content is TextContent)
          kind,
    ];

    void choose(OverlayMotionKind kind) {
      // Between effects of the same sort the length stays.
      final keep =
          edge != null &&
          (edge.kind == OverlayMotionKind.letters) ==
              (kind == OverlayMotionKind.letters);
      _apply(
        MotionEdge(
          kind,
          math.min(
            keep ? edge.lengthUs : MotionEdge.defaultLengthOf(kind),
            maxUs,
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            ChoiceTile(
              label: 'Ninguno',
              selected: edge == null,
              onTap: () => _apply(null),
            ),
            for (final kind in kinds)
              ChoiceTile(
                label: effectLabel(kind, atStart: atStart),
                selected: edge?.kind == kind,
                onTap: maxUs >= motionStepUs ? () => choose(kind) : null,
              ),
          ],
        ),
        if (maxUs < motionStepUs)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'No hay lugar: el otro efecto ocupa todo.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (edge != null && maxUs > motionStepUs)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Expanded(
                  child: Slider(
                    value: lengthUs.clamp(motionStepUs, maxUs).toDouble(),
                    min: motionStepUs.toDouble(),
                    max: maxUs.toDouble(),
                    divisions: (maxUs - motionStepUs) ~/ motionStepUs,
                    label: formatSeconds(lengthUs),
                    onChanged: (value) => update(value.round()),
                    onChangeEnd: (value) =>
                        _apply(MotionEdge(edge.kind, value.round())),
                  ),
                ),
                SizedBox(
                  width: 48,
                  child: Text(
                    formatSeconds(lengthUs),
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
