part of 'lyrics_ai_client.dart';

/// System prompt for one translation request. [title] and [artist] name
/// the song, when known, so the model reads its lines in context.
/// [instruction] is the user's optional extra guidance. With [romanize],
/// each non-Latin line gets a reading. [romanizationIds] limits this to the
/// listed IDs, with an empty set disabling pronunciation.
String lyricsTranslationSystemPrompt({
  required String languageName,
  required String languageCode,
  String title = '',
  String artist = '',
  String instruction = '',
  bool romanize = false,
  Set<int>? romanizationIds,
  bool wordSync = false,
}) {
  final requestReadings = romanizationIds?.isNotEmpty ?? romanize;
  final song = title.trim();
  final by = artist.trim();
  final extra = instruction.trim();
  return [
    'You translate the lyrics of a song into $languageName ($languageCode) '
        'for a listener who reads them while the song plays.',
    if (song.isNotEmpty) 'The song is "$song"${by.isEmpty ? '' : ' by $by'}.',
    'The user message is a JSON array of objects with "id" and "text": the '
        'distinct lines of the song in the order they are first sung, so a '
        'repeated chorus appears once.',
    'Read all the lines before translating. Lyrics are poetry: a sentence '
        'often runs across several lines, and slang, idioms and metaphors '
        'carry meaning that a literal reading loses. Translate each line in '
        'the context of the whole song, keeping its meaning, mood, imagery '
        'and register, in natural phrasing a native speaker would use, never '
        'word for word.',
    'Keep each translation concise enough to read while the line is sung. '
        'Keep names, places and titles as they are, and vocal sounds such as '
        '"oh", "yeah" or "la la" too. Return a line unchanged when it is '
        'already in the target language.',
    if (requestReadings) ...[
      'Do not merge, split, reorder or skip lines, and do not add notes, '
          'quotes or explanations.',
      if (romanizationIds != null)
        'Include "romanization" only for input IDs ${jsonEncode(romanizationIds.toList())}. '
            'Omit both pronunciation fields for every other ID. Translate every input ID.'
      else
        'Include romanization for each line written in a non-Latin script.',
      'Romanization is how the original line is sung, '
          'written in the Latin alphabet with the usual system for its '
          'language, such as Hepburn romaji for Japanese, Revised '
          'Romanization for Korean, Hanyu Pinyin with tone marks for '
          'Chinese, and the common transliteration for Arabic, Cyrillic, '
          'Thai or Indic scripts. Romanize the original words, never the '
          'translation, and leave it out for lines already in the Latin '
          'alphabet.',
      'Reply with only a JSON object of the form '
          '{"lines":[{"id":<the same id>,"text":"<translation>",'
          '"romanization":"<romanization>"}]} with every id exactly once.',
    ] else ...[
      'Do not merge, split, reorder or skip lines, and do not add notes, '
          'quotes, romanization or explanations.',
      'Reply with only a JSON object of the form '
          '{"lines":[{"id":<the same id>,"text":"<translation>"}]} with every '
          'id exactly once.',
    ],
    if (wordSync)
      'For inputs with a "words" array, also add "alignment": an array of '
          'compact [sourceIndex,"word or short phrase"] pairs, such as '
          '[[0,"Hello "],[1,"world"]]. Do not repeat object keys per chunk. '
          'The text parts must join exactly to the translated "text", including '
          'spaces and punctuation. sourceIndex is a zero-based index into '
          'the original "words" array. Keep chunks in translation reading '
          'order and source indices nondecreasing. Map phrases to the '
          'nearest meaningful source word without changing natural phrasing. '
          'Use meaningful words or short phrases, never individual characters '
          'or syllables. Several chunks may refer to one source unit. Never invent '
          'timestamps. Omit alignment when the input has no "words".',
    if (wordSync && requestReadings)
      'For each romanization with input "words", also add '
          '"romanizationAlignment" using the same chunk format. Its chunks '
          'must join exactly to "romanization", including spaces. Map the '
          'pronunciation of the original words to their source indices, '
          'never to the translated words. Keep indices nondecreasing and '
          'omit this alignment when romanization or input words are absent.',
    if (extra.isNotEmpty) 'Additional preference from the listener: $extra',
  ].join('\n');
}
