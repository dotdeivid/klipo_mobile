import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A song lrclib.net has synced lyrics for.
class LyricsMatch {
  const LyricsMatch({
    required this.track,
    required this.artist,
    required this.durationSeconds,
    required this.lrc,
  });

  final String track;
  final String artist;
  final double durationSeconds;

  /// The synced lyrics, in LRC.
  final String lrc;
}

/// Why a lyrics search failed.
enum LyricsSearchFailure { offline, busy, unavailable }

class LyricsSearchException implements Exception {
  const LyricsSearchException(this.failure);

  final LyricsSearchFailure failure;

  @override
  String toString() => 'LyricsSearchException($failure)';
}

/// Searches synced lyrics on lrclib.net (no key, no user data; only the
/// query is sent).
abstract interface class LyricsSearch {
  /// Songs matching [query] that have synced lyrics; throws
  /// [LyricsSearchException].
  Future<List<LyricsMatch>> search(String query);

  /// Whether lrclib.net can be reached now.
  Future<bool> reachable();
}

/// [LyricsSearch] over HTTPS with dart:io. Identifies itself as
/// `Klipo/<version>`; when asked to slow down (429) it waits what
/// `Retry-After` says, up to [maxRetryWait], and tries once more.
class LrclibClient implements LyricsSearch {
  LrclibClient({required this.version, HttpClient? client})
    : _client = client ?? HttpClient()
        ..connectionTimeout = const Duration(seconds: 8);

  static const host = 'lrclib.net';
  static const maxRetryWait = Duration(seconds: 5);

  /// The app's version name, sent in the User-Agent.
  final Future<String> Function() version;
  final HttpClient _client;

  /// Frees the connections; the client is not used afterwards.
  void close() => _client.close(force: true);

  @override
  Future<List<LyricsMatch>> search(String query) async {
    final uri = Uri.https(host, '/api/search', {'q': query});
    try {
      var response = await _get(uri);
      if (response.statusCode == HttpStatus.tooManyRequests) {
        final wait = _retryAfter(response);
        await response.drain<void>();
        if (wait == null || wait > maxRetryWait) {
          throw const LyricsSearchException(LyricsSearchFailure.busy);
        }
        await Future<void>.delayed(wait);
        response = await _get(uri);
      }
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw LyricsSearchException(
          response.statusCode == HttpStatus.tooManyRequests
              ? LyricsSearchFailure.busy
              : LyricsSearchFailure.unavailable,
        );
      }
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 12));
      return parseSearch(body);
    } on LyricsSearchException {
      rethrow;
    } on SocketException {
      throw const LyricsSearchException(LyricsSearchFailure.offline);
    } on TimeoutException {
      throw const LyricsSearchException(LyricsSearchFailure.offline);
    } on Object {
      // TLS failures, unexpected JSON shapes and the like.
      throw const LyricsSearchException(LyricsSearchFailure.unavailable);
    }
  }

  @override
  Future<bool> reachable() async {
    try {
      final found = await InternetAddress.lookup(host)
          .timeout(const Duration(seconds: 3));
      return found.isNotEmpty;
    } on Object {
      return false;
    }
  }

  Future<HttpClientResponse> _get(Uri uri) async {
    final request = await _client.getUrl(uri);
    request.headers.set(
      HttpHeaders.userAgentHeader,
      'Klipo/${await version()}',
    );
    return request.close().timeout(const Duration(seconds: 12));
  }

  static Duration? _retryAfter(HttpClientResponse response) {
    final seconds = int.tryParse(
      response.headers.value(HttpHeaders.retryAfterHeader) ?? '',
    );
    return seconds == null ? null : Duration(seconds: seconds);
  }

  /// The songs with synced lyrics in an `/api/search` response.
  static List<LyricsMatch> parseSearch(String body) => [
    for (final item in jsonDecode(body) as List<Object?>)
      if (item
          case {
            'trackName': final String track,
            'artistName': final String artist,
            'duration': final num duration,
            'syncedLyrics': final String lrc,
          }
          when lrc.trim().isNotEmpty)
        LyricsMatch(
          track: track,
          artist: artist,
          durationSeconds: duration.toDouble(),
          lrc: lrc,
        ),
  ];
}
