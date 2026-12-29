import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../engine/engine_providers.dart';
import 'lrclib_client.dart';

/// The lyrics search the app uses; tests override it.
final lyricsSearchProvider = Provider<LyricsSearch>((ref) {
  final info = ref.watch(appInfoProvider);
  return LrclibClient(version: () async => (await info.version()).name);
});

/// A search field with live results (synced lyrics only) that waits
/// [debounce] after the last key; pops with the chosen song.
class LyricsSearchSheet extends ConsumerStatefulWidget {
  const LyricsSearchSheet({super.key});

  static const debounce = Duration(milliseconds: 400);

  @override
  ConsumerState<LyricsSearchSheet> createState() => _LyricsSearchSheetState();
}

class _LyricsSearchSheetState extends ConsumerState<LyricsSearchSheet> {
  Timer? _timer;
  int _query = 0;
  bool _loading = false;
  String? _message;
  List<LyricsMatch> _results = const [];

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _changed(String text) {
    _timer?.cancel();
    final query = text.trim();
    if (query.isEmpty) {
      _query++;
      setState(() {
        _loading = false;
        _message = null;
        _results = const [];
      });
      return;
    }
    _timer = Timer(LyricsSearchSheet.debounce, () => _search(query));
  }

  Future<void> _search(String query) async {
    final ticket = ++_query;
    setState(() => _loading = true);
    String? message;
    var results = const <LyricsMatch>[];
    try {
      results = await ref.read(lyricsSearchProvider).search(query);
      if (results.isEmpty) message = 'No hay letras sincronizadas para eso.';
    } on LyricsSearchException catch (e) {
      message = switch (e.failure) {
        LyricsSearchFailure.offline => 'Necesitás conexión a internet.',
        LyricsSearchFailure.busy =>
          'Demasiadas búsquedas seguidas. Probá en unos segundos.',
        LyricsSearchFailure.unavailable =>
          'No se pudo buscar la letra. Probá de nuevo.',
      };
    } on Object {
      message = 'No se pudo buscar la letra. Probá de nuevo.';
    }
    // A newer search started meanwhile: its result wins.
    if (!mounted || ticket != _query) return;
    setState(() {
      _loading = false;
      _message = message;
      _results = results;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          bottom: MediaQuery.viewInsetsOf(context).bottom + 8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Canción o artista',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _loading
                    ? const Padding(
                        padding: EdgeInsets.all(14),
                        child: SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : null,
              ),
              onChanged: _changed,
            ),
            const SizedBox(height: 8),
            if (_message case final message?)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _results.length,
                itemBuilder: (context, i) {
                  final match = _results[i];
                  return ListTile(
                    leading: const Icon(Icons.lyrics_outlined),
                    title: Text(match.track, maxLines: 1),
                    subtitle: Text(
                      '${match.artist} · ${_duration(match.durationSeconds)}',
                      maxLines: 1,
                    ),
                    onTap: () => Navigator.pop(context, match),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _duration(double seconds) {
    final total = seconds.round();
    return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')}';
  }
}
