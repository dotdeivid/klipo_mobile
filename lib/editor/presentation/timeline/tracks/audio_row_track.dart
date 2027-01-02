import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/media_time.dart';
import '../../../../core/features/ui/klipo_feature.dart';
import '../../../domain/clip.dart' show AudioClip;
import '../audio_waveform.dart';
import '../timeline_constants.dart';
import '../timeline_layout.dart';
import '../timeline_row_move_gesture.dart';
import '../widgets/audio_bar.dart';
import '../widgets/held_piece.dart';
import '../widgets/timeline_span_box.dart';

/// The audio boxes, for the part of the timeline between [fromPx] and
/// [toPx]. A held audio is drawn under the finger plus an outline where it
/// would land.
class AudioRowTrack extends StatelessWidget {
  const AudioRowTrack({
    super.key,
    required this.layout,
    required this.fromPx,
    required this.toPx,
    required this.selectedId,
    required this.moving,
    required this.followerStartUs,
    required this.onHeldGone,
  });

  final TimelineLayout layout;
  final double fromPx;
  final double toPx;
  final String? selectedId;

  /// The audio move in progress.
  final RowMoveGesture moving;

  /// Where a piece moving with the held one is drawn; null for the others.
  final TimelineUs? Function(String id) followerStartUs;

  /// Called after the frame when the held audio is no longer in the project.
  final VoidCallback onHeldGone;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (final span
            in layout.hasRow(TimelineRowKind.audio)
                ? layout.visibleAudios(fromPx, toPx)
                : const <ClipSpan<AudioClip>>[])
          if (span.clip.id != moving.pieceId)
            _box(
              context,
              _following(span),
              selected: span.clip.id == selectedId,
            ),
        if (moving.active) ..._held(context),
      ],
    );
  }

  Widget _box(
    BuildContext context,
    ClipSpan<AudioClip> span, {
    bool selected = false,
  }) {
    return TimelineSpanBox(
      key: ValueKey(span.clip.id),
      span: span,
      pxPerUs: layout.pxPerUs,
      selected: selected,
      top: layout.audioTop,
      height: TimelineMetrics.audioHeight,
      content: AudioBar(
        name: span.clip.name ?? 'Audio',
        inset: selected
            ? TimelineMetrics.handleWidthPx + TimelineMetrics.handleBadgeGapPx
            : 8,
        waveform: AudioWaveform(
          uri: span.clip.sourceUri,
          fromUs: span.fromUs,
          pxPerUs: layout.pxPerUs,
          visibleFromPx: fromPx - span.leftPx,
          visibleToPx: toPx - span.leftPx,
          color: Theme.of(context).colorScheme.onTertiaryContainer
              .withValues(alpha: TimelineMetrics.audioWaveformAlpha),
        ),
      ),
      // Past the video's end the audio is not played; before 0 (only while
      // it is dragged there) it is dropped on release.
      cutFromPx: layout.totalWidthPx - span.leftPx,
      cutBeforePx: span.leftPx < 0 ? -span.leftPx : null,
    );
  }

  /// [span] where it is drawn: shifted while it moves with a held overlay.
  ClipSpan<AudioClip> _following(ClipSpan<AudioClip> span) {
    final startUs = followerStartUs(span.clip.id);
    if (startUs == null) return span;
    return ClipSpan(
      clip: span.clip,
      fromUs: span.fromUs,
      leftPx: startUs.us * layout.pxPerUs,
      widthPx: span.widthPx,
      activeLeftPx: span.activeLeftPx,
      activeRightPx: span.activeRightPx,
      tiles: span.tiles,
    );
  }

  /// The held audio, shrunk under the finger.
  List<Widget> _held(BuildContext context) {
    final project = layout.project;
    final index = project.indexOfAudio(moving.pieceId!);
    if (index < 0) {
      SchedulerBinding.instance.addPostFrameCallback((_) => onHeldGone());
      return const [];
    }
    final pxPerUs = layout.pxPerUs;
    // Only its own span: every audio's would be built on each finger move.
    final startPx = math.max(
      0.0,
      project.audios[index].timelineStartUs.us * pxPerUs,
    );
    final original = layout
        .visibleAudios(startPx, startPx + 1)
        .firstWhere((span) => span.clip.id == moving.pieceId);
    final audio = original.clip;
    return [
      HeldPiecePosition(
        key: ValueKey(audio.id),
        moving: moving,
        leftPx: original.leftPx,
        widthPx: original.widthPx,
        pxPerUs: pxPerUs,
        top: layout.audioTop,
        height: TimelineMetrics.audioHeight,
        child: AudioBar(
          name: audio.name ?? 'Audio',
          inset: 8,
          waveform: AudioWaveform(
            uri: audio.sourceUri,
            fromUs: original.fromUs,
            pxPerUs: pxPerUs,
            visibleFromPx: 0,
            visibleToPx: original.widthPx,
            color: Theme.of(context).colorScheme.onTertiaryContainer
                .withValues(alpha: TimelineMetrics.audioWaveformAlpha),
          ),
        ),
      ),
    ];
  }
}
