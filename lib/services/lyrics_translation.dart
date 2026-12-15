import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:mornye/services/lyrics_ai_client.dart';
import 'package:mornye/services/lyrics_translation_alignment.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/lyric_supplement_tags.dart';
import 'package:mornye/utils/lyrics_draft.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:path_provider/path_provider.dart';

final _log = AppLogger('LyricsTranslation');

final _wordTimeTag = RegExp(r'<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>');
final _lineTimeTag = RegExp(r'\[\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?\]');
final _hasWord = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _instrumental = RegExp(
  r'^[(\[]?\s*(instrumental|music|intro|outro|interlude|solo)\s*[)\]]?$',
  caseSensitive: false,
);

/// The text of a lyric line as sent for translation: timing tags removed
/// and whitespace collapsed. Empty for lines with nothing to translate.
String translatableLyricText(String text) {
  final clean = text
      .replaceAll(_wordTimeTag, '')
      .replaceAll(_lineTimeTag, '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (!_hasWord.hasMatch(clean) || _instrumental.hasMatch(clean)) return '';
  return clean;
}

/// The distinct lines of a song to translate, in first-sung order, and
/// which of them each lyric line shows. A repeated chorus is sent once.
class LyricsTranslationSource {
  LyricsTranslationSource._(
    this.texts,
    this.lineSegments,
    this.hash,
    this.words,
  );

  factory LyricsTranslationSource.of(ParsedLyrics lyrics) {
    final texts = <String>[];
    final index = <String, int>{};
    final lineSegments = <int?>[];
    final words = <List<String>>[];
    for (final line in lyricsWithPlainLines(lyrics).lines) {
      final text = translatableLyricText(line.text);
      if (text.isEmpty) {
        lineSegments.add(null);
        continue;
      }
      final segment = index.putIfAbsent(text, () {
        texts.add(text);
        words.add(const []);
        return texts.length - 1;
      });
      lineSegments.add(segment);
      if (line.hasWordTiming) words[segment] = lyricsTranslationUnits(text);
    }
    final hash = sha256.convert(utf8.encode(texts.join('\n'))).toString();
    return LyricsTranslationSource._(
      List.unmodifiable(texts),
      List.unmodifiable(lineSegments),
      hash,
      List.unmodifiable(words),
    );
  }

  static final _memo = Expando<LyricsTranslationSource>();

  /// Shared per [ParsedLyrics] instance, so rebuilding a view is cheap.
  static LyricsTranslationSource cached(ParsedLyrics lyrics) =>
      _memo[lyrics] ??= LyricsTranslationSource.of(lyrics);

  /// Normalized distinct texts; their index is the id sent to the model.
  final List<String> texts;

  /// For each lyric line, its index in [texts], or null.
  final List<int?> lineSegments;

  /// Hash of [texts], identifying these lyrics regardless of timing.
  final String hash;
  final List<List<String>> words;

  bool get wordSynced => words.any((line) => line.isNotEmpty);

  bool get isEmpty => texts.isEmpty;
}

/// The persistent cache key of one translation: the source text, target
/// language, provider and model. A custom server's address is part of its
/// provider identity.
String lyricsTranslationCacheKey({
  required String sourceHash,
  required String language,
  required LyricsAiConfig config,
}) {
  final provider = config.provider == LyricsAiProvider.custom
      ? 'custom:${normalizeLyricsAiBaseUrl(config.baseUrl)}'
      : config.provider.id;
  return sha256
      .convert(
        utf8.encode('v1\n$sourceHash\n$language\n$provider\n${config.model}'),
      )
      .toString();
}

/// Whether any line already carries a provider translation.
bool lyricsHaveTranslation(ParsedLyrics lyrics) =>
    lyrics.lines.any((line) => line.translation?.trim().isNotEmpty == true);

final _nonLatinLetter = RegExp(r'(?!\p{Script=Latin})\p{L}', unicode: true);

/// Whether [text] has letters outside the Latin alphabet, so reading it
/// along needs a romanization.
bool lyricNeedsRomanization(String text) => _nonLatinLetter.hasMatch(text);

/// Whether a line written outside the Latin alphabet has no provider
/// romanization, so a translation asks the model for one.
bool lyricsNeedRomanization(ParsedLyrics lyrics) => lyrics.lines.any(
  (line) =>
      line.romanization?.trim().isNotEmpty != true &&
      lyricNeedsRomanization(translatableLyricText(line.text)),
);

final _notWord = RegExp(r'[^\p{L}\p{N}]', unicode: true);

/// Whether [translation] only repeats [text], as the model does for a line
/// already in the target language. Case and punctuation do not count.
bool lyricsTranslationRepeats(String text, String translation) =>
    text.toLowerCase().replaceAll(_notWord, '') ==
    translation.toLowerCase().replaceAll(_notWord, '');

/// Whether [translations] repeat every line of [source] they cover, so
/// the lyrics were already in the target language.
bool lyricsTranslationUnchanged(
  LyricsTranslationSource source,
  List<String?> translations,
) {
  var covered = 0;
  for (var i = 0; i < translations.length && i < source.texts.length; i++) {
    final translation = translations[i];
    if (translation == null || translation.isEmpty) continue;
    if (!lyricsTranslationRepeats(source.texts[i], translation)) return false;
    covered++;
  }
  return covered > 0;
}

/// Shows [translations] (indexed like [LyricsTranslationSource.texts]) as
/// the lines' translations. An AI translation exists only because the user
/// asked for it, or because the lyrics had none, so it replaces a provider
/// translation on the lines it covers; other lines keep theirs.
/// [romanizations] fill in only lines outside the Latin alphabet that have
/// no provider romanization, which may be timed word by word.
ParsedLyrics applyLyricsTranslation(
  ParsedLyrics lyrics,
  LyricsTranslationSource source,
  List<String?> translations, {
  List<String?> romanizations = const [],
  List<List<LyricsTranslationChunk>> alignments = const [],
  List<List<LyricsTranslationChunk>> romanizationAlignments = const [],
}) {
  String? at(List<String?> values, int? segment) =>
      segment != null && segment < values.length ? values[segment] : null;
  final base = lyricsWithPlainLines(lyrics);
  var changed = false;
  final lines = <LyricLine>[];
  for (var i = 0; i < base.lines.length; i++) {
    final line = base.lines[i];
    final segment = i < source.lineSegments.length
        ? source.lineSegments[i]
        : null;
    var translation = at(translations, segment);
    if (translation == null ||
        translation.isEmpty ||
        lyricsTranslationRepeats(source.texts[segment!], translation)) {
      translation = null;
    }
    var romanization = at(romanizations, segment);
    if (romanization == null ||
        romanization.isEmpty ||
        line.romanization?.trim().isNotEmpty == true ||
        !lyricNeedsRomanization(source.texts[segment!]) ||
        lyricsTranslationRepeats(source.texts[segment], romanization)) {
      romanization = null;
    }
    if (translation == null && romanization == null) {
      lines.add(line);
      continue;
    }
    List<LyricWord>? timedSupplement(
      String? text,
      List<List<LyricsTranslationChunk>> mappings,
    ) {
      if (text == null ||
          segment == null ||
          segment >= mappings.length ||
          mappings[segment].isEmpty) {
        return null;
      }
      return timedLyricsTranslation(
        line,
        source.words[segment],
        mappings[segment],
        nextLine: base.lines
            .skip(i + 1)
            .where((next) => next.time > line.time)
            .firstOrNull
            ?.time,
      );
    }

    changed = true;
    lines.add(
      line.withTranslation(
        translation ?? line.translation,
        romanization: romanization,
        romanizationWords: timedSupplement(
          romanization,
          romanizationAlignments,
        ),
        translationWords: timedSupplement(translation, alignments),
      ),
    );
  }
  if (!changed) return lyrics;
  return ParsedLyrics(
    synced: base.synced,
    wordSynced: base.wordSynced,
    lines: lines,
    plainText: base.plainText,
    writers: base.writers,
    provider: base.provider,
  );
}

final _plainLines = Expando<ParsedLyrics>();

/// Lyrics without timing as one line per row of their text, so they carry
/// translations and pronunciations the way synced lines do. Synced lyrics,
/// and plain lyrics that already have lines, are returned as they are.
ParsedLyrics lyricsWithPlainLines(ParsedLyrics lyrics) {
  if (lyrics.synced || lyrics.lines.isNotEmpty) return lyrics;
  return _plainLines[lyrics] ??= ParsedLyrics(
    synced: false,
    wordSynced: false,
    lines: List.unmodifiable([
      for (final row in lyrics.plainText.split('\n'))
        if (row.trim().isNotEmpty)
          LyricLine(time: Duration.zero, text: row.trim()),
    ]),
    plainText: lyrics.plainText,
    writers: lyrics.writers,
    provider: lyrics.provider,
  );
}

String _supplementText(String? value) => value?.trim() ?? '';

/// Whether [shown] gives a lyric line a translation or pronunciation, or
/// word timing for one, that [original], the lyrics as they are saved, does
/// not have. [shown] is [original] as the player displays it, line for line.
bool lyricsTranslationUnsaved(ParsedLyrics original, ParsedLyrics shown) {
  if (identical(original, shown)) return false;
  final saved = lyricsWithPlainLines(original).lines;
  for (var i = 0; i < saved.length && i < shown.lines.length; i++) {
    final line = shown.lines[i];
    final stored = saved[i];
    if (line.isBackground) continue;
    for (final (value, words, storedValue, storedWords) in [
      (
        line.translation,
        line.translationWords,
        stored.translation,
        stored.translationWords,
      ),
      (
        line.romanization,
        line.romanizationWords,
        stored.romanization,
        stored.romanizationWords,
      ),
    ]) {
      final text = _supplementText(value);
      if (text.isEmpty) continue;
      if (text != _supplementText(storedValue)) return true;
      final timing = _timedSupplement(text, words);
      if (timing.isNotEmpty && timing != _timedSupplement(text, storedWords)) {
        return true;
      }
    }
  }
  return false;
}

/// The `-words` value for [words] timing [text], or empty when they do not
/// spell it: both lyrics parsers drop such timing.
String _timedSupplement(String text, List<LyricWord> words) =>
    text.isEmpty || words.map((word) => word.text).join() != text
    ? ''
    : encodeLyricWordsTag(words);

/// The supplement tags a lyric line written as LRC carries for [line]'s
/// translation and pronunciation, with their word timing, as
/// (kind, payload) in the order they are written.
List<(String, String)> lyricLineSupplements(LyricLine line) {
  final romanization = _supplementText(line.romanization);
  final romanizationWords = _timedSupplement(
    romanization,
    line.romanizationWords,
  );
  final translation = _supplementText(line.translation);
  final translationWords = _timedSupplement(translation, line.translationWords);
  return [
    if (romanizationWords.isNotEmpty) ('romaji-words', romanizationWords),
    if (romanization.isNotEmpty) ('romaji', encodeLyricTextTag(romanization)),
    if (translationWords.isNotEmpty) ('translation-words', translationWords),
    if (translation.isNotEmpty)
      ('translation', encodeLyricTextTag(translation)),
  ];
}

/// [raw] LRC with each timed line carrying the translation and
/// pronunciation [shown] gives it, as the `[x-translated:<ms>:...]` and
/// `[x-romanized:<ms>:...]` tags both lyrics parsers read back, with their
/// `-words` timing, so they stay with the song's file alongside its own
/// lyrics. Other lines, tags and supplements stay as they are. Null when
/// [raw] is not synced LRC or already holds these.
///
/// With [clearMissingTranslations], a timed line whose translation [shown]
/// no longer carries loses its old tag too, instead of keeping it: the
/// translation editor uses this when the user cleared a line. Without it,
/// a shown line that simply does not mention a translation leaves the
/// saved one alone.
String? lyricsWithTranslations(
  String raw,
  ParsedLyrics shown, {
  bool clearMissingTranslations = false,
}) {
  if (!LyricsDraft.canEdit(raw)) return null;
  final draft = LyricsDraft.parse(raw);
  if (!draft.synced) return null;
  // Lines whose translation the user cleared: the shown line carries no
  // supplement, so it must still reach [withTranslation] for its old tag
  // to be removed, instead of being kept as if nothing changed.
  final draftTranslationKeys = clearMissingTranslations
      ? <(int, String)>{
          for (final line in draft.lines)
            if (line.time != null &&
                line.supplements.any((tag) => tag.$1 == 'translation'))
              (line.time!.inMilliseconds, translatableLyricText(line.text)),
        }
      : const <(int, String)>{};
  final byTime = <int, Map<String, LyricLine>>{};
  for (final line in shown.lines) {
    final text = translatableLyricText(line.text);
    if (line.isBackground || text.isEmpty) continue;
    if (lyricLineSupplements(line).isEmpty &&
        !draftTranslationKeys.contains((line.time.inMilliseconds, text))) {
      continue;
    }
    (byTime[line.time.inMilliseconds] ??= {}).putIfAbsent(text, () => line);
  }
  if (byTime.isEmpty) return null;

  LyricLine? shownLineOf(LyricsDraftLine line) {
    final time = line.time;
    final text = translatableLyricText(line.text);
    if (time == null || text.isEmpty) return null;
    // Older files mix centisecond lines with millisecond keys; the parsers
    // match within 10ms.
    final ms = time.inMilliseconds;
    for (var delta = 0; delta <= 10; delta++) {
      final match = byTime[ms - delta]?[text] ?? byTime[ms + delta]?[text];
      if (match != null) return match;
    }
    return null;
  }

  LyricsDraftLine withTranslation(LyricsDraftLine line) {
    final shownLine = shownLineOf(line);
    if (shownLine == null) return line;
    final tags = {
      for (final (kind, payload) in lyricLineSupplements(shownLine))
        kind: payload,
    };
    // Text written anew drops word timing kept for the old text.
    for (final kind in const ['romaji', 'translation']) {
      if (!tags.containsKey(kind) || tags.containsKey('$kind-words')) continue;
      final old = line.supplements.where((tag) => tag.$1 == kind);
      if (old.isEmpty || old.first.$2 != tags[kind]) tags['$kind-words'] = '';
    }
    // The parsers keep a line's first tag of a kind, so a new one takes the
    // old one's place and any later copy goes. With
    // [clearMissingTranslations], a translation the shown lyrics no longer
    // carry is cleared the same way: its old tag and its word timing go,
    // instead of surviving as if nothing changed.
    final supplements = <(String, String)>[];
    final placed = <String>{};
    for (final supplement in line.supplements) {
      final kind = supplement.$1;
      if (clearMissingTranslations &&
          const {'translation', 'translation-words'}.contains(kind) &&
          !tags.containsKey(kind)) {
        continue;
      }
      if (!tags.containsKey(kind)) {
        supplements.add(supplement);
      } else if (placed.add(kind) && tags[kind]!.isNotEmpty) {
        supplements.add((kind, tags[kind]!));
      }
    }
    for (final MapEntry(:key, :value) in tags.entries) {
      if (placed.add(key) && value.isNotEmpty) supplements.add((key, value));
    }
    return LyricsDraftLine(
      time: line.time,
      text: line.text,
      voice: line.voice,
      content: line.content,
      contentTime: line.contentTime,
      supplements: supplements,
      background: line.background,
    );
  }

  final updated = LyricsDraft(
    header: draft.header,
    lines: [for (final line in draft.lines) withTranslation(line)],
    footer: draft.footer,
  ).toLrc();
  return updated == draft.toLrc() ? null : updated;
}

/// Splits [items] into requests of at most [maxItems] lines and [maxChars]
/// characters of text, keeping their order. Timed units also have a budget:
/// character limits alone underestimate two sets of generated alignment.
List<List<LyricsAiItem>> batchLyricsItems(
  List<LyricsAiItem> items, {
  int maxItems = 60,
  int maxChars = 5000,
  int maxAlignmentUnits = 240,
}) {
  final batches = <List<LyricsAiItem>>[];
  var current = <LyricsAiItem>[];
  var chars = 0;
  var units = 0;
  for (final item in items) {
    final size =
        item.text.length +
        item.words.fold<int>(0, (total, word) => total + word.length + 4);
    if (current.isNotEmpty &&
        (current.length >= maxItems ||
            chars + size > maxChars ||
            units + item.words.length > maxAlignmentUnits)) {
      batches.add(current);
      current = [];
      chars = 0;
      units = 0;
    }
    current.add(item);
    chars += size;
    units += item.words.length;
  }
  if (current.isNotEmpty) batches.add(current);
  return batches;
}

/// Thrown when a translation was cancelled; never shown to the user.
class LyricsTranslationCancelled implements Exception {
  const LyricsTranslationCancelled();
}

/// Lets the owner of a job stop it. Closing the HTTP client aborts the
/// request in flight.
class LyricsTranslationCancelToken {
  bool _cancelled = false;
  final _listeners = <void Function()>[];
  final _done = Completer<void>();

  bool get isCancelled => _cancelled;

  /// [future], or a [LyricsTranslationCancelled] as soon as this is
  /// cancelled, even if the request itself never returns.
  Future<T> race<T>(Future<T> future) {
    future.ignore();
    return Future.any([
      future,
      _done.future.then<T>((_) => throw const LyricsTranslationCancelled()),
    ]);
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _done.complete();
    for (final listener in List.of(_listeners)) {
      listener();
    }
    _listeners.clear();
  }

  void onCancel(void Function() listener) {
    if (_cancelled) {
      listener();
    } else {
      _listeners.add(listener);
    }
  }

  void throwIfCancelled() {
    if (_cancelled) throw const LyricsTranslationCancelled();
  }
}

/// A translation the user wrote or edited by hand, as a cache result: one
/// entry per distinct source text, in [source] order. A line the user
/// cleared stays null, so it shows no translation instead of the old one.
/// Word timing is kept only for lines whose text was left alone; an edited
/// line loses it, as [LyricLine.withTranslation] does, and is shown line by
/// line instead. Romanization is untouched by a translation edit.
LyricsTranslationResult manualLyricsTranslationResult({
  required LyricsTranslationSource source,
  required ParsedLyrics edited,
  LyricsTranslationResult? previous,
}) {
  String? at(List<String?> values, int index) =>
      index < values.length ? values[index] : null;
  List<LyricsTranslationChunk> chunksAt(
    List<List<LyricsTranslationChunk>> values,
    int index,
  ) => index < values.length ? values[index] : const [];
  final lines = lyricsWithPlainLines(edited).lines;
  final translations = List<String?>.filled(source.texts.length, null);
  final romanizations = List<String?>.filled(source.texts.length, null);
  final alignments = List<List<LyricsTranslationChunk>>.generate(
    source.texts.length,
    (_) => const <LyricsTranslationChunk>[],
  );
  final romanizationAlignments = List<List<LyricsTranslationChunk>>.generate(
    source.texts.length,
    (_) => const <LyricsTranslationChunk>[],
  );
  for (var i = 0; i < lines.length && i < source.lineSegments.length; i++) {
    final segment = source.lineSegments[i];
    if (segment == null) continue;
    final line = lines[i];
    final translation = line.translation?.trim();
    // Repeated lines share one segment; the first non-empty edit wins.
    if (translations[segment] == null && translation?.isNotEmpty == true) {
      translations[segment] = translation;
    }
    if (romanizations[segment] == null &&
        line.romanization?.trim().isNotEmpty == true) {
      romanizations[segment] = line.romanization!.trim();
    }
    if (previous != null) {
      if (alignments[segment].isEmpty &&
          translations[segment] != null &&
          translations[segment] == at(previous.translations, segment)) {
        alignments[segment] = chunksAt(previous.alignments, segment);
      }
      if (romanizationAlignments[segment].isEmpty &&
          romanizations[segment] == at(previous.romanizations, segment)) {
        romanizationAlignments[segment] = chunksAt(
          previous.romanizationAlignments,
          segment,
        );
      }
    }
  }
  for (var i = 0; i < romanizations.length; i++) {
    final previousRomanization = at(previous?.romanizations ?? const [], i);
    romanizations[i] ??= previousRomanization;
    if (romanizationAlignments[i].isEmpty &&
        previous != null &&
        romanizations[i] == previousRomanization) {
      romanizationAlignments[i] = chunksAt(previous.romanizationAlignments, i);
    }
  }
  return LyricsTranslationResult(
    translations,
    romanizations: romanizations.any((value) => value != null)
        ? romanizations
        : const [],
    alignments: alignments.any((line) => line.isNotEmpty)
        ? alignments
        : const [],
    romanizationAlignments:
        romanizationAlignments.any((line) => line.isNotEmpty)
        ? romanizationAlignments
        : const [],
  );
}

/// The outcome of a translation: one entry per source text, null where the
/// model returned nothing usable.
class LyricsTranslationResult {
  const LyricsTranslationResult(
    this.translations, {
    this.romanizations = const [],
    this.alignments = const [],
    this.romanizationAlignments = const [],
  });

  final List<String?> translations;

  /// Indexed like [translations]; empty when none was asked for.
  final List<String?> romanizations;
  final List<List<LyricsTranslationChunk>> alignments;
  final List<List<LyricsTranslationChunk>> romanizationAlignments;

  bool get wordSynced => alignments.any((line) => line.isNotEmpty);
  bool get romanizationWordSynced =>
      romanizationAlignments.any((line) => line.isNotEmpty);

  int get missing => translations.where((value) => value == null).length;

  bool get romanized => romanizations.any((value) => value != null);

  /// Upgrading a line-only translation still reuses existing pronunciations.
  LyricsTranslationResult forWordSync(bool wordSync) {
    if (!wordSync || wordSynced) return this;
    return LyricsTranslationResult(
      List<String?>.filled(translations.length, null),
      romanizations: romanizations,
      romanizationAlignments: romanizationAlignments,
    );
  }
}

/// Sends a song's lines in bounded batches. A malformed batch is retried
/// once, then split; a truncated one is split straight away. Lines a batch
/// still cannot return stay untranslated instead of failing the song.
/// Requests can overlap; valid cached lines and successful reply ids
/// are kept while only omitted lines are retried.
class LyricsTranslator {
  LyricsTranslator(
    this._client, {
    this.maxItems = 60,
    this.maxChars = 5000,
    this.maxAlignmentUnits = 240,
    this.maxConcurrentRequests = 2,
  }) : assert(maxConcurrentRequests > 0);

  final LyricsAiClient _client;
  final int maxItems;
  final int maxChars;
  final int maxAlignmentUnits;
  final int maxConcurrentRequests;

  Future<LyricsTranslationResult> translate(
    List<String> texts, {
    required String systemPrompt,
    List<List<String>> sourceWords = const [],
    LyricsTranslationResult? initialResult,
    Set<int>? romanizationIds,
    LyricsTranslationCancelToken? cancel,
    void Function(int done, int total)? onProgress,
  }) async {
    if (texts.isEmpty) {
      throw const LyricsAiException(LyricsAiErrorKind.noLyrics);
    }
    cancel?.throwIfCancelled();
    List<T> seed<T>(List<T>? values, T empty) => [
      for (var i = 0; i < texts.length; i++)
        if (values != null && i < values.length) values[i] else empty,
    ];
    final translations = seed<String?>(initialResult?.translations, null);
    for (var i = 0; i < translations.length; i++) {
      if (translations[i]?.trim().isEmpty == true) translations[i] = null;
    }
    final romanizations = seed<String?>(initialResult?.romanizations, null);
    final alignments = seed<List<LyricsTranslationChunk>>(
      initialResult?.alignments,
      const [],
    );
    final romanizationAlignments = seed<List<LyricsTranslationChunk>>(
      initialResult?.romanizationAlignments,
      const [],
    );
    final items = [
      for (var i = 0; i < texts.length; i++)
        LyricsAiItem(
          i,
          texts[i],
          words: i < sourceWords.length ? sourceWords[i] : const [],
        ),
    ];
    final settled = <int>{
      for (var i = 0; i < translations.length; i++)
        if (translations[i]?.trim().isNotEmpty == true &&
            romanizationIds?.contains(i) != true)
          i,
    };
    var reported = -1;
    var stopped = false;
    LyricsAiException? softError;
    void reportProgress() {
      if (stopped || reported == settled.length) return;
      reported = settled.length;
      onProgress?.call(reported, texts.length);
    }

    reportProgress();
    // Smaller output batches still need the whole song's meaning. Bound the
    // extra input for unusually large transcripts, which retain batch context.
    final sourceContext =
        texts.fold<int>(0, (size, line) => size + line.length) <= 12000
        ? texts
        : const <String>[];

    Future<void> run(
      List<LyricsAiItem> batch, {
      bool retried = false,
      bool repairingMissing = false,
    }) async {
      cancel?.throwIfCancelled();
      if (stopped) throw const LyricsTranslationCancelled();
      final clock = Stopwatch()..start();
      try {
        final request = _client.translate(
          batch,
          systemPrompt: systemPrompt,
          context: batch.length < texts.length ? sourceContext : const [],
        );
        final result = await (cancel?.race(request) ?? request);
        cancel?.throwIfCancelled();
        if (stopped) throw const LyricsTranslationCancelled();
        result.forEach((id, line) {
          // A pronunciation-only retry must not replace a cached translation.
          if (translations[id] == null) {
            translations[id] = line.text;
            if (items[id].words.isNotEmpty &&
                line.alignment.every(
                  (chunk) => chunk.source < items[id].words.length,
                )) {
              alignments[id] = line.alignment;
            }
          }
          // Providers sometimes return readings for every line despite the
          // prompt. Keep unsolicited text and alignment out of the cache.
          if (romanizationIds != null && !romanizationIds.contains(id)) return;
          if (line.romanization == null) return;
          romanizations[id] = line.romanization;
          romanizationAlignments[id] = const [];
          if (items[id].words.isNotEmpty &&
              line.romanizationAlignment.every(
                (chunk) => chunk.source < items[id].words.length,
              )) {
            romanizationAlignments[id] = line.romanizationAlignment;
          }
        });
        settled.addAll(result.keys);
        reportProgress();
        _log.d(
          'Translated ${result.length}/${batch.length} lines in ${clock.elapsedMilliseconds} ms',
        );
        final missing = [
          for (final item in batch)
            if (!result.containsKey(item.id)) item,
        ];
        if (missing.isNotEmpty && !repairingMissing) {
          _log.d('Retrying ${missing.length} omitted lines');
          await run(missing, repairingMissing: true);
        } else {
          settled.addAll(missing.map((item) => item.id));
          reportProgress();
        }
      } on LyricsAiException catch (error) {
        cancel?.throwIfCancelled();
        if (stopped) throw const LyricsTranslationCancelled();
        if (error.fatal) rethrow;
        softError = error;
        _log.d(
          'Translation batch: ${error.kind.name} after ${clock.elapsedMilliseconds} ms (${batch.length} lines)',
        );
        final retry = error.kind == LyricsAiErrorKind.badResponse && !retried;
        if (retry) {
          return run(batch, retried: true, repairingMissing: repairingMissing);
        }
        if (error.kind != LyricsAiErrorKind.refused && batch.length > 1) {
          final half = batch.length ~/ 2;
          await run(batch.sublist(0, half), repairingMissing: repairingMissing);
          await run(batch.sublist(half), repairingMissing: repairingMissing);
          return;
        }
        if (error.kind != LyricsAiErrorKind.refused &&
            batch.single.words.isNotEmpty) {
          // A single oversized alignment cannot split any further. Keep its
          // readable translation and original line timing as the fallback.
          final item = batch.single;
          _log.d('Retrying one line without word alignment');
          await run([
            LyricsAiItem(item.id, item.text),
          ], repairingMissing: repairingMissing);
          return;
        }
        _log.w('Leaving ${batch.length} lines untranslated: $error');
        settled.addAll(batch.map((item) => item.id));
        reportProgress();
      }
    }

    final batches = batchLyricsItems(
      [
        for (final item in items)
          if (!settled.contains(item.id)) item,
      ],
      maxItems: maxItems,
      maxChars: maxChars,
      maxAlignmentUnits: maxAlignmentUnits,
    );
    final workers = maxConcurrentRequests;
    _log.d(
      'Translating ${texts.length - settled.length} lines in ${batches.length} batches (up to $workers requests)',
    );
    var next = 0;
    Future<void> work() async {
      try {
        while (!stopped && next < batches.length) {
          cancel?.throwIfCancelled();
          await run(batches[next++]);
        }
      } on Object {
        stopped = true;
        rethrow;
      }
    }

    await Future.wait([
      for (var i = 0; i < workers && i < batches.length; i++) work(),
    ], eagerError: true);
    if (translations.every((value) => value == null)) {
      throw softError ?? const LyricsAiException(LyricsAiErrorKind.badResponse);
    }
    return LyricsTranslationResult(
      translations,
      romanizations: romanizations.any((value) => value != null)
          ? romanizations
          : const [],
      alignments: alignments.any((line) => line.isNotEmpty)
          ? alignments
          : const [],
      romanizationAlignments:
          romanizationAlignments.any((line) => line.isNotEmpty)
          ? romanizationAlignments
          : const [],
    );
  }
}

/// Translations kept apart from the lyrics themselves, in one JSON file in
/// the app support directory. The least recently used entries go first
/// once [maxEntries] is reached.
class LyricsTranslationCache {
  LyricsTranslationCache({
    Future<Directory> Function()? directory,
    this.maxEntries = 500,
  }) : _directory = directory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directory;
  final int maxEntries;
  Map<String, _CacheEntry>? _entries;
  Future<Map<String, _CacheEntry>>? _loading;
  Future<void> _writes = Future.value();

  static const _fileName = 'lyrics_translations.json';
  static const _isolateDecodeThresholdBytes = 64 * 1024;
  static const _isolateEncodeThresholdEntries = 16;

  Future<File> get _file async =>
      File('${(await _directory()).path}/$_fileName');

  // Static, so the closure sent to the other isolate holds its argument
  // alone. One made in a method drags the cache and its futures along.
  static Future<Object?> _decodeElsewhere(String raw) =>
      Isolate.run(() => jsonDecode(raw));

  static Future<String> _encodeElsewhere(Map<String, Object?> payload) =>
      Isolate.run(() => jsonEncode(payload));

  Future<Map<String, _CacheEntry>> _load() {
    if (_entries != null) return Future.value(_entries);
    return _loading ??= () async {
      final entries = <String, _CacheEntry>{};
      try {
        final file = await _file;
        if (await file.exists()) {
          final raw = await file.readAsString();
          final json = raw.length >= _isolateDecodeThresholdBytes
              ? await _decodeElsewhere(raw)
              : jsonDecode(raw);
          final stored = json is Map ? json['entries'] : null;
          if (stored is Map) {
            stored.forEach((key, value) {
              final entry = _CacheEntry.fromJson(value);
              if (key is String && entry != null) entries[key] = entry;
            });
          }
        }
      } catch (error) {
        _log.w('Ignoring unreadable translation cache: $error');
      }
      return _entries = entries;
    }();
  }

  Future<LyricsTranslationResult?> read(String key) async {
    final entry = (await _load())[key];
    if (entry == null) return null;
    entry.usedAt = DateTime.now().millisecondsSinceEpoch;
    return entry.result;
  }

  Future<void> write(String key, LyricsTranslationResult result) async {
    final entries = await _load();
    entries[key] = _CacheEntry(
      LyricsTranslationResult(
        List.unmodifiable(result.translations),
        romanizations: List.unmodifiable(result.romanizations),
        alignments: List.unmodifiable([
          for (final line in result.alignments)
            List<LyricsTranslationChunk>.unmodifiable(line),
        ]),
        romanizationAlignments: List.unmodifiable([
          for (final line in result.romanizationAlignments)
            List<LyricsTranslationChunk>.unmodifiable(line),
        ]),
      ),
      DateTime.now().millisecondsSinceEpoch,
    );
    if (entries.length > maxEntries) {
      final oldest = entries.entries.toList()
        ..sort((a, b) => a.value.usedAt.compareTo(b.value.usedAt));
      for (final entry in oldest.take(entries.length - maxEntries)) {
        entries.remove(entry.key);
      }
    }
    await _persist();
  }

  Future<int> count() async => (await _load()).length;

  Future<void> clear() async {
    (await _load()).clear();
    await _persist();
  }

  Future<void> _persist() {
    final payload = <String, Object?>{
      'version': 1,
      'entries': {
        for (final entry in _entries!.entries) entry.key: entry.value.toJson(),
      },
    };
    final offload = _entries!.length >= _isolateEncodeThresholdEntries;
    return _writes = _writes.then((_) async {
      try {
        final snapshot = offload
            ? await _encodeElsewhere(payload)
            : jsonEncode(payload);
        final file = await _file;
        await file.parent.create(recursive: true);
        final temp = File('${file.path}.tmp');
        await temp.writeAsString(snapshot, flush: true);
        await temp.rename(file.path);
      } catch (error) {
        _log.w('Could not save translation cache: $error');
      }
    });
  }
}

class _CacheEntry {
  _CacheEntry(this.result, this.usedAt);

  final LyricsTranslationResult result;
  int usedAt;

  static _CacheEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final list = json['t'];
    if (list is! List) return null;
    List<String?> strings(Object? list) => List.unmodifiable([
      if (list is List)
        for (final value in list) value is String ? value : null,
    ]);
    return _CacheEntry(
      LyricsTranslationResult(
        strings(list),
        romanizations: strings(json['r']),
        alignments:
            readLyricsTranslationAlignments(json['w'], strings(list)) ??
            const [],
        romanizationAlignments:
            readLyricsTranslationAlignments(json['rw'], strings(json['r'])) ??
            const [],
      ),
      (json['at'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, Object> toJson() => {
    't': result.translations,
    if (result.romanized) 'r': result.romanizations,
    if (result.wordSynced)
      'w': [
        for (final line in result.alignments)
          [for (final chunk in line) chunk.toJson()],
      ],
    if (result.romanizationWordSynced)
      'rw': [
        for (final line in result.romanizationAlignments)
          [for (final chunk in line) chunk.toJson()],
      ],
    'at': usedAt,
  };
}
