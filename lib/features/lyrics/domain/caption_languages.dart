import '../../../speech/asr_models.dart';

/// The name shown for each language the recognizer knows.
const _names = {
  'af': 'Afrikáans', 'am': 'Amárico', 'ar': 'Árabe', 'as': 'Asamés', //
  'az': 'Azerí', 'ba': 'Baskir', 'be': 'Bielorruso', 'bg': 'Búlgaro', //
  'bn': 'Bengalí', 'bs': 'Bosnio', 'cs': 'Checo', 'da': 'Danés', //
  'de': 'Alemán', 'el': 'Griego', 'en': 'Inglés', 'es': 'Español', //
  'et': 'Estonio', 'fa': 'Persa', 'fi': 'Finés', 'fr': 'Francés', //
  'gu': 'Guyaratí', 'he': 'Hebreo', 'hi': 'Hindi', 'hr': 'Croata', //
  'hu': 'Húngaro', 'hy': 'Armenio', 'id': 'Indonesio', 'is': 'Islandés', //
  'it': 'Italiano', 'ja': 'Japonés', 'ka': 'Georgiano', 'kk': 'Kazajo', //
  'km': 'Jemer', 'kn': 'Canarés', 'ko': 'Coreano', 'ku': 'Kurdo', //
  'ky': 'Kirguís', 'lo': 'Lao', 'lt': 'Lituano', 'lv': 'Letón', //
  'mk': 'Macedonio', 'ml': 'Malayalam', 'mn': 'Mongol', 'mr': 'Maratí', //
  'ms': 'Malayo', 'my': 'Birmano', 'nl': 'Neerlandés', 'no': 'Noruego', //
  'or': 'Oriya', 'pa': 'Panyabí', 'pl': 'Polaco', 'pt': 'Portugués', //
  'ro': 'Rumano', 'ru': 'Ruso', 'si': 'Cingalés', 'sk': 'Eslovaco', //
  'sl': 'Esloveno', 'sq': 'Albanés', 'sr': 'Serbio', 'sv': 'Sueco', //
  'ta': 'Tamil', 'te': 'Telugu', 'tg': 'Tayiko', 'th': 'Tailandés', //
  'tk': 'Turcomano', 'tr': 'Turco', 'tt': 'Tártaro', 'uk': 'Ucraniano', //
  'ur': 'Urdu', 'uz': 'Uzbeko', 'vi': 'Vietnamita', 'yue': 'Cantonés', //
  'zh': 'Chino', //
};

/// The name of language [code], or the code itself when it has none.
String captionLanguageName(String code) => _names[code] ?? code;

/// Every language captions can be made in, by name.
List<String> captionLanguages() {
  final codes = {for (final pack in asrPacks) ...pack.languages}.toList();
  return codes
    ..sort((a, b) => captionLanguageName(a).compareTo(captionLanguageName(b)));
}

/// The language offered first: the last one picked, else the device's,
/// else Spanish; always one with a model.
String defaultCaptionLanguage({String? last, required String device}) {
  for (final code in [?last, device.toLowerCase()]) {
    if (asrPackFor(code) != null) return code;
  }
  return 'es';
}
