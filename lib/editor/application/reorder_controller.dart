import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether a clip is being dragged to a new place in the strip. Edits and
/// exporting wait until it is dropped.
class ReorderController extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool reordering) => state = reordering;
}

final reorderingProvider =
    NotifierProvider.autoDispose<ReorderController, bool>(
      ReorderController.new,
    );
