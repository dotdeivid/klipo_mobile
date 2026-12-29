import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../engine/engine_providers.dart';
import 'lrclib_client.dart';

/// The lyrics search the app uses; tests override it.
final lyricsSearchProvider = Provider<LyricsSearch>((ref) {
  final info = ref.watch(appInfoProvider);
  final client = LrclibClient(version: () async => (await info.version()).name);
  ref.onDispose(client.close);
  return client;
});

/// A search field with live results (synced lyrics only) that waits
/// [debounce] after the last key. Once a song is [selected] it shows only
/// that song, with a button to search again ([onSelected] with null).
class LyricsSearchField extends ConsumerStatefulWidget {
  const LyricsSearchField({
    required this.selected,
    required this.onSelected,
    super.key,
  });

  static const debounce = Duration(milliseconds: 400);

  final LyricsMatch? selected;
  final ValueChanged<LyricsMatch?> onSelected;

  @override
  ConsumerState<LyricsSearchField> createState() => _LyricsSearchFieldState();
}

class _LyricsSearchFieldState extends ConsumerState<LyricsSearchField> {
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
    _timer = Timer(LyricsSearchField.debounce, () => _search(query));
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
    if (widget.selected case final match?) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.lyrics_outlined),
        title: Text(match.track, maxLines: 1),
        subtitle: Text(_subtitle(match), maxLines: 1),
        trailing: IconButton(
          tooltip: 'Buscar otra',
          icon: const Icon(Icons.close),
          onPressed: () => widget.onSelected(null),
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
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
        if (_message case final message?)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ),
        for (final match in _results.take(_shown))
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.lyrics_outlined),
            title: Text(match.track, maxLines: 1),
            subtitle: Text(_subtitle(match), maxLines: 1),
            onTap: () => widget.onSelected(match),
          ),
      ],
    );
  }

  /// Results listed at once; the panel scrolls.
  static const _shown = 8;

  static String _subtitle(LyricsMatch match) =>
      '${match.artist} · ${_duration(match.durationSeconds)}';

  static String _duration(double seconds) {
    final total = seconds.round();
    return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')}';
  }
}
