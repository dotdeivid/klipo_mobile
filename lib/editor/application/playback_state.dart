import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../export/domain/export_failure.dart';
import '../domain/media_time.dart';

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

/// Current timeline position in microseconds. Kept apart from
/// `playbackProvider` so that position ticks only rebuild what shows time.
/// Auto-disposed with the editor, so each session starts at zero.
class PlaybackPositionController extends Notifier<TimelineUs> {
  @override
  TimelineUs build() => TimelineUs.zero;

  void set(TimelineUs positionUs) => state = positionUs;
}

final playbackPositionProvider =
    NotifierProvider.autoDispose<PlaybackPositionController, TimelineUs>(
      PlaybackPositionController.new,
    );
