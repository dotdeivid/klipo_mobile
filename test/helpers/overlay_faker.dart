import 'package:klipo_mobile/editor/domain/media_time.dart';
import 'package:klipo_mobile/editor/domain/overlay.dart';
import 'package:klipo_mobile/editor/domain/overlay_motion.dart';

int _overlayCount = 0;

/// Builds a valid text [Overlay]; by default it shows 1 s -> 4 s.
Overlay fakeOverlay({
  String? id,
  OverlayContent? content,
  int startUs = 1000000,
  int durationUs = 3000000,
  OverlayPlacement placement = const OverlayPlacement(),
  OverlayMotion motion = OverlayMotion.none,
}) {
  final n = _overlayCount++;
  return Overlay(
    id: id ?? 'overlay-$n',
    content: content ?? TextContent(text: 'Hello $n'),
    startUs: TimelineUs(startUs),
    durationUs: TimelineUs(durationUs),
    placement: placement,
    motion: motion,
  );
}

/// Content whose time shift is observable: [songOffsetUs] moves with
/// [advancedBy], like content synced to a source (lyrics).
class FakeSyncedContent extends OverlayContent {
  const FakeSyncedContent(this.songOffsetUs);

  final int songOffsetUs;

  @override
  FakeSyncedContent advancedBy(TimelineUs delta) =>
      FakeSyncedContent(songOffsetUs + delta.us);

  @override
  bool operator ==(Object other) =>
      other is FakeSyncedContent && other.songOffsetUs == songOffsetUs;

  @override
  int get hashCode => songOffsetUs.hashCode;
}

/// Content that belongs to audio [audioId] (like lyrics), locked to it or
/// not.
class FakeLinkedContent extends OverlayContent {
  const FakeLinkedContent(this.audioId, {this.locked = false});

  final String audioId;
  final bool locked;

  @override
  String? get linkedAudioId => audioId;

  @override
  bool get lockedToAudio => locked;

  @override
  FakeLinkedContent withLockedToAudio(bool locked) =>
      FakeLinkedContent(audioId, locked: locked);

  @override
  bool get canLinkAudio => true;

  @override
  FakeLinkedContent withLinkedAudio(String id) =>
      FakeLinkedContent(id, locked: locked);

  @override
  bool operator ==(Object other) =>
      other is FakeLinkedContent &&
      other.audioId == audioId &&
      other.locked == locked;

  @override
  int get hashCode => Object.hash(audioId, locked);
}
