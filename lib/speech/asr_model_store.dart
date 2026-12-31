import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../engine/engine_providers.dart';
import 'asr_models.dart';

/// Opens a download: the body of [url], or an error.
typedef AsrFetch = Future<Stream<List<int>>> Function(Uri url);

/// Why a model could not be made ready.
class AsrModelException implements Exception {
  const AsrModelException(this.message);

  final String message;

  @override
  String toString() => 'AsrModelException: $message';
}

/// The unpacked model files a recognition loads.
class AsrModelPaths {
  const AsrModelPaths({required this.pack, required this.vad});

  final String pack;
  final String vad;
}

/// Keeps the recognition models in the app's private files: downloads a pack
/// the first time it is needed and reuses it afterwards.
///
/// A file is checked by its exact size and by the gzip checksum while it is
/// unpacked, and only appears under its final name once complete, so an
/// interrupted download is never mistaken for a ready model.
class AsrModelStore {
  AsrModelStore(
    this._directory,
    this._fetch, {
    this.vad = asrVadFile,
    this.idleTimeout = const Duration(seconds: 30),
  });

  /// How long a download may go without receiving anything before it fails:
  /// a stalled connection must not keep the models pending forever.
  final Duration idleTimeout;

  final Future<Directory> Function() _directory;
  final AsrFetch _fetch;

  /// The speech detector loaded with every pack.
  final AsrModelFile vad;
  final _pending = <String, Future<String>>{};
  final _random = Random();

  /// Whether [pack] and the speech detector are already on the device.
  Future<bool> has(AsrPack pack) async {
    final folder = await _directory();
    return [pack.file, vad].every((f) => _readyFile(folder, f).existsSync());
  }

  /// The paths of [pack] and the speech detector, downloading what is missing.
  /// Throws [AsrModelException] (or an I/O error) when a file cannot be had.
  Future<AsrModelPaths> ensure(AsrPack pack) async {
    final paths = await Future.wait([_ensure(pack.file), _ensure(vad)]);
    return AsrModelPaths(pack: paths[0], vad: paths[1]);
  }

  // One download per file, however many callers wait for it.
  Future<String> _ensure(AsrModelFile file) => _pending.putIfAbsent(
    file.name,
    () => _download(file).whenComplete(() {
      // A block, not an arrow: whenComplete waits for a returned future, and
      // the removed value is this very download.
      _pending.remove(file.name);
    }),
  );

  File _readyFile(Directory folder, AsrModelFile file) =>
      File('${folder.path}/${file.unpackedName}');

  // Removes the parts of downloads cut by the process dying (the finally
  // below never ran), once, before this process downloads anything. Best
  // effort: a part it cannot remove must not stop the downloads.
  Future<void> _sweep(Directory folder) async {
    try {
      await for (final entry in folder.list()) {
        if (entry is File && entry.path.endsWith('.part')) {
          try {
            await entry.delete();
          } on FileSystemException {
            // Left for the next start.
          }
        }
      }
    } on FileSystemException {
      // Nothing listed: nothing to sweep.
    }
  }

  Future<void>? _swept;

  Future<String> _download(AsrModelFile file) async {
    final folder = await _directory();
    await folder.create(recursive: true);
    await (_swept ??= _sweep(folder));
    final ready = _readyFile(folder, file);
    if (await ready.exists() && await ready.length() > 0) return ready.path;

    final tag = _random.nextInt(1 << 32).toRadixString(16);
    final gz = File('${folder.path}/${file.name}.$tag.part');
    final unpacked = File('${ready.path}.$tag.part');
    try {
      final body = await _fetch(file.url).timeout(idleTimeout);
      await body
          .timeout(
            idleTimeout,
            onTimeout: (sink) => sink
              ..addError(AsrModelException('${file.name}: download stalled'))
              ..close(),
          )
          .pipe(gz.openWrite());
      final size = await gz.length();
      if (size != file.gzipBytes) {
        throw AsrModelException(
          '${file.name}: got $size bytes, expected ${file.gzipBytes}',
        );
      }
      // The gzip decoder checks the CRC of the data: a corrupt file throws.
      // Off the UI isolate: tens of megabytes to inflate.
      final (from, to) = (gz.path, unpacked.path);
      await Isolate.run(
        () =>
            File(from)
                .openRead()
                .transform(gzip.decoder)
                .pipe(File(to).openWrite()),
      );
      await unpacked.rename(ready.path);
      return ready.path;
    } finally {
      for (final part in [gz, unpacked]) {
        if (await part.exists()) await part.delete();
      }
    }
  }
}

/// Downloads over HTTPS, following redirects. A server that connects but
/// sends no answer in 30 s is given up, its socket closed.
Future<Stream<List<int>>> httpAsrFetch(Uri url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    final response = await (await client.getUrl(url)).close().timeout(
      const Duration(seconds: 30),
      onTimeout: () {
        client.close(force: true);
        throw AsrModelException('${url.path}: no answer');
      },
    );
    if (response.statusCode != HttpStatus.ok) {
      throw AsrModelException('${url.path}: HTTP ${response.statusCode}');
    }
    return response;
  } finally {
    // Lets the open response finish, then frees the client.
    client.close();
  }
}

/// The models live next to the projects, in the app's private files.
final asrModelStoreProvider = Provider<AsrModelStore>((ref) {
  final storage = ref.watch(projectStorageProvider);
  return AsrModelStore(() async {
    final projects = Directory(await storage.projectsDirectory());
    return Directory('${projects.parent.path}/asr');
  }, httpAsrFetch);
});
