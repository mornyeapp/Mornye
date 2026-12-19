part of 'lyrics_translation_provider.dart';

final pinyinDataLoaderProvider = Provider<PinyinDataLoader>(
  (ref) => PinyinDataLoader(),
);

/// The scripts of the app's language, or of the system's when the app
/// follows it: the user reads them, so they are never romanized.
Set<LyricsScript> lyricsReaderScriptsFor(AppSettings settings) =>
    lyricsReaderScripts(
      localeFromAppSetting(settings.locale) ??
          PlatformDispatcher.instance.locale,
    );

final japaneseReadingLoaderProvider = Provider<JapaneseReadingLoader>(
  (ref) => JapaneseReadingLoader(),
);

/// Await the same local readings as playback before asking for any AI help.
/// Cached translations may predate pronunciation or cover only some lines.
Future<Set<int>> lyricsForAiRomanization(
  AppSettings settings,
  ParsedLyrics lyrics,
  JapaneseReadingLoader loader,
  LyricsTranslationResult? cached,
) async {
  if (!settings.lyricsRomanize || !settings.lyricsAiRomanize) return const {};
  final readers = lyricsReaderScriptsFor(settings);
  final japanese = await loadJapaneseReadings(loader, lyrics, readers);
  return segmentsNeedingAiRomanization(
    lyrics,
    readerScripts: readers,
    japanese: japanese ?? const {},
    cached: cached,
    // Keep an existing Japanese reading if the dictionary misses the line.
    requireCachedTiming: japanese == null && settings.lyricsAiWordSync,
  );
}
