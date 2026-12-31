import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/editor/application/audio_import.dart';
import 'package:klipo_mobile/editor/domain/clip.dart';
import 'package:klipo_mobile/features/lyrics/domain/lyrics_style.dart';
import 'package:klipo_mobile/features/lyrics/animation_panel.dart';
import 'package:klipo_mobile/features/lyrics/lrclib_client.dart';
import 'package:klipo_mobile/features/lyrics/lyrics_search_field.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/clip_faker.dart';

const _song = LyricsMatch(
  track: 'Loca',
  artist: 'Tan Biónica',
  durationSeconds: 209,
  lrc: '[00:01.00]Loca',
);

class _FakeSearch implements LyricsSearch {
  @override
  Future<List<LyricsMatch>> search(String query) async => [_song];

  @override
  Future<bool> reachable() async => true;
}

class _FakeImporter implements AudioImporter {
  _FakeImporter(this.audio);

  final AudioClip audio;

  @override
  Future<List<AudioClip>?> pickFiles() async => [audio];

  @override
  Future<AudioClip> audioOfClip(VisualClip clip) async => audio;
}

void main() {
  final picked = fakeAudio(name: 'Tan Bionica - Loca.mp4');
  final placed = fakeAudio(name: 'Ya en la línea de tiempo');
  // Without an audio the panel asks for one; with the audio already placed
  // it only asks for the style and the song.
  for (final (name, given, expected) in [
    ('picks its audio', null, picked),
    ('uses the placed audio', placed, placed),
  ]) {
    testWidgets('the animation panel $name', (tester) async {
      LyricsChoice? choice;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lyricsSearchProvider.overrideWithValue(_FakeSearch()),
            audioImporterProvider.overrideWithValue(_FakeImporter(picked)),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () async => choice = await Navigator.push(
                  context,
                  MaterialPageRoute<LyricsChoice>(
                    builder: (_) => Scaffold(
                      body: SingleChildScrollView(
                        child: AnimationPanel(audio: given, onOffline: () {}),
                      ),
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // "Ninguno" first and chosen: nothing to search yet.
      expect(find.text('Ninguno'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);

      await tester.tap(find.text('Typewriter'));
      await tester.pump();
      FilledButton listo() => tester.widget(find.byType(FilledButton));
      expect(listo().onPressed, isNull, reason: 'no song yet');

      await tester.enterText(find.byType(TextField), 'loca');
      await tester.pump(LyricsSearchField.debounce);
      await tester.pump();
      await tester.tap(find.text('Loca'));
      await tester.pump();
      expect(find.byType(TextField), findsNothing, reason: 'song chosen');

      if (given == null) {
        expect(listo().onPressed, isNull, reason: 'no audio yet');
        await tester.tap(find.text('Agregar audio'));
        await tester.pump();
        expect(find.text('Tan Bionica - Loca.mp4'), findsOneWidget);
      } else {
        expect(find.text('Agregar audio'), findsNothing);
      }

      await tester.ensureVisible(find.text('Listo'));
      await tester.tap(find.text('Listo'));
      await tester.pump();
      expect(choice?.style, LyricsStyle.typewriter);
      expect(choice?.match, same(_song));
      expect(choice?.audio, same(expected));
    });
  }
}
