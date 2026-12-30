/// Immutable undo/redo history of states.
///
/// Past and future are persistent stacks (linked cells), so a commit, an undo
/// and a redo cost O(1) instead of rebuilding a list of [limit] states. Cells
/// older than the [limit] are dropped in a batch once [_slack] of them pile up:
/// at most [_slack] unreachable states stay in memory, and the copy costs
/// about `limit / _slack` cells per commit on average. The [limit] itself is
/// enforced exactly through the undo depth.
class History<T> {
  History(T initial, {this.limit = 100})
    : present = initial,
      _past = null,
      _pastDepth = 0,
      _pastCells = 0,
      _future = null;

  const History._(
    this.present,
    this._past,
    this._pastDepth,
    this._pastCells,
    this._future,
    this.limit,
  );

  final T present;

  /// Most recent undo step first.
  final _Cell<T>? _past;

  /// Undo steps available: at most [limit], though more cells may be linked.
  final int _pastDepth;

  /// Cells linked from [_past], which may exceed [_pastDepth] until trimmed.
  final int _pastCells;

  /// Next redo step first.
  final _Cell<T>? _future;

  /// Maximum number of undo steps kept.
  final int limit;

  /// Unreachable cells tolerated before trimming (see the class comment).
  static const _slack = 8;

  bool get canUndo => _pastDepth > 0;

  bool get canRedo => _future != null;

  /// Records [next] as a new step and clears the redo list. Committing the
  /// present again does nothing.
  History<T> commit(T next) {
    if (next == present) return this;
    var past = _Cell(present, _past);
    var cells = _pastCells + 1;
    final depth = _pastDepth + 1 > limit ? limit : _pastDepth + 1;
    if (cells > depth + _slack) {
      past = _Cell.take(past, depth)!;
      cells = depth;
    }
    return History._(next, past, depth, cells, null, limit);
  }

  /// Applies [change] to every state, the present and those of the undo and
  /// redo steps, keeping the steps: for what is found out later rather than
  /// edited (the word times of lyrics), so undoing never drops it.
  History<T> amend(T Function(T state) change) => History._(
    change(present),
    _Cell.map(_past, change),
    _pastDepth,
    _pastCells,
    _Cell.map(_future, change),
    limit,
  );

  History<T> undo() {
    final past = _past;
    if (!canUndo || past == null) return this;
    return History._(
      past.value,
      past.next,
      _pastDepth - 1,
      _pastCells - 1,
      _Cell(present, _future),
      limit,
    );
  }

  History<T> redo() {
    final future = _future;
    if (future == null) return this;
    return History._(
      future.value,
      _Cell(present, _past),
      _pastDepth + 1,
      _pastCells + 1,
      future.next,
      limit,
    );
  }
}

class _Cell<T> {
  const _Cell(this.value, this.next);

  final T value;
  final _Cell<T>? next;

  /// The cells of [start] with [change] applied, as a new chain.
  static _Cell<T>? map<T>(_Cell<T>? start, T Function(T value) change) {
    final values = <T>[];
    for (var cell = start; cell != null; cell = cell.next) {
      values.add(change(cell.value));
    }
    _Cell<T>? chain;
    for (var i = values.length - 1; i >= 0; i--) {
      chain = _Cell(values[i], chain);
    }
    return chain;
  }

  /// The first [count] cells of [start], as a new chain.
  static _Cell<T>? take<T>(_Cell<T>? start, int count) {
    final values = <T>[];
    for (
      var cell = start;
      cell != null && values.length < count;
      cell = cell.next
    ) {
      values.add(cell.value);
    }
    _Cell<T>? chain;
    for (var i = values.length - 1; i >= 0; i--) {
      chain = _Cell(values[i], chain);
    }
    return chain;
  }
}
