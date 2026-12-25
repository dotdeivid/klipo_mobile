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
