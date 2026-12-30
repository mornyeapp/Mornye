import 'package:mornye/services/lyrics_language_guess.dart';
import 'package:mornye/services/lyrics_translation_languages.dart';

/// One downloadable file of the model that hears when known words are sung.
class WordTimingPack {
  const WordTimingPack(this.id, this.languages, this.size, this.checksum);

  /// The file's name without its endings.
  final String id;

  /// The languages it is offered for, as base codes.
  final List<String> languages;

  /// Bytes to download, packed.
  final int size;

  /// SHA-256 of the packed file.
  final String checksum;

  Uri get url => Uri.https(
    'huggingface.co',
    '/TelegramMessenger/TinyASR/resolve/$_revision/models/$id.tzf.gz',
  );

  /// "English, Español, Italiano, Português".
  String get names => languages.map(wordTimingLanguageName).join(', ');
}

/// The files never change under a revision, so the checksums stay right.
const _revision = '0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239';

/// The packs, the most common languages first.
const wordTimingPacks = <WordTimingPack>[
  WordTimingPack(
    'en-es-it-pt',
    ['en', 'es', 'it', 'pt'],
    32201841,
    '7f2dcfcf16abd076769291aff538afa48ae08697c1ec69b90c7b9896f28b2e20',
  ),
  WordTimingPack(
    'fr-de',
    ['fr', 'de'],
    32274593,
    'bad824503ae2250abab9004e36e863746e540209e01200a2294314e185a6b226',
  ),
  WordTimingPack(
    'id-ms',
    ['id', 'ms'],
    31307736,
    '5f4dc3a9a59b4ffbac3dfcef3cbd487c1859cb3967f38c1400e7a85230ae7eac',
  ),
  WordTimingPack(
    'ja',
    ['ja'],
    38764152,
    'a45ae9ceefd835f445129186d305162ee40a2c7603b2c8bd762e4a51cbb303d7',
  ),
  WordTimingPack(
    'ko',
    ['ko'],
    37771646,
    '90628502ceb88b0d06f7d47a0d01f2a2c5be7ff5df940050c8a58837396a24f0',
  ),
  WordTimingPack(
    'zh',
    ['zh'],
    37248428,
    '533cd1ccf30fc6f4e0308dfa81f80f0323bacc51a927c1850a24e7a8e176bb59',
  ),
  WordTimingPack(
    'en-ru-uk',
    ['ru', 'uk'],
    33400935,
    '5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53',
  ),
  WordTimingPack(
    'tr-az',
    ['tr', 'az'],
    31313496,
    '8c24de3262e4615cb0734a32be7ebf9e48eaddf60d9a9bfd4f95d16bb0691a78',
  ),
  WordTimingPack(
    'vi',
    ['vi'],
    36794068,
    '57435cb0ccc03aabd571b15fe550dcb5474f7abc75d4e7f541aaa7d5cf6d25fe',
  ),
  WordTimingPack(
    'pl-cs-sk',
    ['pl', 'cs', 'sk'],
    31813763,
    '66ecf9a7b787e9dc77e8b1eb56357e38f309101ea8c531825b34961f8da891fd',
  ),
  WordTimingPack(
    'nl-sv-no-da-is-af',
    ['nl', 'sv', 'no', 'da', 'is', 'af'],
    38278216,
    'f3953e13b986071c11fc333ae6d9ca973fc0a67e9364fb5203e4ac7082e8d234',
  ),
  WordTimingPack(
    'hi-mr-ur',
    ['hi', 'mr', 'ur'],
    31845582,
    'e3e961db0dfb0fc7508b70015280a1e7aae97d5a458840ca08b7d475e59a94ed',
  ),
  WordTimingPack(
    'ar',
    ['ar'],
    31288180,
    'ab77dcb6a17fd2b4b0d0ecf1534f6b1147ab28dbabcd6e5a4c4340bdd5eeb4e3',
  ),
  WordTimingPack(
    'th-lo',
    ['th', 'lo'],
    36804870,
    '0293cfe94a3a344c308365e348570427d6436f7bcc737da961d69eedc4c2b7d8',
  ),
  WordTimingPack(
    'yue',
    ['yue'],
    39728127,
    '8e7cce5aed5c546930259bb7f0eb5073b72194c2a403775b5b30e00c32fec29e',
  ),
  WordTimingPack(
    'bg-sr-hr-bs-sl-mk',
    ['bg', 'sr', 'hr', 'bs', 'sl', 'mk'],
    36792910,
    '5a0818f88129b4ca15a6e5684901329a056661d9b8b8025d69ac8bb242d9d189',
  ),
  WordTimingPack(
    'hu-fi-et',
    ['hu', 'fi', 'et'],
    37774766,
    '1a9748a89206e1dd0d34111d36e9c26e6ce81118da9258287601adcaaebca353',
  ),
  WordTimingPack(
    'ro-sq',
    ['ro', 'sq'],
    36809390,
    '3ded1e7a2330cf38ebabbf1521d90f91ab6f3c32fbf01be009910fc190546d91',
  ),
  WordTimingPack(
    'el',
    ['el'],
    35845004,
    'd3f8672c1908d2bcc34c92ee33b32ea89deea0c0e94559b923d5b4a7f3cc2361',
  ),
  WordTimingPack(
    'he',
    ['he'],
    37799563,
    'dcda824d137c690816796803af6dfccaab82beb3a1d9387e446803b12aa2d365',
  ),
  WordTimingPack(
    'fa',
    ['fa'],
    35815690,
    '88dce8f9af55e337f325834222808017fe5764a35e5a8ac52375b4779808e71f',
  ),
  WordTimingPack(
    'bn',
    ['bn'],
    35834382,
    'acf676cdf33b97072f83224a5af7af105f1a4d86d7e448b6a4afc5d387cba791',
  ),
  WordTimingPack(
    'ta-te-kn-ml',
    ['ta', 'te', 'kn', 'ml'],
    38749394,
    '650a602c38c3472f0edc7aed79419fa059dc1b8887dc2e49e2333503add04853',
  ),
  WordTimingPack(
    'gu-bn-pa-si-or-as',
    ['gu', 'pa', 'si', 'or', 'as'],
    38290793,
    '5199fb8981ed019731d7baa1b078043607814b9c10ee76f0ef741a4583d9c83d',
  ),
  WordTimingPack(
    'lt-lv',
    ['lt', 'lv'],
    36807639,
    '908d833e27a77289c20ff114b9567e45836d33eb7b79af037df649906b7d6991',
  ),
  WordTimingPack(
    'be',
    ['be'],
    36771925,
    '550c75a2e67f7d9a8f9a294a30d174ea3d4e6823035ce7905581f034c406f744',
  ),
  WordTimingPack(
    'kk-ky',
    ['kk', 'ky'],
    37766858,
    '9af0bc3bb49824d7c5e02a9f81118b19d5d8984af75479a8ab18e8e0ccc7bd12',
  ),
  WordTimingPack(
    'uz',
    ['uz'],
    34192838,
    '28593eb4d94907077162a508c3953913e25ee1ae7e1c49888812e86e4a955546',
  ),
  WordTimingPack(
    'tk',
    ['tk'],
    36778359,
    '17c8a03f92f6a80f3d20536fea81b685b8fe801f7b2226c767cf0f27fb27c967',
  ),
  WordTimingPack(
    'tg',
    ['tg'],
    36742394,
    '362f72d70df36b7c7dfeb78b440165d2c3035468dcb39eed0997aa371ebe2f69',
  ),
  WordTimingPack(
    'tt-ba',
    ['tt', 'ba'],
    37754681,
    '3417ec872ce7cd9fff0935534a01d788d05b66d5c3e1b6c84f2b46d020442052',
  ),
  WordTimingPack(
    'mn',
    ['mn'],
    36715471,
    '4ad0c074a4996f2e7de27a96504b5967fb53dc218b1c701c7c7b34d87f50f295',
  ),
  WordTimingPack(
    'ka-hy',
    ['ka', 'hy'],
    36813389,
    '28977ea8f4dae34968e1bc8f717dc8c34773fdbad97e5991c4fa369e22e5d73b',
  ),
  WordTimingPack(
    'ku',
    ['ku'],
    36787158,
    '142e1985f19571e75761fecd7d40d27d67f6c21090e4245cdebbb28205b08ae8',
  ),
  WordTimingPack(
    'am',
    ['am'],
    36730123,
    '51a75b6df8bdc1b1d220015c5a9849499dfe63b8e1c59b7e9d4fa5777f6bb827',
  ),
  WordTimingPack(
    'my',
    ['my'],
    35838550,
    'd0deec7b8c745e5f66424c3b98e745d300b0c5f881372a040216dfcbdffda7ce',
  ),
  WordTimingPack(
    'en-km',
    ['km'],
    30127841,
    '3c967ecf85208ef859f8610084df306b844f01a82f072aeda1413f960774d590',
  ),
];

/// Endonyms the translation languages do not have, or have by region only.
const _names = {
  'am': ('አማርኛ', 'Amharic'),
  'as': ('অসমীয়া', 'Assamese'),
  'az': ('Azərbaycanca', 'Azerbaijani'),
  'ba': ('Башҡортса', 'Bashkir'),
  'be': ('Беларуская', 'Belarusian'),
  'bs': ('Bosanski', 'Bosnian'),
  'hy': ('Հայերեն', 'Armenian'),
  'is': ('Íslenska', 'Icelandic'),
  'ka': ('ქართული', 'Georgian'),
  'km': ('ខ្មែរ', 'Khmer'),
  'ku': ('Kurdî', 'Kurdish'),
  'ky': ('Кыргызча', 'Kyrgyz'),
  'lo': ('ລາວ', 'Lao'),
  'mk': ('Македонски', 'Macedonian'),
  'mn': ('Монгол', 'Mongolian'),
  'my': ('မြန်မာ', 'Burmese'),
  'no': ('Norsk', 'Norwegian'),
  'or': ('ଓଡ଼ିଆ', 'Odia'),
  'pt': ('Português', 'Portuguese'),
  'si': ('සිංහල', 'Sinhala'),
  'sq': ('Shqip', 'Albanian'),
  'tg': ('Тоҷикӣ', 'Tajik'),
  'tk': ('Türkmençe', 'Turkmen'),
  'tt': ('Татарча', 'Tatar'),
  'yue': ('粵語', 'Cantonese'),
  'zh': ('中文', 'Chinese'),
};

/// A language's name for itself.
String wordTimingLanguageName(String code) =>
    _names[code]?.$1 ?? lyricsTranslationLanguageFor(code)?.nativeName ?? code;

/// A language's English name, which the lists are sorted by.
String wordTimingEnglishName(String code) =>
    _names[code]?.$2 ?? lyricsTranslationLanguageFor(code)?.englishName ?? code;

WordTimingPack? wordTimingPackById(String id) =>
    wordTimingPacks.where((pack) => pack.id == id).firstOrNull;

WordTimingPack? wordTimingPackFor(String language) =>
    wordTimingPacks.where((p) => p.languages.contains(language)).firstOrNull;

/// The pack for lyrics, and their language where the text settles it; the
/// model tells the languages of a pack apart by ear.
typedef WordTimingLanguage = ({WordTimingPack pack, String? language});

/// Which pack hears [texts], one song's lines. Null when they do not say.
WordTimingLanguage? guessWordTimingLanguage(List<String> texts) {
  final guess = guessLyricsLanguage(texts)?.split('-').first;
  if (guess != null) {
    final pack = wordTimingPackFor(guess);
    return pack == null ? null : (pack: pack, language: guess);
  }
  final pack = wordTimingPackById(_packByScript(texts.join('\n')) ?? '');
  return pack == null ? null : (pack: pack, language: null);
}

/// Scripts the translation targets lack, by their range of characters.
const _scripts = [
  (0x0900, 0x097F, 'hi-mr-ur'),
  (0x0B00, 0x0B7F, 'gu-bn-pa-si-or-as'),
  (0x0D80, 0x0DFF, 'gu-bn-pa-si-or-as'),
  (0x0E80, 0x0EFF, 'th-lo'),
  (0x1000, 0x109F, 'my'),
  (0x10A0, 0x10FF, 'ka-hy'),
  (0x0530, 0x058F, 'ka-hy'),
  (0x1200, 0x137F, 'am'),
  (0x1780, 0x17FF, 'en-km'),
];

/// Cyrillic letters only these write, the clearest first.
const _cyrillicMarks = [
  ('ҙҫҡ', 'tt-ba'),
  ('әҗ', 'tt-ba'),
  ('ҷҳӣӯ', 'tg'),
  ('ѓќѕ', 'bg-sr-hr-bs-sl-mk'),
  ('ў', 'be'),
  ('ң', 'kk-ky'),
  ('өү', 'mn'),
  ('ы', 'en-ru-uk'),
  ('іїє', 'en-ru-uk'),
];

final _letter = RegExp(r'\p{L}', unicode: true);

String? _packByScript(String text) {
  final counts = <String, int>{};
  var letters = 0;
  var latin = 0;
  var cyrillic = 0;
  for (final match in _letter.allMatches(text)) {
    final rune = match[0]!.runes.first;
    letters++;
    if (rune < 0x250 || (rune >= 0x1E00 && rune < 0x1F00)) {
      latin++;
    } else if (rune >= 0x400 && rune < 0x530) {
      cyrillic++;
    } else {
      for (final (first, last, pack) in _scripts) {
        if (rune >= first && rune <= last) {
          counts[pack] = (counts[pack] ?? 0) + 1;
        }
      }
    }
  }
  if (letters < 40) return null;
  for (final MapEntry(key: pack, value: count) in counts.entries) {
    if (count * 2 > letters) return pack;
  }
  if (cyrillic * 2 > letters) {
    final lower = text.toLowerCase();
    for (final (marks, pack) in _cyrillicMarks) {
      if (marks.split('').any((mark) => mark.allMatches(lower).length >= 2)) {
        return pack;
      }
    }
    return null;
  }
  return latin * 10 >= letters * 9 ? _packByWords(text) : null;
}

/// Frequent words of the languages [guessLyricsLanguage] does not know, by
/// their pack.
final _words = {
  for (final MapEntry(:key, :value) in const {
    'tr-az':
        'bir ve bu ben sen seni beni gibi için çok ama kadar her aşk değil '
        'yok var bana sana mən sən və üçün',
    'vi':
        'anh em không là và một những người trong đã có yêu tình cho với '
        'như còn khi nhau',
    'pl-cs-sk':
        'nie się jest mnie jak już ty wszystko tylko gdy jsem jsi když mě tě '
        'jen som keď ťa byť ako není být',
    'nl-sv-no-da-is-af':
        'jag och är inte dig mig när bara som jeg ikke deg meg når ek jy nie '
        'ég ekki þú ik niet jij mijn een het',
    'hu-fi-et':
        'nem és hogy egy csak van minden már még vagy minä sinä on ei niin '
        'kun mä sä oon sun mun mu su ma sa ning kui',
    'ro-sq': 'și nu să în mă pe sunt ești doar când fără dhe një nuk të më për',
    'bg-sr-hr-bs-sl-mk':
        'sam si nije kad samo sve još bez kao što nisam nema ću ni jaz sem '
        'kaj nič',
    'lt-lv': 'ir aš tu kad mano tave kaip es man tevi nav kas viss tik',
    'uz': 'sen men bilan bir seni meni uchun yoʻq kerak',
    'ku': 'ez tu li bi min te ji dil û',
  }.entries)
    key: value.split(' ').toSet(),
};

String? _packByWords(String text) {
  final (words, known) = lyricsCommonWords(text);
  if (words.length < 20) return null;
  // Lyrics that mix two languages of one pack still belong to it.
  final hits = <String, int>{};
  for (final MapEntry(key: language, value: count) in known.entries) {
    final pack = wordTimingPackFor(language)?.id;
    if (pack != null) hits[pack] = (hits[pack] ?? 0) + count;
  }
  for (final MapEntry(key: pack, value: common) in _words.entries) {
    final count = words.where(common.contains).length;
    if (count > (hits[pack] ?? 0)) hits[pack] = count;
  }
  final ranked = hits.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  if (ranked.isEmpty) return null;
  final best = ranked.first;
  final second = ranked.length > 1 ? ranked[1].value : 0;
  return best.value >= 6 &&
          best.value >= words.length * 0.1 &&
          best.value >= second * 1.6
      ? best.key
      : null;
}
