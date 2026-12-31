import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/speech/asr_model_store.dart';
import 'package:klipo_mobile/speech/asr_models.dart';

/// Serves gzipped contents by file name and counts the downloads.
class _FakeServer {
  _FakeServer(Map<String, String> contents)
    : bodies = {
        for (final e in contents.entries)
          e.key: gzip.encode(utf8.encode(e.value)),
      };

  final Map<String, List<int>> bodies;
  final downloads = <String>[];

  /// Files whose download sends half and then nothing more.
  final stalled = <String>{};

  AsrModelFile file(String name) => AsrModelFile(name, bodies[name]!.length);

  Future<Stream<List<int>>> fetch(Uri url) async {
    final name = url.pathSegments.last;
    downloads.add(name);
    final body = bodies[name]!;
    if (!stalled.contains(name)) return Stream.value(body);
    return (StreamController<List<int>>()
          ..add(body.sublist(0, body.length ~/ 2)))
        .stream;
  }
}

void main() {
  test('asrPackFor finds the pack of a language', () {
    final cases = {
      'es': 'en-es-it-pt.tzf.gz',
      'EN': 'en-es-it-pt.tzf.gz',
      'uk': 'en-ru-uk.tzf.gz',
      'de': 'fr-de.tzf.gz',
      'xx': null,
    };
    for (final MapEntry(key: language, value: name) in cases.entries) {
      expect(asrPackFor(language)?.file.name, name, reason: language);
    }
  });

  test(
    'AsrModelStore downloads a pack once and rejects bad or stalled files',
    () async {
      final root = await Directory.systemTemp.createTemp('asr_store_test');
      addTearDown(() => root.delete(recursive: true));
      final server = _FakeServer({
        'p.tzf.gz': 'pack',
        'v.onnx.gz': 'vad',
        'short.tzf.gz': 'short',
        'bad.tzf.gz': 'bad',
        'slow.tzf.gz': 'slow',
      });
      server.stalled.add('slow.tzf.gz');
      // A wrong size, and bytes that are not gzip at all.
      server.bodies['short.tzf.gz'] = server.bodies['short.tzf.gz']!.sublist(1);
      server.bodies['bad.tzf.gz'] = List.filled(40, 7);
      // Left by a download the process died in.
      File('${root.path}/p.tzf.gz.dead.part').writeAsStringSync('half');
      final store = AsrModelStore(
        () async => root,
        server.fetch,
        vad: server.file('v.onnx.gz'),
        idleTimeout: const Duration(milliseconds: 50),
      );
      final pack = AsrPack(server.file('p.tzf.gz'));

      // Two callers at once share one download per file.
      expect(await store.has(pack), isFalse);
      final paths = await Future.wait([store.ensure(pack), store.ensure(pack)]);
      expect(File(paths[0].pack).readAsStringSync(), 'pack');
      expect(File(paths[0].vad).readAsStringSync(), 'vad');
      expect(await store.has(pack), isTrue);
      await store.ensure(pack);
      expect(server.downloads, unorderedEquals(['p.tzf.gz', 'v.onnx.gz']));

      final rejected = {
        'a wrong size': AsrPack(AsrModelFile('short.tzf.gz', 999)),
        'a corrupt gzip': AsrPack(server.file('bad.tzf.gz')),
        'a stalled download': AsrPack(server.file('slow.tzf.gz')),
      };
      for (final MapEntry(key: name, value: bad) in rejected.entries) {
        await expectLater(store.ensure(bad), throwsA(anything), reason: name);
        expect(await store.has(bad), isFalse, reason: name);
      }
      // Nothing half-written is left behind, from this run or an earlier one.
      final left = root.listSync().map((e) => e.uri.pathSegments.last).toSet();
      expect(left, {'p.tzf', 'v.onnx'});
    },
  );
}
