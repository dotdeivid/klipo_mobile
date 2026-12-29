import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/features/lyrics/lrclib_client.dart';

void main() {
  test('only songs with synced lyrics are offered', () {
    const body = '''
[
  {"id": 1, "trackName": "Uno", "artistName": "A", "duration": 185.4,
   "syncedLyrics": "[00:01.00]Hola"},
  {"id": 2, "trackName": "Dos", "artistName": "B", "duration": 200,
   "syncedLyrics": null, "plainLyrics": "Hola"},
  {"id": 3, "trackName": "Tres", "artistName": "C", "duration": 90,
   "syncedLyrics": "  "}
]''';
    final matches = LrclibClient.parseSearch(body);
    expect(
      [for (final m in matches) (m.track, m.artist, m.durationSeconds, m.lrc)],
      [('Uno', 'A', 185.4, '[00:01.00]Hola')],
    );
  });
}
