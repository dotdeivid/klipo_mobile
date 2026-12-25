import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One bundled color filter. Its LUT image and thumbnail are assets named
/// after the [id] (see tool/build_filters.dart).
class FilterEntry {
  const FilterEntry({required this.id, required this.name});

  final String id;
  final String name;

  String get thumbAsset => 'assets/filters/thumbs/$id.jpg';
}

class FilterCategory {
  const FilterCategory({
    required this.id,
    required this.name,
    required this.filters,
  });

  final String id;
  final String name;
  final List<FilterEntry> filters;
}

/// The sample picture without a filter, shown by "Ninguno".
const filterSampleAsset = 'assets/filters/sample.jpg';

/// Reads the manifest written by tool/build_filters.dart.
List<FilterCategory> parseFilterManifest(String json) {
  final root = jsonDecode(json) as Map<String, Object?>;
  return [
    for (final c in (root['categories']! as List).cast<Map<String, Object?>>())
      FilterCategory(
        id: c['id']! as String,
        name: c['name']! as String,
        filters: [
          for (final f in (c['filters']! as List).cast<Map<String, Object?>>())
            FilterEntry(id: f['id']! as String, name: f['name']! as String),
        ],
      ),
  ];
}

/// The bundled filters, by category.
final filterCatalogProvider = FutureProvider<List<FilterCategory>>(
  (ref) async => parseFilterManifest(
    await rootBundle.loadString('assets/filters/manifest.json'),
  ),
);
