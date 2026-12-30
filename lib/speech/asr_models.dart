/// The on-device speech recognition models (tinyasr) and where to get them.
///
/// Each pack recognizes a few languages; the app downloads only the pack of the
/// language it needs, the first time, plus the speech detector every pack uses.
library;

/// A downloadable model file.
class AsrModelFile {
  const AsrModelFile(this.name, this.gzipBytes);

  /// The file name in the repository, gzipped (`<name>.gz`).
  final String name;

  /// The exact size of the gzipped file, checked after the download.
  final int gzipBytes;

  /// The name once unpacked.
  String get unpackedName => name.substring(0, name.length - '.gz'.length);

  /// Where to download it: a fixed revision, so the bytes never change.
  Uri get url => Uri.parse('$asrModelsBaseUrl/$name');
}

/// A recognizer pack and the languages it recognizes.
class AsrPack {
  const AsrPack(this.file);

  final AsrModelFile file;

  /// The language codes of the pack, as its file name lists them
  /// (`en-es-it-pt.tzf.gz`: en, es, it, pt).
  List<String> get languages =>
      file.name.substring(0, file.name.indexOf('.')).split('-');
}

/// The model repository at a fixed revision.
const asrModelsBaseUrl =
    'https://huggingface.co/TelegramMessenger/TinyASR/resolve/'
    '0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239/models';

/// The speech detector every pack loads with.
const asrVadFile = AsrModelFile('silero_vad.onnx.gz', 1936861);

/// Every recognizer pack of [asrModelsBaseUrl], with its gzipped size.
const asrPacks = [
  AsrPack(AsrModelFile('am.tzf.gz', 36730123)),
  AsrPack(AsrModelFile('ar.tzf.gz', 31288180)),
  AsrPack(AsrModelFile('be.tzf.gz', 36771925)),
  AsrPack(AsrModelFile('bg-sr-hr-bs-sl-mk.tzf.gz', 36792910)),
  AsrPack(AsrModelFile('bn.tzf.gz', 35834382)),
  AsrPack(AsrModelFile('el.tzf.gz', 35845004)),
  AsrPack(AsrModelFile('en-es-it-pt.tzf.gz', 32201841)),
  AsrPack(AsrModelFile('en-fa.tzf.gz', 30111631)),
  AsrPack(AsrModelFile('en-km.tzf.gz', 30127841)),
  AsrPack(AsrModelFile('en-ru-uk.tzf.gz', 33400935)),
  AsrPack(AsrModelFile('fa.tzf.gz', 35815690)),
  AsrPack(AsrModelFile('fr-de.tzf.gz', 32274593)),
  AsrPack(AsrModelFile('gu-bn-pa-si-or-as.tzf.gz', 38290793)),
  AsrPack(AsrModelFile('he.tzf.gz', 37799563)),
  AsrPack(AsrModelFile('hi-mr-ur.tzf.gz', 31845582)),
  AsrPack(AsrModelFile('hu-fi-et.tzf.gz', 37774766)),
  AsrPack(AsrModelFile('id-ms.tzf.gz', 31307736)),
  AsrPack(AsrModelFile('ja.tzf.gz', 38764152)),
  AsrPack(AsrModelFile('ka-hy.tzf.gz', 36813389)),
  AsrPack(AsrModelFile('kk-ky.tzf.gz', 37766858)),
  AsrPack(AsrModelFile('ko.tzf.gz', 37771646)),
  AsrPack(AsrModelFile('ku.tzf.gz', 36787158)),
  AsrPack(AsrModelFile('lt-lv.tzf.gz', 36807639)),
  AsrPack(AsrModelFile('mn.tzf.gz', 36715471)),
  AsrPack(AsrModelFile('my.tzf.gz', 35838550)),
  AsrPack(AsrModelFile('nl-sv-no-da-is-af.tzf.gz', 38278216)),
  AsrPack(AsrModelFile('pl-cs-sk.tzf.gz', 31813763)),
  AsrPack(AsrModelFile('ro-sq.tzf.gz', 36809390)),
  AsrPack(AsrModelFile('ta-te-kn-ml.tzf.gz', 38749394)),
  AsrPack(AsrModelFile('tg.tzf.gz', 36742394)),
  AsrPack(AsrModelFile('th-lo.tzf.gz', 36804870)),
  AsrPack(AsrModelFile('tk.tzf.gz', 36778359)),
  AsrPack(AsrModelFile('tr-az.tzf.gz', 31313496)),
  AsrPack(AsrModelFile('tt-ba.tzf.gz', 37754681)),
  AsrPack(AsrModelFile('uz.tzf.gz', 34192838)),
  AsrPack(AsrModelFile('vi.tzf.gz', 36794068)),
  AsrPack(AsrModelFile('yue.tzf.gz', 39728127)),
  AsrPack(AsrModelFile('zh.tzf.gz', 37248428)),
];

/// The pack that recognizes [language] (a code such as "es"), or null when no
/// pack has it. A language in several packs takes the first, alphabetically.
AsrPack? asrPackFor(String language) {
  final code = language.toLowerCase();
  for (final pack in asrPacks) {
    if (pack.languages.contains(code)) return pack;
  }
  return null;
}
