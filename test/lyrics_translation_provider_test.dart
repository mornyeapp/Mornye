import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/lyrics_translation_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/lyrics_ai_client.dart';
import 'package:mornye/services/lyrics_romanization.dart';
import 'package:mornye/services/lyrics_translation.dart';
import 'package:mornye/services/lyrics_translation_alignment.dart';
import 'package:mornye/services/lyrics_translation_sharing.dart';
import 'package:mornye/services/lyrics_translation_song_languages.dart';
import 'package:mornye/services/romanization/japanese.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/japanese_readings_mock.dart';

class MemoryLyricsAiKeyStore implements LyricsAiKeyStore {
  MemoryLyricsAiKeyStore([Map<String, String>? keys]) : keys = keys ?? {};

  final Map<String, String> keys;

  @override
  Future<String?> read(String provider) async => keys[provider];

  @override
  Future<void> write(String provider, String key) async => keys[provider] = key;

  @override
  Future<void> delete(String provider) async => keys.remove(provider);
}

class _MediaItems extends CurrentMediaItemNotifier {
  _MediaItems(this._items);

  final Stream<MediaItem?> _items;

  @override
  Stream<MediaItem?> build() => _items;
}

class _DelayedCache extends LyricsTranslationCache {
  final readGate = Completer<LyricsTranslationResult?>();

  @override
  Future<LyricsTranslationResult?> read(String key) => readGate.future;
}

const _settings = AppSettings(
  lyricsAiProvider: 'openai',
  lyricsAiModel: 'gpt-4.1-mini',
  lyricsTranslationLanguage: 'es',
);

final _lyrics = ParsedLyrics(
  synced: true,
  wordSynced: false,
  lines: const [
    LyricLine(time: Duration.zero, text: 'Hello'),
    LyricLine(time: Duration(seconds: 1), text: 'World'),
    LyricLine(time: Duration(seconds: 2), text: 'Hello'),
  ],
  plainText: 'Hello\nWorld\nHello',
);

const _timedLyrics = ParsedLyrics(
  synced: true,
  wordSynced: true,
  plainText: '君を',
  lines: [
    LyricLine(
      time: Duration(seconds: 10),
      end: Duration(seconds: 14),
      text: '君を',
      words: [
        LyricWord(
          time: Duration(seconds: 10),
          end: Duration(seconds: 12),
          text: '君',
        ),
        LyricWord(
          time: Duration(seconds: 12),
          end: Duration(seconds: 14),
          text: 'を',
        ),
      ],
    ),
  ],
);

/// A chat completion that puts "es:" before each text, and "r:" for its
/// romanization when the prompt asks for one.
http.Response _reply(http.Request request) {
  final body = jsonDecode(request.body) as Map<String, dynamic>;
  final system = (body['messages'] as List).first as Map;
  final romanize = (system['content'] as String).contains('"romanization"');
  final user = (body['messages'] as List).last as Map;
  final items = jsonDecode(user['content'] as String) as List;
  // Also return unsolicited readings to check that the client discards them.
  String reading(Object? text) => text == '謎の' ? 'nazo no' : 'r:$text';
  return http.Response.bytes(
    utf8.encode(
      jsonEncode({
        'choices': [
          {
            'message': {
              'content': jsonEncode({
                'lines': [
                  for (final item in items.cast<Map<String, dynamic>>())
                    {
                      'id': item['id'],
                      'text': 'es:${item['text']}',
                      if (romanize) 'romanization': reading(item['text']),
                      if (romanize &&
                          (item['words'] as List?)?.isNotEmpty == true)
                        'romanizationAlignment': [
                          {'text': reading(item['text']), 'source': 0},
                        ],
                      if ((item['words'] as List?)?.isNotEmpty == true)
                        'alignment': [
                          {'text': 'es:${item['text']}', 'source': 0},
                        ],
                    },
                ],
              }),
            },
            'finish_reason': 'stop',
          },
        ],
      }),
    ),
    200,
  );
}

/// Waits for work that includes real file IO.
Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 300 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  late StreamController<MediaItem?> mediaItems;
  late List<http.Request> requests;
  late Completer<void> gate;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('lyrics_translation');
    mediaItems = StreamController<MediaItem?>.broadcast();
    requests = [];
    gate = Completer<void>()..complete();
  });

  tearDown(() async {
    await mediaItems.close();
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  Future<ProviderContainer> containerFor({
    AppSettings settings = _settings,
    Map<String, String>? keys,
    LyricsTranslationCache? cache,
    PinyinDataLoader? pinyin,
    JapaneseReadingLoader? japanese,
  }) async {
    final container = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(settings),
        if (japanese != null)
          japaneseReadingLoaderProvider.overrideWithValue(japanese),
        if (pinyin != null) pinyinDataLoaderProvider.overrideWithValue(pinyin),
        lyricsAiKeyStoreProvider.overrideWithValue(
          MemoryLyricsAiKeyStore(keys ?? {'openai': 'sk-test'}),
        ),
        lyricsTranslationCacheProvider.overrideWithValue(
          cache ?? LyricsTranslationCache(directory: () async => directory),
        ),
        lyricsAiHttpClientProvider.overrideWithValue(
          () => MockClient((request) async {
            requests.add(request);
            await gate.future;
            return _reply(request);
          }),
        ),
        currentMediaItemProvider.overrideWith(
          () => _MediaItems(mediaItems.stream),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(currentMediaItemProvider, (_, _) {});
    mediaItems.add(const MediaItem(id: 'song-a', title: 'A'));
    await Future<void>.delayed(Duration.zero);
    return container;
  }

  for (final wordSync in [false, true]) {
    test(
      'requests only the selected timing mode (wordSync=$wordSync)',
      () async {
        final container = await containerFor(
          settings: _settings.copyWith(lyricsAiWordSync: wordSync),
        );
        final controller = container.read(lyricsTranslationProvider.notifier);
        expect((await controller.translate(_timedLyrics)).error, isNull);
        final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
        final messages = body['messages'] as List;
        final prompt = (messages.first as Map)['content'] as String;
        final items =
            jsonDecode((messages.last as Map)['content'] as String) as List;
        expect((items.single as Map).containsKey('words'), wordSync);
        expect(prompt.contains('"alignment"'), wordSync);
        expect(prompt.contains('"romanizationAlignment"'), wordSync);
        final line = controller.display(_timedLyrics).lines.single;
        expect(line.translation, 'es:君を');
        expect(line.romanization, 'r:君を');
        expect(line.words, same(_timedLyrics.lines.single.words));
        expect(line.time, _timedLyrics.lines.single.time);
        expect(line.translationWords.isNotEmpty, wordSync);
        expect(line.romanizationWords.isNotEmpty, wordSync);
      },
    );
  }

  test(
    'Fast reuses saved translations and keeps their timing without AI',
    () async {
      final cache = LyricsTranslationCache(directory: () async => directory);
      final key = lyricsTranslationCacheKey(
        sourceHash: LyricsTranslationSource.of(_timedLyrics).hash,
        language: 'es',
        config: lyricsAiConfigFor(_settings),
      );
      const result = LyricsTranslationResult(
        ['You'],
        romanizations: ['kimi o'],
        alignments: [
          [LyricsTranslationChunk('You', 0)],
        ],
        romanizationAlignments: [
          [LyricsTranslationChunk('kimi ', 0), LyricsTranslationChunk('o', 1)],
        ],
      );
      await cache.write(key, result);
      final container = await containerFor(cache: cache, keys: {});
      final controller = container.read(lyricsTranslationProvider.notifier);
      expect((await controller.translate(_timedLyrics)).error, isNull);
      // The mode only decides what a new translation asks for. Timing a
      // saved or shared translation already has shows in either mode.
      void expectTimed() {
        final line = controller.display(_timedLyrics).lines.single;
        expect(line.translation, 'You');
        expect(line.translationWords.single.time.inSeconds, 10);
        expect(line.romanizationWords.last.time.inSeconds, 12);
      }

      expectTimed();
      final settings = container.read(settingsProvider.notifier);
      settings.setLyricsAiWordSync(true);
      expectTimed();
      expect((await controller.translate(_timedLyrics)).error, isNull);
      settings.setLyricsAiWordSync(false);
      expectTimed();
      expect((await cache.read(key))!.wordSynced, isTrue);
      expect(requests, isEmpty);
    },
  );

  test(
    'Fast reuses 5.3.0 line-only cache without requesting word timing',
    () async {
      final cache = LyricsTranslationCache(directory: () async => directory);
      await cache.write(
        lyricsTranslationCacheKey(
          sourceHash: LyricsTranslationSource.of(_timedLyrics).hash,
          language: 'es',
          config: lyricsAiConfigFor(_settings),
        ),
        const LyricsTranslationResult(['You'], romanizations: ['kimi o']),
      );
      final container = await containerFor(cache: cache, keys: {});
      final controller = container.read(lyricsTranslationProvider.notifier);
      expect((await controller.translate(_timedLyrics)).error, isNull);
      expect(controller.display(_timedLyrics).lines.single.translation, 'You');
      expect(requests, isEmpty);
    },
  );

  test(
    'fills an incomplete cache without requesting completed lines',
    () async {
      final cache = LyricsTranslationCache(directory: () async => directory);
      final key = lyricsTranslationCacheKey(
        sourceHash: LyricsTranslationSource.of(_lyrics).hash,
        language: 'es',
        config: lyricsAiConfigFor(_settings),
      );
      await cache.write(
        key,
        const LyricsTranslationResult(['Already done', null]),
      );
      final container = await containerFor(cache: cache);
      final controller = container.read(lyricsTranslationProvider.notifier);
      final outcome = await controller.translate(_lyrics);
      expect(outcome.error, isNull);
      expect(outcome.missing, 0);
      final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
      final items =
          jsonDecode(
                ((body['messages'] as List).last as Map)['content'] as String,
              )
              as List;
      expect(items.map((item) => (item as Map)['id']), [1]);
      expect((await cache.read(key))!.translations, [
        'Already done',
        'es:World',
      ]);
      await controller.translate(_lyrics);
      expect(requests, hasLength(1));
    },
  );

  test(
    'upgrades a line-only cache and shares word alignment with local timing',
    () async {
      const lyrics = ParsedLyrics(
        synced: true,
        wordSynced: true,
        plainText: 'Hello World',
        lines: [
          LyricLine(
            time: Duration(seconds: 10),
            end: Duration(seconds: 14),
            text: 'Hello World',
            words: [
              LyricWord(
                time: Duration(seconds: 10),
                end: Duration(seconds: 12),
                text: 'Hello ',
              ),
              LyricWord(
                time: Duration(seconds: 12),
                end: Duration(seconds: 14),
                text: 'World',
              ),
            ],
          ),
        ],
      );
      final cache = LyricsTranslationCache(directory: () async => directory);
      await cache.write(
        lyricsTranslationCacheKey(
          sourceHash: LyricsTranslationSource.of(lyrics).hash,
          language: 'es',
          config: lyricsAiConfigFor(_settings),
        ),
        const LyricsTranslationResult(['Old translation']),
      );
      final container = await containerFor(
        settings: _settings.copyWith(lyricsAiWordSync: true),
      );
      final controller = container.read(lyricsTranslationProvider.notifier);
      final outgoing = container
          .read(lyricsTranslationSharingProvider)
          .outgoing
          .first;
      expect((await controller.translate(lyrics)).error, isNull);
      expect(requests, hasLength(1));
      final displayed = controller.display(lyrics).lines.single;
      expect(displayed.translation, 'es:Hello World');
      expect(displayed.translationWords.single.time.inSeconds, 10);
      expect(displayed.translationWords.single.end!.inSeconds, 14);
      final published = await outgoing;
      expect(published.result.alignments.single.single.source, 0);
      await controller.translate(lyrics);
      expect(
        requests,
        hasLength(1),
        reason: 'aligned cache does not call AI again',
      );

      final peer = await containerFor(
        settings: const AppSettings(
          lyricsAiProvider: 'custom',
          lyricsAiModel: '',
          lyricsAiWordSync: true,
        ),
        keys: {},
      );
      peer
          .read(lyricsTranslationSharingProvider)
          .receive(
            SharedLyricsTranslation(
              sourceHash: LyricsTranslationSource.of(lyrics).hash,
              language: 'es',
              updatedMs: 1,
              result: const LyricsTranslationResult(
                ['Hola Mundo'],
                alignments: [
                  [
                    LyricsTranslationChunk('Hola ', 0),
                    LyricsTranslationChunk('Mundo', 1),
                  ],
                ],
              ),
            ),
          );
      final peerLine = peer
          .read(lyricsTranslationProvider.notifier)
          .display(lyrics)
          .lines
          .single;
      expect(peerLine.translationWords.last.time.inSeconds, 12);
      expect(requests, hasLength(1));
    },
  );

  test(
    'upgrades cached AI pronunciation to word timing and publishes it',
    () async {
      const lyrics = ParsedLyrics(
        synced: true,
        wordSynced: true,
        plainText: '君を',
        lines: [
          LyricLine(
            time: Duration(seconds: 10),
            end: Duration(seconds: 14),
            text: '君を',
            words: [
              LyricWord(
                time: Duration(seconds: 10),
                end: Duration(seconds: 12),
                text: '君',
              ),
              LyricWord(
                time: Duration(seconds: 12),
                end: Duration(seconds: 14),
                text: 'を',
              ),
            ],
          ),
        ],
      );
      final cache = LyricsTranslationCache(directory: () async => directory);
      await cache.write(
        lyricsTranslationCacheKey(
          sourceHash: LyricsTranslationSource.of(lyrics).hash,
          language: 'es',
          config: lyricsAiConfigFor(_settings),
        ),
        const LyricsTranslationResult(
          ['Old translation'],
          romanizations: ['kimi o'],
          alignments: [
            [LyricsTranslationChunk('Old translation', 0)],
          ],
        ),
      );
      final container = await containerFor(
        settings: _settings.copyWith(lyricsAiWordSync: true),
      );
      final controller = container.read(lyricsTranslationProvider.notifier);
      final outgoing = container
          .read(lyricsTranslationSharingProvider)
          .outgoing
          .first;
      expect((await controller.translate(lyrics)).error, isNull);
      expect(requests, hasLength(1));
      final displayed = controller.display(lyrics).lines.single;
      expect(displayed.translation, 'Old translation');
      expect(displayed.translationWords.single.text, 'Old translation');
      expect(displayed.romanizationWords.single.time.inSeconds, 10);
      expect(displayed.romanizationWords.single.end!.inSeconds, 14);
      expect((await outgoing).result.romanizationWordSynced, isTrue);
      await controller.translate(lyrics);
      expect(requests, hasLength(1));
    },
  );

  test('translates once, shows it and persists it apart', () async {
    final container = await containerFor();
    final controller = container.read(lyricsTranslationProvider.notifier);

    final first = controller.translate(_lyrics);
    // The busy state is set synchronously, so a double tap is ignored.
    expect(container.read(lyricsTranslationProvider).job, isNotNull);
    final second = await controller.translate(_lyrics);
    expect(second.busy, isTrue);

    final outcome = await first;
    expect(outcome.error, isNull);
    expect(outcome.missing, 0);
    expect(requests, hasLength(1));
    final messages =
        (jsonDecode(requests.single.body) as Map)['messages'] as List;
    final sent = jsonDecode((messages.last as Map)['content'] as String);
    expect(sent, [
      {'id': 0, 'text': 'Hello'},
      {'id': 1, 'text': 'World'},
    ]);
    expect(container.read(lyricsTranslationProvider).job, isNull);

    final shown = controller.display(_lyrics);
    expect(shown.lines.map((line) => line.translation), [
      'es:Hello',
      'es:World',
      'es:Hello',
    ]);
    expect(_lyrics.lines.first.translation, isNull);
    expect(identical(controller.display(_lyrics), shown), isTrue);

    // A new session reads the translation from disk without a request.
    final restarted = await containerFor();
    final later = restarted.read(lyricsTranslationProvider.notifier);
    expect(later.display(_lyrics).lines.first.translation, isNull);
    await _until(
      () => restarted.read(lyricsTranslationProvider).results.isNotEmpty,
    );
    expect(later.display(_lyrics).lines.first.translation, 'es:Hello');
    expect(requests, hasLength(1));

    // Another target language is another translation.
    restarted
        .read(settingsProvider.notifier)
        .setLyricsTranslationLanguage('ja');
    expect(later.display(_lyrics).lines.first.translation, isNull);
  });

  test(
    'linked translation refreshes lyrics without local AI configuration',
    () async {
      final container = await containerFor(
        settings: const AppSettings(
          lyricsAiProvider: 'custom',
          lyricsAiModel: '',
        ),
        keys: {},
      );
      final controller = container.read(lyricsTranslationProvider.notifier);
      final sharing = container.read(lyricsTranslationSharingProvider);
      final initial = container.read(lyricsTranslationProvider).results;
      expect(controller.display(_lyrics), same(_lyrics));
      sharing.receive(
        SharedLyricsTranslation(
          sourceHash: LyricsTranslationSource.of(_lyrics).hash,
          language: 'id',
          updatedMs: 100,
          result: const LyricsTranslationResult(['Halo', 'Dunia']),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(lyricsTranslationProvider).results,
        isNot(same(initial)),
      );
      expect(
        controller.display(_lyrics).lines.map((line) => line.translation),
        ['Halo', 'Dunia', 'Halo'],
      );
      final different = ParsedLyrics(
        synced: true,
        wordSynced: false,
        lines: const [LyricLine(time: Duration.zero, text: 'Another song')],
        plainText: 'Another song',
      );
      expect(controller.display(different), same(different));
      expect(requests, isEmpty);
      expect(_lyrics.lines.first.translation, isNull);
    },
  );

  test(
    'completed AI results are published without credentials or paths',
    () async {
      final container = await containerFor();
      final sharing = container.read(lyricsTranslationSharingProvider);
      final published = sharing.outgoing.first;
      final result = await container
          .read(lyricsTranslationProvider.notifier)
          .translate(_lyrics);
      expect(result.error, isNull);
      final update = await published;
      expect(update.sourceHash, LyricsTranslationSource.of(_lyrics).hash);
      expect(update.language, 'es');
      expect(update.result.translations, ['es:Hello', 'es:World']);
      expect(
        update.toJson().keys,
        unorderedEquals([
          'sourceHash',
          'language',
          'translations',
          'romanizations',
          'updatedMs',
        ]),
      );
      expect(jsonEncode(update.toJson()), isNot(contains('sk-test')));
    },
  );

  test('local language choice takes over a received translation', () async {
    final container = await containerFor();
    final controller = container.read(lyricsTranslationProvider.notifier);
    container
        .read(lyricsTranslationSharingProvider)
        .receive(
          SharedLyricsTranslation(
            sourceHash: LyricsTranslationSource.of(_lyrics).hash,
            language: 'id',
            updatedMs: 100,
            result: const LyricsTranslationResult(['Halo', 'Dunia']),
          ),
        );
    await Future<void>.delayed(Duration.zero);
    expect(controller.display(_lyrics).lines.first.translation, 'Halo');
    container
        .read(settingsProvider.notifier)
        .setLyricsTranslationLanguage('ja');
    expect(controller.display(_lyrics), same(_lyrics));
  });

  test('a late local cache read cannot replace a linked translation', () async {
    final cache = _DelayedCache();
    final container = await containerFor(cache: cache);
    final controller = container.read(lyricsTranslationProvider.notifier);
    final sharing = container.read(lyricsTranslationSharingProvider);
    final published = <SharedLyricsTranslation>[];
    final subscription = sharing.outgoing.listen(published.add);
    addTearDown(subscription.cancel);
    controller.display(_lyrics);
    await pumpEventQueue();
    sharing.receive(
      SharedLyricsTranslation(
        sourceHash: LyricsTranslationSource.of(_lyrics).hash,
        language: 'id',
        updatedMs: 100,
        result: const LyricsTranslationResult(['Halo', 'Dunia']),
      ),
    );
    await pumpEventQueue();
    cache.readGate.complete(const LyricsTranslationResult(['Old', 'Cache']));
    await pumpEventQueue();
    expect(controller.display(_lyrics).lines.first.translation, 'Halo');
    expect(published, isEmpty);
    expect(requests, isEmpty);
  });

  test(
    'romanizes lyrics outside the Latin alphabet with the translation',
    () async {
      final lyrics = ParsedLyrics(
        synced: true,
        wordSynced: false,
        lines: const [
          LyricLine(time: Duration.zero, text: '愛してる'),
          LyricLine(time: Duration(seconds: 1), text: 'Baby'),
        ],
        plainText: '愛してる\nBaby',
      );
      // A translation saved before romanizations were asked for.
      final cache = LyricsTranslationCache(directory: () async => directory);
      await cache.write(
        lyricsTranslationCacheKey(
          sourceHash: LyricsTranslationSource.of(lyrics).hash,
          language: 'es',
          config: lyricsAiConfigFor(_settings),
        ),
        const LyricsTranslationResult(['te amo', 'nene']),
      );
      final container = await containerFor();
      final controller = container.read(lyricsTranslationProvider.notifier);

      expect((await controller.translate(lyrics)).error, isNull);
      expect(requests, hasLength(1));
      final system =
          ((jsonDecode(requests.single.body) as Map)['messages'] as List).first
              as Map;
      expect(system['content'], contains('"romanization"'));
      final shown = controller.display(lyrics);
      expect(shown.lines.map((line) => line.romanization), ['r:愛してる', null]);
      // Filling a missing reading preserves both cached translations.
      expect(shown.lines.map((line) => line.translation), ['te amo', 'nene']);

      // Now that it is saved with its romanizations, nothing is sent again.
      expect((await controller.translate(lyrics)).error, isNull);
      expect(requests, hasLength(1));

      // Latin lyrics keep the plain prompt.
      await controller.translate(_lyrics);
      final plain =
          ((jsonDecode(requests.last.body) as Map)['messages'] as List).first
              as Map;
      expect(plain['content'], isNot(contains('"romanization"')));
      expect(
        controller.display(_lyrics).lines.map((line) => line.romanization),
        everyElement(isNull),
      );
    },
  );

  test('romanization can be turned off', () async {
    final container = await containerFor(
      settings: _settings.copyWith(lyricsAiRomanize: false),
    );
    final lyrics = ParsedLyrics(
      synced: true,
      wordSynced: false,
      lines: const [LyricLine(time: Duration.zero, text: '사랑해')],
      plainText: '사랑해',
    );
    final controller = container.read(lyricsTranslationProvider.notifier);
    expect((await controller.translate(lyrics)).error, isNull);
    final system =
        ((jsonDecode(requests.single.body) as Map)['messages'] as List).first
            as Map;
    expect(system['content'], isNot(contains('"romanization"')));
    expect(controller.display(lyrics).lines.single.romanization, isNull);
    // A saved translation without one is enough while it is off.
    expect((await controller.translate(lyrics)).error, isNull);
    expect(requests, hasLength(1));
  });

  test('cancelling and changing tracks stop the job', () async {
    final container = await containerFor();
    final controller = container.read(lyricsTranslationProvider.notifier);
    gate = Completer<void>();
    final owner = Object();
    final published = <SharedLyricsTranslation>[];
    final subscription = container
        .read(lyricsTranslationSharingProvider)
        .outgoing
        .listen(published.add);
    addTearDown(subscription.cancel);

    var pending = controller.translate(_lyrics, owner: owner);
    await pumpEventQueue();
    controller.cancel(owner: Object());
    expect(container.read(lyricsTranslationProvider).job, isNotNull);
    controller.cancel(owner: owner);
    expect(container.read(lyricsTranslationProvider).job, isNull);
    expect((await pending).cancelled, isTrue);

    pending = controller.translate(_lyrics);
    await pumpEventQueue();
    mediaItems.add(const MediaItem(id: 'song-b', title: 'B'));
    await pumpEventQueue();
    expect((await pending).cancelled, isTrue);
    expect(container.read(lyricsTranslationProvider).job, isNull);
    gate.complete();
    expect(controller.display(_lyrics).lines.first.translation, isNull);
    expect(await controller.cachedCount(), 0);
    expect(published, isEmpty);
  });

  test('reports a missing setup without sending anything', () async {
    final container = await containerFor(keys: {});
    final outcome = await container
        .read(lyricsTranslationProvider.notifier)
        .translate(_lyrics);
    expect(outcome.error, LyricsAiErrorKind.notConfigured);
    expect(requests, isEmpty);

    final empty = await container
        .read(lyricsTranslationProvider.notifier)
        .translate(
          const ParsedLyrics(
            synced: true,
            wordSynced: false,
            lines: [LyricLine(time: Duration.zero, text: '♪')],
            plainText: '♪',
          ),
        );
    expect(empty.error, LyricsAiErrorKind.noLyrics);
  });

  test('translates automatically only when enabled', () async {
    final off = await containerFor();
    off.read(lyricsTranslationProvider.notifier).display(_lyrics);
    await pumpEventQueue();
    expect(requests, isEmpty);

    final on = await containerFor(
      settings: _settings.copyWith(lyricsAutoTranslate: true),
    );
    final controller = on.read(lyricsTranslationProvider.notifier);
    controller.display(_lyrics);
    await _until(() => on.read(lyricsTranslationProvider).results.isNotEmpty);
    expect(requests, hasLength(1));
    expect(controller.display(_lyrics).lines[1].translation, 'es:World');

    // Lyrics with their own translation are left alone.
    final translated = ParsedLyrics(
      synced: true,
      wordSynced: false,
      lines: const [
        LyricLine(time: Duration.zero, text: 'Other', translation: 'Otra'),
      ],
      plainText: 'Other',
    );
    controller.display(translated);
    await pumpEventQueue();
    expect(requests, hasLength(1));
  });

  test('automatic translation skips lyrics already in the target', () async {
    final container = await containerFor(
      settings: _settings.copyWith(
        lyricsAutoTranslate: true,
        lyricsTranslationLanguage: 'en',
      ),
    );
    const texts = [
      'I walk the empty streets when the night is falling down',
      "You told me that you'd stay but now I'm all alone",
      "And I don't know what to do with all this love I've got",
      "It's the only thing I want, the only thing I need",
    ];
    container
        .read(lyricsTranslationProvider.notifier)
        .display(
          ParsedLyrics(
            synced: true,
            wordSynced: false,
            lines: [
              for (var i = 0; i < texts.length; i++)
                LyricLine(
                  time: Duration(seconds: i),
                  text: texts[i],
                ),
            ],
            plainText: texts.join('\n'),
          ),
        );
    for (var i = 0; i < 30 && requests.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(requests, isEmpty);
  });

  String systemPrompt(http.Request request) {
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    return ((body['messages'] as List).first as Map)['content'] as String;
  }

  ParsedLyrics lyricsOf(List<String> texts) => ParsedLyrics(
    synced: true,
    wordSynced: false,
    lines: [
      for (var i = 0; i < texts.length; i++)
        LyricLine(
          time: Duration(seconds: i),
          text: texts[i],
        ),
    ],
    plainText: texts.join('\n'),
  );

  const englishSong = [
    'I walk the empty streets when the night is falling down',
    "You told me that you'd stay but now I'm all alone",
    "And I don't know what to do with all this love I've got",
    "It's the only thing I want, the only thing I need",
  ];

  test('songs in the first language go to the second, others stay', () async {
    final container = await containerFor(
      settings: _settings.copyWith(
        lyricsAutoTranslate: true,
        lyricsTranslationLanguage: 'en',
        lyricsTranslationSecondLanguage: 'es',
      ),
    );
    final controller = container.read(lyricsTranslationProvider.notifier);
    final english = lyricsOf(englishSong);
    expect(controller.targetFor(english).code, 'es');
    expect(controller.targetFor(_lyrics).code, 'en');
    controller.display(english);
    for (var i = 0; i < 30 && requests.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(requests, hasLength(1));
    expect(systemPrompt(requests.single), contains('Spanish'));
  });

  test('a language picked for a song leaves the settings alone', () async {
    final container = await containerFor();
    final controller = container.read(lyricsTranslationProvider.notifier);
    final other = lyricsOf(['Another line']);

    controller.chooseSongLanguage(_lyrics, 'ja');
    expect(controller.targetFor(_lyrics).code, 'ja');
    expect(controller.songLanguage(_lyrics), 'ja');
    expect(controller.targetFor(other).code, 'es');
    expect(container.read(settingsProvider).lyricsTranslationLanguage, 'es');

    expect((await controller.translate(_lyrics)).error, isNull);
    expect(systemPrompt(requests.single), contains('Japanese'));
    expect(
      controller.display(_lyrics).lines.first.translation,
      'es:Hello',
      reason: 'The reply mock prefixes every language alike',
    );

    controller.chooseSongLanguage(_lyrics, '');
    expect(controller.songLanguage(_lyrics), isNull);
    expect(controller.targetFor(_lyrics).code, 'es');
  });

  test('a picked language survives a restart', () async {
    final first = LyricsTranslationSongLanguages();
    await first.set('song-a', 'ja');
    final restarted = LyricsTranslationSongLanguages();
    expect(await restarted.load(), isTrue);
    expect(restarted['song-a'], 'ja');
    await restarted.set('song-a', null);
    final cleared = LyricsTranslationSongLanguages();
    await cleared.load();
    expect(cleared['song-a'], isNull);
  });

  test('the oldest picked languages leave first', () async {
    final languages = LyricsTranslationSongLanguages(maxEntries: 2);
    await languages.set('a', 'ja');
    await languages.set('b', 'ko');
    await languages.set('c', 'de');
    expect(languages['a'], isNull);
    expect(languages['b'], 'ko');
    expect(languages['c'], 'de');
  });

  test('the target follows the app language by default', () {
    expect(
      lyricsTranslationTargetFor(const AppSettings(locale: 'pt_PT')).code,
      'pt-PT',
    );
    expect(
      lyricsTranslationTargetFor(const AppSettings(locale: 'zh_TW')).code,
      'zh-Hant',
    );
    expect(
      lyricsTranslationTargetFor(
        const AppSettings(locale: 'id', lyricsTranslationLanguage: 'ko'),
      ).code,
      'ko',
    );
    expect(lyricsAiModelFor(const AppSettings()), isNotEmpty);
    expect(
      lyricsAiReady(const AppSettings(lyricsAiProvider: 'custom'), ''),
      isFalse,
    );
    expect(
      lyricsAiReady(
        const AppSettings(
          lyricsAiProvider: 'custom',
          lyricsAiModel: 'llama',
          lyricsAiBaseUrl: 'http://localhost:11434/v1',
        ),
        '',
      ),
      isTrue,
    );
  });

  group('offline romanization', () {
    ParsedLyrics song(List<String> texts) => ParsedLyrics(
      synced: true,
      wordSynced: false,
      lines: [
        for (var i = 0; i < texts.length; i++)
          LyricLine(
            time: Duration(seconds: i),
            text: texts[i],
          ),
      ],
      plainText: texts.join('\n'),
    );

    bool asksRomanization() {
      final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
      final system = (body['messages'] as List).first as Map;
      return (system['content'] as String).contains('"romanization"');
    }

    test(
      'Japanese readings refresh the player and avoid an AI reading request',
      () async {
        var calls = 0;
        mockJapaneseReadings((lines) {
          calls++;
          expect(lines, ['君の名前', 'わたしはきみへ']);
          return {
            '君の名前': ['君', 'キミ', 'の', ' ノ', '名前', ' ナマエ'],
            'わたしはきみへ': ['わたし', 'ワタシ', 'は', ' ワ', 'きみ', ' キミ', 'へ', ' エ'],
          };
        });
        final loader = JapaneseReadingLoader(
          enabled: true,
          cacheDirectory: Directory.systemTemp,
        );
        final container = await containerFor(japanese: loader);
        final controller = container.read(lyricsTranslationProvider.notifier);
        final lyrics = song(['君の名前', 'わたしはきみへ', '君の名前']);
        expect(controller.shown(lyrics).lines.first.romanization, isNull);
        await loadJapaneseReadings(loader, lyrics, const {});
        expect(
          controller.shown(lyrics).lines.map((line) => line.romanization),
          ['kimi no namae', 'watashi wa kimi e', 'kimi no namae'],
        );
        expect(requests, isEmpty);
        await controller.translate(lyrics);
        expect(asksRomanization(), isFalse);
        expect(
          controller.shown(lyrics).lines.first.romanization,
          'kimi no namae',
        );
        expect(calls, 1);
      },
    );

    test(
      'only unresolved Japanese segments receive AI text and timing',
      () async {
        var calls = 0;
        mockJapaneseReadings((lines) {
          calls++;
          return {
            '君の名前': ['君', 'キミ', 'の', ' ノ', '名前', ' ナマエ'],
            '謎の': ['謎', '謎', 'の', ' ノ'],
          };
        });
        final loader = JapaneseReadingLoader(
          enabled: true,
          cacheDirectory: Directory.systemTemp,
        );
        final container = await containerFor(
          japanese: loader,
          settings: _settings.copyWith(lyricsAiWordSync: true),
        );
        final controller = container.read(lyricsTranslationProvider.notifier);
        final lyrics = LyricsParser.parse(
          '[00:01.00]<00:01.00>君の<00:02.00>名前<00:03.00>\n'
          '[00:03.00]<00:03.00>謎<00:04.00>の<00:05.00>\n'
          '[00:05.00]猫だ\n[x-romanized:5000:neko da]\n'
          '[00:07.00]ちょっと\n'
          '[00:09.00]謎の\n[x-romanized:9000:my version]',
        );
        expect((await controller.translate(lyrics)).error, isNull);
        final body = jsonDecode(requests.single.body) as Map;
        expect(
          ((body['messages'] as List).first as Map)['content'],
          contains('only for input IDs [1]'),
        );
        final saved = controller.display(lyrics);
        expect(saved.lines.map((l) => l.romanization), [
          null,
          'nazo no',
          'neko da',
          null,
          'my version',
        ]);
        expect(saved.lines.first.romanizationWords, isEmpty);
        expect(saved.lines[1].romanizationWords.single.time.inSeconds, 3);
        expect(saved.lines[1].romanizationWords.single.end!.inSeconds, 5);
        expect(controller.shown(lyrics).lines.map((l) => l.romanization), [
          'kimi no namae',
          'nazo no',
          'neko da',
          'chotto',
          'my version',
        ]);
        await controller.translate(lyrics);
        expect(requests, hasLength(1));
        expect(calls, 1);
      },
    );

    test('an existing translation does not trigger AI on a miss', () async {
      mockJapaneseReadings(
        (_) => {
          '君の名前': ['君', 'キミ', 'の', ' ノ', '名前', ' ナマエ'],
          '謎の': ['謎', '謎', 'の', ' ノ'],
        },
      );
      final loader = JapaneseReadingLoader(
        enabled: true,
        cacheDirectory: directory,
      );
      final cache = _DelayedCache();
      final container = await containerFor(
        settings: _settings.copyWith(lyricsAutoTranslate: true),
        japanese: loader,
        cache: cache,
      );
      final controller = container.read(lyricsTranslationProvider.notifier);
      const lyrics = ParsedLyrics(
        synced: true,
        wordSynced: false,
        plainText: '君の名前\n謎の',
        lines: [
          LyricLine(
            time: Duration.zero,
            text: '君の名前',
            translation: 'Tu nombre',
          ),
          LyricLine(
            time: Duration(seconds: 2),
            text: '謎の',
            translation: 'Misterio',
          ),
        ],
      );
      controller.shown(lyrics);
      await loadJapaneseReadings(loader, lyrics, const {});
      cache.readGate.complete(null);
      await pumpEventQueue();
      final shown = controller.shown(lyrics);
      expect(shown.lines.first.romanization, 'kimi no namae');
      expect(shown.lines.last, same(lyrics.lines.last));
      expect(requests, isEmpty);
    });

    test(
      'disabled AI pronunciation never requests a Japanese reading',
      () async {
        final loader = JapaneseReadingLoader(
          enabled: true,
          cacheDirectory: Directory.systemTemp,
        );
        final container = await containerFor(
          japanese: loader,
          settings: _settings.copyWith(lyricsAiRomanize: false),
        );
        final controller = container.read(lyricsTranslationProvider.notifier);
        final lyrics = song(['謎の']);
        await controller.translate(lyrics);
        expect(asksRomanization(), isFalse);
        expect(loader.cached(lyrics), isNull);
        expect(controller.display(lyrics).lines.single.romanization, isNull);
      },
    );

    test('partial cached readings only request the missing segment', () async {
      final lyrics = song(['謎の', '猫だ']);
      final cache = LyricsTranslationCache(directory: () async => directory);
      await cache.write(
        lyricsTranslationCacheKey(
          sourceHash: LyricsTranslationSource.of(lyrics).hash,
          language: 'es',
          config: lyricsAiConfigFor(_settings),
        ),
        const LyricsTranslationResult(
          ['misterio', 'gato'],
          romanizations: [null, 'neko da'],
        ),
      );
      final container = await containerFor(
        cache: cache,
        japanese: JapaneseReadingLoader(
          enabled: true,
          cacheDirectory: Directory.systemTemp,
        ),
      );
      final controller = container.read(lyricsTranslationProvider.notifier);
      expect((await controller.translate(lyrics)).error, isNull);
      final body = jsonDecode(requests.single.body) as Map;
      final items =
          jsonDecode(
                ((body['messages'] as List).last as Map)['content'] as String,
              )
              as List;
      expect(items.cast<Map<String, dynamic>>().map((item) => item['id']), [0]);
      expect(controller.display(lyrics).lines.map((l) => l.translation), [
        'misterio',
        'gato',
      ]);
      expect(controller.shown(lyrics).lines.map((l) => l.romanization), [
        'nazo no',
        'neko da',
      ]);
    });

    test('asks the AI only for what the device cannot romanize', () async {
      final container = await containerFor();
      final controller = container.read(lyricsTranslationProvider.notifier);
      await controller.translate(song(['사랑해', '좋아']));
      expect(asksRomanization(), isFalse);
      requests.clear();
      await controller.translate(song(['きみの', '君の名前']));
      expect(asksRomanization(), isTrue);
    });

    test('the app language keeps its script unromanized', () async {
      final container = await containerFor(
        settings: _settings.copyWith(locale: 'ja'),
      );
      final controller = container.read(lyricsTranslationProvider.notifier);
      await controller.translate(song(['きみの', '君の名前']));
      expect(asksRomanization(), isFalse);
      final lyrics = song(['사랑해', 'きみの']);
      expect(controller.shown(lyrics).lines.map((line) => line.romanization), [
        'saranghae',
        null,
      ]);
      container.read(settingsProvider.notifier).setLocale('ko');
      expect(controller.shown(lyrics).lines.map((line) => line.romanization), [
        null,
        'kimino',
      ]);
    });

    test('romanization off asks the AI for none', () async {
      final container = await containerFor(
        settings: _settings.copyWith(lyricsRomanize: false),
      );
      final controller = container.read(lyricsTranslationProvider.notifier);
      await controller.translate(song(['きみの', '君の名前']));
      expect(asksRomanization(), isFalse);
      expect(controller.shown(song(['사랑해'])).lines.single.romanization, isNull);
    });

    test('shows Chinese once its data loads, and never saves it', () async {
      final loader = PinyinDataLoader(
        read: () async => File(pinyinDataAsset).readAsBytes(),
      );
      final container = await containerFor(pinyin: loader);
      final controller = container.read(lyricsTranslationProvider.notifier);
      final lyrics = song(['我爱你', '사랑해']);
      expect(controller.shown(lyrics).lines.map((line) => line.romanization), [
        null,
        'saranghae',
      ]);
      await loader.load();
      await Future<void>.delayed(Duration.zero);
      expect(controller.shown(lyrics).lines.first.romanization, 'wǒ ài nǐ');
      expect(controller.display(lyrics), same(lyrics));
      expect(
        lyricsTranslationUnsaved(lyrics, controller.display(lyrics)),
        isFalse,
      );
    });

    test('puts the romanization in the main line when asked', () async {
      final container = await containerFor(
        settings: _settings.copyWith(lyricsRomanizedMainLine: true),
      );
      final line = container
          .read(lyricsTranslationProvider.notifier)
          .shown(song(['사랑해']))
          .lines
          .single;
      expect(line.text, 'saranghae');
      expect(line.romanization, '사랑해');
    });
  });
}
