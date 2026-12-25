/// Immutable undo/redo history of states.
class History<T> {
  History(T initial, {this.limit = 100})
    : present = initial,
      _past = const [],
      _future = const [];

  const History._(this.present, this._past, this._future, this.limit);

  final T present;
  final List<T> _past;
  final List<T> _future;

  /// Maximum number of undo steps kept.
  final int limit;

  bool get canUndo => _past.isNotEmpty;

  bool get canRedo => _future.isNotEmpty;

  /// Records [next] as a new step and clears the redo list. Committing the
  /// present again does nothing.
  History<T> commit(T next) {
    if (next == present) return this;
    final past = [..._past, present];
    return History._(
      next,
      past.length > limit ? past.sublist(past.length - limit) : past,
      const [],
      limit,
    );
  }

  History<T> undo() {
    if (!canUndo) return this;
    return History._(_past.last, _past.sublist(0, _past.length - 1), [
      present,
      ..._future,
    ], limit);
  }

  History<T> redo() {
    if (!canRedo) return this;
    return History._(
      _future.first,
      [..._past, present],
      _future.sublist(1),
      limit,
    );
  }
}
