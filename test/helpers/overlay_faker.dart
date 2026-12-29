import 'package:klipo_mobile/editor/domain/overlay.dart';

int _overlayCount = 0;

/// Builds a valid text [Overlay]; by default it shows 1 s -> 4 s.
Overlay fakeOverlay({
  String? id,
  OverlayContent? content,
  int startUs = 1000000,
  int durationUs = 3000000,
  OverlayPlacement placement = const OverlayPlacement(),
}) {
  final n = _overlayCount++;
  return Overlay(
    id: id ?? 'overlay-$n',
    content: content ?? TextContent(text: 'Hello $n'),
    startUs: startUs,
    durationUs: durationUs,
    placement: placement,
  );
}

/// Content whose time shift is observable: [songOffsetUs] moves with
/// [advancedBy], like content synced to a source (lyrics).
class FakeSyncedContent extends OverlayContent {
  const FakeSyncedContent(this.songOffsetUs);

  final int songOffsetUs;

  @override
  FakeSyncedContent advancedBy(int deltaUs) =>
      FakeSyncedContent(songOffsetUs + deltaUs);

  @override
  bool operator ==(Object other) =>
      other is FakeSyncedContent && other.songOffsetUs == songOffsetUs;

  @override
  int get hashCode => songOffsetUs.hashCode;
}
