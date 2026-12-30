/// Guesses the language of song lyrics from their text, as a code the speech
/// packs know (see `asrPackFor`): by script for those with their own, and by
/// the most common short words for Latin-script ones. Null when unsure: no
/// recognition runs then.
String? guessLyricsLanguage(String text) {
  final letters = <String, int>{};
  for (final rune in text.runes) {
    final script = _scriptOf(rune);
    if (script != null) letters[script] = (letters[script] ?? 0) + 1;
  }
  if (letters.isEmpty) return null;
  final script = letters.entries
      .reduce((a, b) => a.value >= b.value ? a : b)
      .key;
  return switch (script) {
    'latin' => _byWords(text),
    'cyrillic' => _cyrillic(text),
    'arabic' => RegExp('[پچژگ]').hasMatch(text) ? 'fa' : 'ar',
    'kana' => 'ja',
    // Japanese mixes kanji with kana: any kana makes it Japanese.
    'han' => (letters['kana'] ?? 0) > 0 ? 'ja' : 'zh',
    _ => script,
  };
}

String? _scriptOf(int rune) {
  if (rune >= 0x41 && rune <= 0x24F) {
    return (rune <= 0x5A || (rune >= 0x61 && rune <= 0x7A) || rune >= 0xC0)
        ? 'latin'
        : null;
  }
  for (final (from, to, script) in _scripts) {
    if (rune >= from && rune <= to) return script;
  }
  return null;
}

const _scripts = [
  (0x0370, 0x03FF, 'el'),
  (0x0400, 0x04FF, 'cyrillic'),
  (0x0530, 0x058F, 'hy'),
  (0x0590, 0x05FF, 'he'),
  (0x0600, 0x06FF, 'arabic'),
  (0x0900, 0x097F, 'hi'),
  (0x0980, 0x09FF, 'bn'),
  (0x0E00, 0x0E7F, 'th'),
  (0x10A0, 0x10FF, 'ka'),
  (0x3040, 0x30FF, 'kana'),
  (0x4E00, 0x9FFF, 'han'),
  (0xAC00, 0xD7AF, 'ko'),
];

String _cyrillic(String text) {
  if (RegExp('[ўЎ]').hasMatch(text)) return 'be';
  if (RegExp('[іїєґІЇЄҐ]').hasMatch(text)) return 'uk';
  if (RegExp('[әғқңөұүһӘҒҚҢӨҰҮҺ]').hasMatch(text)) return 'kk';
  return 'ru';
}

String? _byWords(String text) {
  final counts = <String, int>{};
  var total = 0;
  for (final word in text.toLowerCase().split(
    RegExp(r"[^\p{L}']+", unicode: true),
  )) {
    if (word.isEmpty) continue;
    total++;
    for (final MapEntry(key: language, value: words) in _commonWords.entries) {
      if (words.contains(word)) counts[language] = (counts[language] ?? 0) + 1;
    }
  }
  if (counts.isEmpty) return null;
  final best = counts.entries.reduce((a, b) => a.value >= b.value ? a : b);
  // Too few telling words in a long text: unsure.
  return best.value * 20 >= total ? best.key : null;
}

/// Short words common in each language; a few are shared, so the count decides.
const _commonWords = {
  'en': {
    'the',
    'and',
    'you',
    'is',
    'it',
    'my',
    'me',
    'your',
    'i',
    "i'm",
    'are',
    'this',
    'with',
    'what',
    'love',
    'be',
    'all',
    'know',
    'can',
  },
  'es': {
    'el',
    'los',
    'las',
    'y',
    'que',
    'es',
    'mi',
    'yo',
    'tu',
    'te',
    'una',
    'por',
    'pero',
    'como',
    'más',
    'nada',
    'quiero',
    'vos',
    'sos',
    'estoy',
  },
  'pt': {
    'o',
    'os',
    'não',
    'que',
    'eu',
    'você',
    'meu',
    'uma',
    'com',
    'mais',
    'vou',
    'é',
    'nada',
    'do',
    'da',
    'tá',
    'quero',
    'pra',
  },
  'it': {
    'il',
    'che',
    'non',
    'di',
    'sono',
    'mi',
    'io',
    'tu',
    'è',
    'ti',
    'per',
    'una',
    'gli',
    'come',
    'della',
    'più',
    'voglio',
  },
  'fr': {
    'le',
    'les',
    'je',
    'et',
    'est',
    'pas',
    'tu',
    'moi',
    'des',
    'une',
    'dans',
    'qui',
    'mon',
    'toi',
    'nous',
    'ne',
    "c'est",
    "j'ai",
  },
  'de': {
    'der',
    'die',
    'das',
    'und',
    'ich',
    'nicht',
    'du',
    'ist',
    'ein',
    'mich',
    'mein',
    'auf',
    'wir',
    'sie',
    'mit',
    'dich',
  },
  'nl': {
    'de',
    'het',
    'een',
    'ik',
    'je',
    'niet',
    'en',
    'van',
    'mijn',
    'wat',
    'jij',
    'zijn',
    'maar',
    'ook',
  },
  'sv': {
    'och',
    'jag',
    'det',
    'är',
    'inte',
    'du',
    'att',
    'en',
    'som',
    'på',
    'mig',
    'med',
    'vi',
  },
  'pl': {
    'nie',
    'się',
    'jest',
    'to',
    'na',
    'że',
    'ja',
    'ty',
    'jak',
    'mnie',
    'tak',
    'co',
    'mi',
  },
  'tr': {
    'bir',
    've',
    'bu',
    'ben',
    'sen',
    'ne',
    'için',
    'çok',
    'gibi',
    'da',
    'de',
    'mi',
    'beni',
  },
  'ro': {
    'și',
    'nu',
    'în',
    'eu',
    'tu',
    'că',
    'mă',
    'te',
    'pe',
    'cu',
    'mai',
    'să',
  },
  'id': {
    'aku',
    'kau',
    'yang',
    'dan',
    'tak',
    'ini',
    'itu',
    'dia',
    'kita',
    'cinta',
    'tidak',
    'akan',
  },
  'vi': {
    'em',
    'anh',
    'không',
    'là',
    'và',
    'có',
    'một',
    'người',
    'những',
    'yêu',
    'đã',
  },
};
