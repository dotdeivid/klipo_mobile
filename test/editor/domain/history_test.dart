import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/domain/history.dart';

void main() {
  test('commit, undo and redo move through states', () {
    var history = History('v0').commit('v1').commit('v2');
    expect(history.present, 'v2');

    history = history.undo().undo();
    expect(
      (history.present, history.canUndo, history.canRedo),
      ('v0', false, true),
    );
    expect(
      identical(history.undo(), history),
      isTrue,
      reason: 'nothing to undo',
    );

    history = history.redo();
    expect(history.present, 'v1');

    history = history.commit('v1b');
    expect(
      (history.present, history.canRedo),
      ('v1b', false),
      reason: 'commit clears redo',
    );
    expect(history.undo().present, 'v1');

    expect(
      identical(history.commit('v1b'), history),
      isTrue,
      reason: 'same state',
    );

    // An amendment reaches every step and adds none.
    final amended = History('a')
        .commit('b')
        .commit('c')
        .undo()
        .amend((v) => '$v!');
    expect(
      (amended.present, amended.undo().present, amended.redo().present),
      ('b!', 'a!', 'c!'),
    );
    expect(amended.undo().canUndo, isFalse, reason: 'no step of its own');

    var limited = History(0, limit: 2);
    for (var i = 1; i <= 5; i++) {
      limited = limited.commit(i);
    }
    limited = limited.undo().undo();
    expect((limited.present, limited.canUndo), (3, false), reason: 'limit');
  });
}
