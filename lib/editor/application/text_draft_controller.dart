import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/overlay.dart';

/// A text being styled in the text sheet, shown in the preview before it is
/// applied: over overlay [overlayId], or as a new text at the playhead when
/// [overlayId] is null.
class TextDraft {
  const TextDraft(this.overlayId, this.content);

  final String? overlayId;
  final TextContent content;
}

/// Holds the text sheet's draft so the preview follows every change live;
/// nothing reaches the project or its history until the sheet returns.
class TextDraftController extends Notifier<TextDraft?> {
  @override
  TextDraft? build() => null;

  void show(TextDraft draft) => state = draft;

  void clear() => state = null;
}

final textDraftProvider = NotifierProvider<TextDraftController, TextDraft?>(
  TextDraftController.new,
);
