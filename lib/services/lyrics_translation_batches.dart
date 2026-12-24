part of 'lyrics_translation.dart';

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
