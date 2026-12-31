import 'package:flutter_test/flutter_test.dart';
import 'package:klipo_mobile/speech/lyrics_language.dart';

void main() {
  test('guesses the language of lyrics from their text', () {
    const cases = {
      'Loca, vos no entendés nada a vivir, se fueron con septiembre tus ganas':
          'es',
      "I know you love me, and it's all you can be": 'en',
      'Eu não quero mais nada, você é o meu amor': 'pt',
      'Non sono più io, voglio che tu sia mia': 'it',
      "Je ne suis pas moi, c'est toi qui es dans mon cœur": 'fr',
      'Ich liebe dich und du bist nicht mein': 'de',
      'Я тебя люблю, не уходи': 'ru',
      'Я тебе кохаю, ти моя їжа': 'uk',
      '君の名前を呼んでいる': 'ja',
      '我爱你中国': 'zh',
      '사랑해요 너를': 'ko',
      'Σ\'αγαπώ πολύ': 'el',
      '♪ ... 123': null,
      'Zzz brr pfff': null,
    };
    for (final MapEntry(key: text, value: language) in cases.entries) {
      expect(guessLyricsLanguage(text), language, reason: text);
    }
  });
}
