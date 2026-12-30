import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A sticker of the library: its file name and the category it is listed in.
class StickerEntry {
  const StickerEntry({required this.codepoint, required this.category});

  final String codepoint;
  final String category;
}

/// The catalog's categories in the order the picker shows them, with their
/// label.
const stickerCategories = <String, String>{
  'Smileys and emotions': 'Caras',
  'People': 'Personas',
  'Animals and nature': 'Animales',
  'Food and drink': 'Comida',
  'Travel and places': 'Viajes',
  'Activities and events': 'Actividades',
  'Objects': 'Objetos',
  'Symbols': 'Símbolos',
  'Flags': 'Banderas',
};

/// The stickers of the library, in the catalog's own order (the file
/// assets/stickers/noto/index.json).
final stickerCatalogProvider = FutureProvider<List<StickerEntry>>((ref) async {
  final json = jsonDecode(
    await rootBundle.loadString('assets/stickers/noto/index.json'),
  ) as List<Object?>;
  return [
    for (final item in json.cast<Map<String, Object?>>())
      StickerEntry(
        codepoint: item['codepoint']! as String,
        category: item['category']! as String,
      ),
  ];
});
