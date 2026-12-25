// Builds the bundled color filters (assets/filters/) from .cube LUT files.
//
//   dart run tool/build_filters.dart [<luts-dir>] [<sample.jpeg>]
//
// Defaults: ../ON1_All_LUTs and ../img_filtro.jpeg (relative to mobile/).
// For every "For Other Programs" folder of the LUT
// pack it writes:
//   assets/filters/luts/<id>.png    N x N^2 LUT image the engine loads
//   assets/filters/thumbs/<id>.jpg  the sample with the LUT applied
//   assets/filters/sample.jpg       the sample without a filter ("Ninguno")
//   assets/filters/manifest.json    categories and filters, in order
// Re-running replaces everything under assets/filters/.

import 'dart:convert';
import 'dart:io';

import 'package:image/image.dart' as img;

import 'lut_tools.dart';

/// Lattice points per side of the written LUTs (the sources have 32 or 33).
const lutSize = 25;

/// Side of the square thumbnails, in pixels.
const thumbSize = 160;

/// A category: its folder in the pack, its id and Spanish name, and the word
/// that replaces the file-name prefix of numbered filters ("BW3" -> "B/N 3").
class _Category {
  const _Category(this.folder, this.id, this.name, this.numbered);

  final String folder;
  final String id;
  final String name;
  final String numbered;
}

const _categories = [
  _Category('ON1 Black & White LUTs', 'bw', 'Blanco y negro', 'B/N'),
  _Category('ON1 Cinematic LUTs', 'cinematic', 'Cinemático', 'Cine'),
  _Category('ON1 Color & Mood LUTs', 'mood', 'Color y ambiente', ''),
  _Category('ON1 Color Boost LUTs', 'boost', 'Color intenso', ''),
  _Category('ON1 Landscape LUTs', 'landscape', 'Paisaje', 'Paisaje'),
  _Category(
    'ON1 Lifestyle & Commercial LUTs',
    'lifestyle',
    'Estilo de vida',
    'Estilo',
  ),
  _Category('ON1 Moody LUTs', 'moody', 'Moody', 'Moody'),
  _Category('ON1 Nature & Wildlife LUTs', 'nature', 'Naturaleza', 'Natura'),
  _Category('ON1 Portrait LUTs', 'portrait', 'Retrato', 'Retrato'),
];

void main(List<String> args) {
  final lutsDir = Directory(args.isNotEmpty ? args[0] : '../ON1_All_LUTs');
  final sampleFile = File(args.length > 1 ? args[1] : '../img_filtro.jpeg');
  final out = Directory('assets/filters');
  if (out.existsSync()) out.deleteSync(recursive: true);
  Directory('${out.path}/luts').createSync(recursive: true);
  Directory('${out.path}/thumbs').createSync(recursive: true);

  final full = img.decodeJpg(sampleFile.readAsBytesSync())!;
  final side = full.width < full.height ? full.width : full.height;
  final square = img.copyCrop(
    full,
    x: (full.width - side) ~/ 2,
    y: (full.height - side) ~/ 2,
    width: side,
    height: side,
  );
  final sample = img.copyResize(
    square,
    width: thumbSize,
    height: thumbSize,
    interpolation: img.Interpolation.average,
  );
  File('${out.path}/sample.jpg')
      .writeAsBytesSync(img.encodeJpg(sample, quality: 80));

  final manifest = <Map<String, Object?>>[];
  for (final category in _categories) {
    final folder = Directory('${lutsDir.path}/${category.folder}');
    final cubes = folder
        .listSync(recursive: true)
        .whereType<File>()
        .where(
          (f) =>
              f.path.endsWith('.cube') && f.path.contains('For Other Programs'),
        )
        .toList();
    final filters = [
      for (final f in cubes)
        _Filter.of(
          category,
          f.uri.pathSegments.last.replaceAll('.cube', ''),
          f,
        ),
    ]..sort(_Filter.compare);
    for (final filter in filters) {
      final lut = parseCube(filter.file.readAsStringSync()).resampled(lutSize);
      File('${out.path}/luts/${filter.id}.png')
          .writeAsBytesSync(img.encodePng(toLutImage(lut), level: 9));
      File('${out.path}/thumbs/${filter.id}.jpg')
          .writeAsBytesSync(img.encodeJpg(applyLut(lut, sample), quality: 80));
    }
    manifest.add({
      'id': category.id,
      'name': category.name,
      'filters': [
        for (final f in filters) {'id': f.id, 'name': f.name},
      ],
    });
    stdout.writeln('${category.name}: ${filters.length} filters');
  }
  File('${out.path}/manifest.json').writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert({'categories': manifest})}\n',
  );
}

class _Filter {
  _Filter(this.id, this.name, this.number, this.file);

  factory _Filter.of(_Category category, String stem, File file) {
    final match = RegExp(r'^[A-Za-z]+[- ]?(\d+)$').firstMatch(stem);
    if (match != null && category.numbered.isNotEmpty) {
      final n = int.parse(match.group(1)!);
      return _Filter('${category.id}_$n', '${category.numbered} $n', n, file);
    }
    final name = stem.replaceAll(RegExp(r'[_-]+'), ' ').trim();
    final slug = name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    return _Filter('${category.id}_$slug', name, null, file);
  }

  final String id;
  final String name;
  final int? number;
  final File file;

  static int compare(_Filter a, _Filter b) =>
      a.number != null && b.number != null
      ? a.number!.compareTo(b.number!)
      : a.name.compareTo(b.name);
}
