import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/lyrics_translation_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/word_timing_provider.dart';
import 'package:mornye/services/word_timing/word_times.dart';
import 'package:mornye/services/word_timing/word_timing_pack.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/word_timing_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final english = wordTimingPackFor('en')!;
  late FakePackStore packs;
  late FakeTimesStore times;
  late FakeTimer timer;
  late ProviderContainer container;
  late PlayerMetadataController metadata;

  Future<void> settle() => pumpEventQueue();

  Future<void> prepare({
    Iterable<String> here = const [],
    bool automatic = false,
  }) async {
    SharedPreferences.setMockInitialValues({});
    packs = FakePackStore(here);
    times = FakeTimesStore();
    timer = FakeTimer();
    container = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(
          AppSettings(lyricsTimeWords: automatic),
        ),
        wordTimingPackStoreProvider.overrideWithValue(packs),
        wordTimesStoreProvider.overrideWithValue(times),
        songWordTimerProvider.overrideWithValue(timer),
        wordTimingHttpClientProvider.overrideWithValue(FakeClient.new),
      ],
    );
    addTearDown(container.dispose);
    container.listen(wordTimingProvider, (_, _) {});
    metadata = await songWithLyrics(lineLyrics);
    addTearDown(metadata.dispose);
  }

  WordTimingState state() => container.read(wordTimingProvider);
  WordTiming timing() => container.read(wordTimingProvider.notifier);
  ParsedLyrics shown() =>
      container.read(lyricsTranslationProvider.notifier).shown(metadata.lyrics);

  test('downloads the language, listens and lights up the words', () async {
    await prepare();
    final language = timing().languageOf(metadata.lyrics)!;
    expect(language, (pack: english, language: 'en'));
    expect(shown().wordSynced, isFalse);
    timing().start(metadata, language).ignore();
    await settle();
    expect(state().job?.step, WordTimingStep.download);
    packs.progress!(english.size ~/ 2 + 1);
    expect(container.read(wordTimingPacksProvider).percentOf(english), 50);
    packs.arriving!.complete();
    await settle();
    expect(state().job?.step, WordTimingStep.listen);
    expect(container.read(wordTimingPacksProvider).has(english), isTrue);
    expect(timer.heard.single.$2, '/${english.id}.tzf');
    expect(timer.heard.single.$3, 'en');
    timer.find();
    await settle();
    final key = wordTimesKey(metadata.lyrics);
    expect(state().job, isNull);
    expect(state().problem, isNull);
    expect(state().fresh, key);
    expect(times.songs, contains(key));
    expect(shown().wordSynced, isTrue);
    // The song's own lyrics and what is saved with it stay as they were.
    expect(metadata.lyrics.wordSynced, isFalse);
    expect(
      container
          .read(lyricsTranslationProvider.notifier)
          .display(metadata.lyrics)
          .wordSynced,
      isFalse,
    );

    await timing().show(metadata.lyrics, false);
    expect(shown().wordSynced, isFalse);
    expect(times.songs[key]!.shown, isFalse);
    await timing().show(metadata.lyrics, true);
    expect(shown().wordSynced, isTrue);
  });

  test('a view is told when the words come', () async {
    await prepare(here: [english.id]);
    var told = 0;
    container.listen(
      lyricsTranslationProvider.select((state) => state.results),
      (_, _) => told++,
    );
    timing().start(metadata, timing().languageOf(metadata.lyrics)!).ignore();
    await settle();
    expect(state().job?.step, WordTimingStep.listen);
    timer.find();
    await settle();
    expect(told, 1);
  });

  test('cancelling stops the download and the listening quietly', () async {
    await prepare();
    final language = timing().languageOf(metadata.lyrics)!;
    timing().start(metadata, language).ignore();
    await settle();
    timing().cancel();
    await settle();
    expect(state().job, isNull);
    expect(state().problem, isNull);
    expect(container.read(wordTimingPacksProvider).loading, isEmpty);

    packs.packs[english.id] = 1;
    container.invalidate(wordTimingPacksProvider);
    timing().start(metadata, language).ignore();
    await settle();
    expect(state().job?.step, WordTimingStep.listen);
    timing().cancel();
    await settle();
    expect(state().job, isNull);
    expect(state().problem, isNull);
    expect(times.songs, isEmpty);
  });

  test('says what went wrong and can be asked again', () async {
    await prepare();
    final language = timing().languageOf(metadata.lyrics)!;
    timing().start(metadata, language).ignore();
    await settle();
    packs.arriving!.completeError(StateError('no connection'));
    await settle();
    expect(state().problem?.kind, WordTimingProblem.download);

    timing().start(metadata, language).ignore();
    await settle();
    packs.arriving!.complete();
    await settle();
    timer.answer!.completeError(StateError('unreadable'));
    await settle();
    expect(state().problem?.kind, WordTimingProblem.song);
    expect(times.songs, isEmpty);

    timing().start(metadata, language).ignore();
    await settle();
    timer.miss();
    await settle();
    expect(state().problem?.kind, WordTimingProblem.voice);
    expect(state().fresh, isNull);
    expect(shown(), same(metadata.lyrics));
  });

  test('times found before come back without listening', () async {
    await prepare(here: [english.id], automatic: true);
    times.songs[wordTimesKey(metadata.lyrics)] = WordTimes([
      for (final line in metadata.lyrics.lines)
        [for (final _ in wordTimingParts(line.text)) line.time.inMilliseconds],
    ]);
    expect(shown().wordSynced, isFalse);
    timing().seen(metadata);
    await settle();
    expect(shown().wordSynced, isTrue);
    expect(timer.heard, isEmpty);
    // They are no news, so no light runs over them.
    expect(state().fresh, isNull);
  });

  group('songs as they play', () {
    test('are timed once, quietly, where their language is here', () async {
      await prepare(here: [english.id], automatic: true);
      timing().seen(metadata);
      await settle();
      expect(state().job?.asked, isFalse);
      timer.miss();
      await settle();
      expect(state().problem, isNull);
      timing().seen(metadata);
      await settle();
      expect(timer.heard, hasLength(1));
    });

    test('wait for the running song, the last one first', () async {
      await prepare(here: [english.id], automatic: true);
      timing().seen(metadata);
      await settle();
      final second = await songWithLyrics(
        lineLyrics.replaceAll('00:01', '00:02'),
        path: '/music/second.flac',
      );
      addTearDown(second.dispose);
      timing().seen(second);
      await settle();
      expect(timer.heard, hasLength(1));
      timer.find();
      await settle();
      expect(timer.heard, hasLength(2));
      expect(timer.heard.last.$1.source, '/music/second.flac');
    });

    test('are left alone without the setting or the language', () async {
      await prepare(here: [english.id]);
      timing().seen(metadata);
      await settle();
      expect(timer.heard, isEmpty);
      await prepare(automatic: true);
      timing().seen(metadata);
      await settle();
      expect(timer.heard, isEmpty);
      expect(packs.arriving, isNull);
    });

    test('make way for the song the person asks for', () async {
      await prepare(here: [english.id], automatic: true);
      timing().seen(metadata);
      await settle();
      final second = await songWithLyrics(
        lineLyrics.replaceAll('00:01', '00:02'),
        path: '/music/second.flac',
      );
      addTearDown(second.dispose);
      timing().start(second, timing().languageOf(second.lyrics)!).ignore();
      await settle();
      expect(state().job?.asked, isTrue);
      expect(state().job?.song, wordTimesKey(second.lyrics));
    });
  });

  test('lyrics with word times or without any time are not offered', () async {
    await prepare();
    expect(WordTiming.canTime(metadata), isTrue);
    for (final lyrics in [
      '[00:01.00]<00:01.00>One <00:01.50>more',
      'Just words\nwithout times',
    ]) {
      final other = await songWithLyrics(lyrics);
      addTearDown(other.dispose);
      expect(WordTiming.canTime(other), isFalse, reason: lyrics);
    }
    final stream = await songWithLyrics(
      lineLyrics,
      path: 'https://example.com/song.mp3',
    );
    addTearDown(stream.dispose);
    expect(WordTiming.canTime(stream), isFalse);
  });
}
