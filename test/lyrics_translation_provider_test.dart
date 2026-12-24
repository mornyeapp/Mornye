import 'dart:async';
import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/lyrics_translation_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/lyrics_ai_client.dart';
import 'package:mornye/services/lyrics_translation.dart';
import 'package:mornye/services/lyrics_translation_alignment.dart';
import 'package:mornye/services/lyrics_translation_sharing.dart';
import 'package:mornye/services/lyrics_translation_song_languages.dart';
import 'package:mornye/utils/lyrics_parser.dart';

import 'support/lyrics_translation_fixture.dart';

export 'support/lyrics_translation_fixture.dart' show MemoryLyricsAiKeyStore;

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

/// Waits for work that includes real file IO.
Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 300 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final fixture = LyricsTranslationFixture();
  setUp(fixture.setUp);
  tearDown(fixture.tearDown);

  for (final wordSync in [false, true]) {
    test(
      'requests only the selected timing mode (wordSync=$wordSync)',
      () async {
        final container = await fixture.containerFor(
          settings: translationSettings.copyWith(lyricsAiWordSync: wordSync),
        );
        final controller = container.read(lyricsTranslationProvider.notifier);
        expect((await controller.translate(_timedLyrics)).error, isNull);
        final body =
            jsonDecode(fixture.requests.single.body) as Map<String, dynamic>;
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
      final cache = fixture.createCache();
      final key = lyricsTranslationCacheKey(
        sourceHash: LyricsTranslationSource.of(_timedLyrics).hash,
        language: 'es',
        config: lyricsAiConfigFor(translationSettings),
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
      final container = await fixture.containerFor(cache: cache, keys: {});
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
      expect(fixture.requests, isEmpty);
    },
  );

  test(
    'Fast reuses 5.3.0 line-only cache without requesting word timing',
    () async {
      final cache = fixture.createCache();
      await cache.write(
        lyricsTranslationCacheKey(
          sourceHash: LyricsTranslationSource.of(_timedLyrics).hash,
          language: 'es',
          config: lyricsAiConfigFor(translationSettings),
        ),
        const LyricsTranslationResult(['You'], romanizations: ['kimi o']),
      );
      final container = await fixture.containerFor(cache: cache, keys: {});
      final controller = container.read(lyricsTranslationProvider.notifier);
      expect((await controller.translate(_timedLyrics)).error, isNull);
      expect(controller.display(_timedLyrics).lines.single.translation, 'You');
      expect(fixture.requests, isEmpty);
    },
  );

  test(
    'fills an incomplete cache without requesting completed lines',
    () async {
      final cache = fixture.createCache();
      final key = lyricsTranslationCacheKey(
        sourceHash: LyricsTranslationSource.of(englishLyrics).hash,
        language: 'es',
        config: lyricsAiConfigFor(translationSettings),
      );
      await cache.write(
        key,
        const LyricsTranslationResult(['Already done', null]),
      );
      final container = await fixture.containerFor(cache: cache);
      final controller = container.read(lyricsTranslationProvider.notifier);
      final outcome = await controller.translate(englishLyrics);
      expect(outcome.error, isNull);
      expect(outcome.missing, 0);
      final body =
          jsonDecode(fixture.requests.single.body) as Map<String, dynamic>;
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
      await controller.translate(englishLyrics);
      expect(fixture.requests, hasLength(1));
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
      final cache = fixture.createCache();
      await cache.write(
        lyricsTranslationCacheKey(
          sourceHash: LyricsTranslationSource.of(lyrics).hash,
          language: 'es',
          config: lyricsAiConfigFor(translationSettings),
        ),
        const LyricsTranslationResult(['Old translation']),
      );
      final container = await fixture.containerFor(
        settings: translationSettings.copyWith(lyricsAiWordSync: true),
      );
      final controller = container.read(lyricsTranslationProvider.notifier);
      final outgoing = container
          .read(lyricsTranslationSharingProvider)
          .outgoing
          .first;
      expect((await controller.translate(lyrics)).error, isNull);
      expect(fixture.requests, hasLength(1));
      final displayed = controller.display(lyrics).lines.single;
      expect(displayed.translation, 'es:Hello World');
      expect(displayed.translationWords.single.time.inSeconds, 10);
      expect(displayed.translationWords.single.end!.inSeconds, 14);
      final published = await outgoing;
      expect(published.result.alignments.single.single.source, 0);
      await controller.translate(lyrics);
      expect(
        fixture.requests,
        hasLength(1),
        reason: 'aligned cache does not call AI again',
      );

      final peer = await fixture.containerFor(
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
      expect(fixture.requests, hasLength(1));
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
      final cache = fixture.createCache();
      await cache.write(
        lyricsTranslationCacheKey(
          sourceHash: LyricsTranslationSource.of(lyrics).hash,
          language: 'es',
          config: lyricsAiConfigFor(translationSettings),
        ),
        const LyricsTranslationResult(
          ['Old translation'],
          romanizations: ['kimi o'],
          alignments: [
            [LyricsTranslationChunk('Old translation', 0)],
          ],
        ),
      );
      final container = await fixture.containerFor(
        settings: translationSettings.copyWith(lyricsAiWordSync: true),
      );
      final controller = container.read(lyricsTranslationProvider.notifier);
      final outgoing = container
          .read(lyricsTranslationSharingProvider)
          .outgoing
          .first;
      expect((await controller.translate(lyrics)).error, isNull);
      expect(fixture.requests, hasLength(1));
      final displayed = controller.display(lyrics).lines.single;
      expect(displayed.translation, 'Old translation');
      expect(displayed.translationWords.single.text, 'Old translation');
      expect(displayed.romanizationWords.single.time.inSeconds, 10);
      expect(displayed.romanizationWords.single.end!.inSeconds, 14);
      expect((await outgoing).result.romanizationWordSynced, isTrue);
      await controller.translate(lyrics);
      expect(fixture.requests, hasLength(1));
    },
  );

  test('translates once, shows it and persists it apart', () async {
    final container = await fixture.containerFor();
    final controller = container.read(lyricsTranslationProvider.notifier);

    final first = controller.translate(englishLyrics);
    // The busy state is set synchronously, so a double tap is ignored.
    expect(container.read(lyricsTranslationProvider).job, isNotNull);
    final second = await controller.translate(englishLyrics);
    expect(second.busy, isTrue);

    final outcome = await first;
    expect(outcome.error, isNull);
    expect(outcome.missing, 0);
    expect(fixture.requests, hasLength(1));
    final messages =
        (jsonDecode(fixture.requests.single.body) as Map)['messages'] as List;
    final sent = jsonDecode((messages.last as Map)['content'] as String);
    expect(sent, [
      {'id': 0, 'text': 'Hello'},
      {'id': 1, 'text': 'World'},
    ]);
    expect(container.read(lyricsTranslationProvider).job, isNull);

    final shown = controller.display(englishLyrics);
    expect(shown.lines.map((line) => line.translation), [
      'es:Hello',
      'es:World',
      'es:Hello',
    ]);
    expect(englishLyrics.lines.first.translation, isNull);
    expect(identical(controller.display(englishLyrics), shown), isTrue);

    // A new session reads the translation from disk without a request.
    final restarted = await fixture.containerFor();
    final later = restarted.read(lyricsTranslationProvider.notifier);
    expect(later.display(englishLyrics).lines.first.translation, isNull);
    await _until(
      () => restarted.read(lyricsTranslationProvider).results.isNotEmpty,
    );
    expect(later.display(englishLyrics).lines.first.translation, 'es:Hello');
    expect(fixture.requests, hasLength(1));

    // Another target language is another translation.
    restarted
        .read(settingsProvider.notifier)
        .setLyricsTranslationLanguage('ja');
    expect(later.display(englishLyrics).lines.first.translation, isNull);
  });

  test(
    'linked translation refreshes lyrics without local AI configuration',
    () async {
      final container = await fixture.containerFor(
        settings: const AppSettings(
          lyricsAiProvider: 'custom',
          lyricsAiModel: '',
        ),
        keys: {},
      );
      final controller = container.read(lyricsTranslationProvider.notifier);
      final sharing = container.read(lyricsTranslationSharingProvider);
      final initial = container.read(lyricsTranslationProvider).results;
      expect(controller.display(englishLyrics), same(englishLyrics));
      sharing.receive(
        SharedLyricsTranslation(
          sourceHash: LyricsTranslationSource.of(englishLyrics).hash,
          language: 'es',
          updatedMs: 100,
          result: const LyricsTranslationResult(['Hola', 'Mundo']),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(lyricsTranslationProvider).results,
        isNot(same(initial)),
      );
      expect(
        controller.display(englishLyrics).lines.map((line) => line.translation),
        ['Hola', 'Mundo', 'Hola'],
      );
      final different = ParsedLyrics(
        synced: true,
        wordSynced: false,
        lines: const [LyricLine(time: Duration.zero, text: 'Another song')],
        plainText: 'Another song',
      );
      expect(controller.display(different), same(different));
      expect(fixture.requests, isEmpty);
      expect(englishLyrics.lines.first.translation, isNull);
    },
  );

  test(
    'completed AI results are published without credentials or paths',
    () async {
      final container = await fixture.containerFor();
      final sharing = container.read(lyricsTranslationSharingProvider);
      final published = sharing.outgoing.first;
      final result = await container
          .read(lyricsTranslationProvider.notifier)
          .translate(englishLyrics);
      expect(result.error, isNull);
      final update = await published;
      expect(update.sourceHash, LyricsTranslationSource.of(englishLyrics).hash);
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
    final container = await fixture.containerFor();
    final controller = container.read(lyricsTranslationProvider.notifier);
    container
        .read(lyricsTranslationSharingProvider)
        .receive(
          SharedLyricsTranslation(
            sourceHash: LyricsTranslationSource.of(englishLyrics).hash,
            language: 'es',
            updatedMs: 100,
            result: const LyricsTranslationResult(['Hola', 'Mundo']),
          ),
        );
    await Future<void>.delayed(Duration.zero);
    expect(controller.display(englishLyrics).lines.first.translation, 'Hola');
    container
        .read(settingsProvider.notifier)
        .setLyricsTranslationLanguage('ja');
    expect(controller.display(englishLyrics), same(englishLyrics));
  });

  test('a late local cache read cannot replace a linked translation', () async {
    final cache = DelayedLyricsCache();
    final container = await fixture.containerFor(cache: cache);
    final controller = container.read(lyricsTranslationProvider.notifier);
    final sharing = container.read(lyricsTranslationSharingProvider);
    final published = <SharedLyricsTranslation>[];
    final subscription = sharing.outgoing.listen(published.add);
    addTearDown(subscription.cancel);
    controller.display(englishLyrics);
    await pumpEventQueue();
    sharing.receive(
      SharedLyricsTranslation(
        sourceHash: LyricsTranslationSource.of(englishLyrics).hash,
        language: 'es',
        updatedMs: 100,
        result: const LyricsTranslationResult(['Hola', 'Mundo']),
      ),
    );
    await pumpEventQueue();
    cache.readGate.complete(const LyricsTranslationResult(['Old', 'Cache']));
    await pumpEventQueue();
    expect(controller.display(englishLyrics).lines.first.translation, 'Hola');
    expect(published, isEmpty);
    expect(fixture.requests, isEmpty);
  });

  test('cancelling and changing tracks stop the job', () async {
    final container = await fixture.containerFor();
    final controller = container.read(lyricsTranslationProvider.notifier);
    fixture.gate = Completer<void>();
    final owner = Object();
    final published = <SharedLyricsTranslation>[];
    final subscription = container
        .read(lyricsTranslationSharingProvider)
        .outgoing
        .listen(published.add);
    addTearDown(subscription.cancel);

    var pending = controller.translate(englishLyrics, owner: owner);
    await pumpEventQueue();
    controller.cancel(owner: Object());
    expect(container.read(lyricsTranslationProvider).job, isNotNull);
    controller.cancel(owner: owner);
    expect(container.read(lyricsTranslationProvider).job, isNull);
    expect((await pending).cancelled, isTrue);

    pending = controller.translate(englishLyrics);
    await pumpEventQueue();
    fixture.mediaItems.add(const MediaItem(id: 'song-b', title: 'B'));
    await pumpEventQueue();
    expect((await pending).cancelled, isTrue);
    expect(container.read(lyricsTranslationProvider).job, isNull);
    fixture.gate.complete();
    expect(controller.display(englishLyrics).lines.first.translation, isNull);
    expect(await controller.cachedCount(), 0);
    expect(published, isEmpty);
  });

  test('reports a missing setup without sending anything', () async {
    final container = await fixture.containerFor(keys: {});
    final outcome = await container
        .read(lyricsTranslationProvider.notifier)
        .translate(englishLyrics);
    expect(outcome.error, LyricsAiErrorKind.notConfigured);
    expect(fixture.requests, isEmpty);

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
    final off = await fixture.containerFor();
    off.read(lyricsTranslationProvider.notifier).display(englishLyrics);
    await pumpEventQueue();
    expect(fixture.requests, isEmpty);

    final on = await fixture.containerFor(
      settings: translationSettings.copyWith(lyricsAutoTranslate: true),
    );
    final controller = on.read(lyricsTranslationProvider.notifier);
    controller.display(englishLyrics);
    await _until(() => on.read(lyricsTranslationProvider).results.isNotEmpty);
    expect(fixture.requests, hasLength(1));
    expect(controller.display(englishLyrics).lines[1].translation, 'es:World');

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
    expect(fixture.requests, hasLength(1));
  });

  test('turning automatic translation on reaches the song shown', () async {
    final container = await fixture.containerFor();
    final controller = container.read(lyricsTranslationProvider.notifier);
    controller.display(englishLyrics);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(fixture.requests, isEmpty);

    // What the player does: draws again when the results change.
    container.listen(
      lyricsTranslationProvider.select((state) => state.results),
      (_, _) => controller.display(englishLyrics),
    );
    container.read(settingsProvider.notifier).setLyricsAutoTranslate(true);
    await _until(
      () => container.read(lyricsTranslationProvider).results.isNotEmpty,
    );
    expect(fixture.requests, hasLength(1));
  });

  test('adding the key reaches the song shown', () async {
    final keys = <String, String>{};
    final container = await fixture.containerFor(
      settings: translationSettings.copyWith(lyricsAutoTranslate: true),
      keys: keys,
    );
    final controller = container.read(lyricsTranslationProvider.notifier);
    container.listen(
      lyricsTranslationProvider.select((state) => state.results),
      (_, _) => controller.display(englishLyrics),
    );
    controller.display(englishLyrics);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(fixture.requests, isEmpty);

    keys['openai'] = 'sk-test';
    container.invalidate(lyricsAiKeyProvider('openai'));
    await _until(
      () => container.read(lyricsTranslationProvider).results.isNotEmpty,
    );
    expect(fixture.requests, hasLength(1));
  });

  test('a translation a skip ended runs when the song is back', () async {
    final container = await fixture.containerFor(
      settings: translationSettings.copyWith(lyricsAutoTranslate: true),
    );
    final controller = container.read(lyricsTranslationProvider.notifier);
    fixture.gate = Completer<void>();
    controller.display(englishLyrics);
    await _until(() => fixture.requests.isNotEmpty);
    fixture.mediaItems.add(const MediaItem(id: 'song-b', title: 'B'));
    await _until(() => container.read(lyricsTranslationProvider).job == null);
    fixture.gate.complete();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    fixture.mediaItems.add(const MediaItem(id: 'song-a', title: 'A'));
    await pumpEventQueue();
    controller.display(englishLyrics);
    await _until(() => fixture.requests.length == 2);
    expect(fixture.requests, hasLength(2));
  });

  test('a translation stopped by hand stays stopped', () async {
    final container = await fixture.containerFor(
      settings: translationSettings.copyWith(lyricsAutoTranslate: true),
    );
    final controller = container.read(lyricsTranslationProvider.notifier);
    fixture.gate = Completer<void>();
    controller.display(englishLyrics);
    await _until(() => fixture.requests.isNotEmpty);
    controller.cancel();
    fixture.gate.complete();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    controller.display(englishLyrics);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(fixture.requests, hasLength(1));
  });

  test('automatic translation skips lyrics already in the target', () async {
    final container = await fixture.containerFor(
      settings: translationSettings.copyWith(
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
    for (var i = 0; i < 30 && fixture.requests.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(fixture.requests, isEmpty);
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
    final container = await fixture.containerFor(
      settings: translationSettings.copyWith(
        lyricsAutoTranslate: true,
        lyricsTranslationLanguage: 'en',
        lyricsTranslationSecondLanguage: 'es',
      ),
    );
    final controller = container.read(lyricsTranslationProvider.notifier);
    final english = lyricsOf(englishSong);
    expect(controller.targetFor(english).code, 'es');
    expect(controller.targetFor(englishLyrics).code, 'en');
    controller.display(english);
    for (var i = 0; i < 30 && fixture.requests.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(fixture.requests, hasLength(1));
    expect(systemPrompt(fixture.requests.single), contains('Spanish'));
  });

  test('a language picked for a song leaves the settings alone', () async {
    final container = await fixture.containerFor();
    final controller = container.read(lyricsTranslationProvider.notifier);
    final other = lyricsOf(['Another line']);

    controller.chooseSongLanguage(englishLyrics, 'ja');
    expect(controller.targetFor(englishLyrics).code, 'ja');
    expect(controller.songLanguage(englishLyrics), 'ja');
    expect(controller.targetFor(other).code, 'es');
    expect(container.read(settingsProvider).lyricsTranslationLanguage, 'es');

    expect((await controller.translate(englishLyrics)).error, isNull);
    expect(systemPrompt(fixture.requests.single), contains('Japanese'));
    expect(
      controller.display(englishLyrics).lines.first.translation,
      'es:Hello',
      reason: 'The reply mock prefixes every language alike',
    );

    controller.chooseSongLanguage(englishLyrics, '');
    expect(controller.songLanguage(englishLyrics), isNull);
    expect(controller.targetFor(englishLyrics).code, 'es');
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
}
