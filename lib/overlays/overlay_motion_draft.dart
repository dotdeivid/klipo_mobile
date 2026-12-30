import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../editor/domain/overlay_motion.dart';

/// The motion being chosen in the effects sheet for overlay [overlayId],
/// shown in the preview before it is applied.
class OverlayMotionDraft {
  const OverlayMotionDraft(this.overlayId, this.motion);

  final String overlayId;
  final OverlayMotion motion;
}

/// Holds the effects sheet's draft so the preview follows the length slider
/// live; nothing reaches the project or its history until the sheet commits.
class OverlayMotionDraftController extends Notifier<OverlayMotionDraft?> {
  @override
  OverlayMotionDraft? build() => null;

  void show(OverlayMotionDraft draft) => state = draft;

  void clear() => state = null;
}

final overlayMotionDraftProvider =
    NotifierProvider<OverlayMotionDraftController, OverlayMotionDraft?>(
      OverlayMotionDraftController.new,
    );
