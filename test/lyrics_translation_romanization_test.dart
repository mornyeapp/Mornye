import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/lyrics_translation_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/lyrics_romanization.dart';
import 'package:mornye/services/lyrics_translation.dart';
import 'package:mornye/services/romanization/japanese.dart';
import 'package:mornye/utils/lyrics_parser.dart';

import 'support/japanese_readings_mock.dart';
import 'support/lyrics_translation_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final fixture = LyricsTranslationFixture();
  setUp(fixture.setUp);
  tearDown(fixture.tearDown);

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
      final cache = fixture.createCache();
      await cache.write(
        lyricsTranslationCacheKey(
          sourceHash: LyricsTranslationSource.of(lyrics).hash,
          language: 'es',
          config: lyricsAiConfigFor(translationSettings),
        ),
        const LyricsTranslationResult(['te amo', 'nene']),
      );
      final container = await fixture.containerFor();
      final controller = container.read(lyricsTranslationProvider.notifier);

      expect((await controller.translate(lyrics)).error, isNull);
      expect(fixture.requests, hasLength(1));
      final system =
          ((jsonDecode(fixture.requests.single.body) as Map)['messages']
                      as List)
                  .first
              as Map;
      expect(system['content'], contains('"romanization"'));
      final shown = controller.display(lyrics);
      expect(shown.lines.map((line) => line.romanization), ['r:愛してる', null]);
      // Filling a missing reading preserves both cached translations.
      expect(shown.lines.map((line) => line.translation), ['te amo', 'nene']);

      // Now that it is saved with its romanizations, nothing is sent again.
      expect((await controller.translate(lyrics)).error, isNull);
      expect(fixture.requests, hasLength(1));

      // Latin lyrics keep the plain prompt.
      await controller.translate(englishLyrics);
      final plain =
          ((jsonDecode(fixture.requests.last.body) as Map)['messages'] as List)
                  .first
              as Map;
      expect(plain['content'], isNot(contains('"romanization"')));
      expect(
        controller
            .display(englishLyrics)
            .lines
            .map((line) => line.romanization),
        everyElement(isNull),
      );
    },
  );

  test('romanization can be turned off', () async {
    final container = await fixture.containerFor(
      settings: translationSettings.copyWith(lyricsAiRomanize: false),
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
        ((jsonDecode(fixture.requests.single.body) as Map)['messages'] as List)
                .first
            as Map;
    expect(system['content'], isNot(contains('"romanization"')));
    expect(controller.display(lyrics).lines.single.romanization, isNull);
    // A saved translation without one is enough while it is off.
    expect((await controller.translate(lyrics)).error, isNull);
    expect(fixture.requests, hasLength(1));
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
      final body =
          jsonDecode(fixture.requests.single.body) as Map<String, dynamic>;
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
        final container = await fixture.containerFor(japanese: loader);
        final controller = container.read(lyricsTranslationProvider.notifier);
        final lyrics = song(['君の名前', 'わたしはきみへ', '君の名前']);
        expect(controller.shown(lyrics).lines.first.romanization, isNull);
        await loadJapaneseReadings(loader, lyrics, const {});
        expect(
          controller.shown(lyrics).lines.map((line) => line.romanization),
          ['kimi no namae', 'watashi wa kimi e', 'kimi no namae'],
        );
        expect(fixture.requests, isEmpty);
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
        final container = await fixture.containerFor(
          japanese: loader,
          settings: translationSettings.copyWith(lyricsAiWordSync: true),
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
        final body = jsonDecode(fixture.requests.single.body) as Map;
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
        expect(fixture.requests, hasLength(1));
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
        cacheDirectory: fixture.directory,
      );
      final cache = DelayedLyricsCache();
      final container = await fixture.containerFor(
        settings: translationSettings.copyWith(lyricsAutoTranslate: true),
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
      expect(fixture.requests, isEmpty);
    });

    test(
      'disabled AI pronunciation never requests a Japanese reading',
      () async {
        final loader = JapaneseReadingLoader(
          enabled: true,
          cacheDirectory: Directory.systemTemp,
        );
        final container = await fixture.containerFor(
          japanese: loader,
          settings: translationSettings.copyWith(lyricsAiRomanize: false),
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
      final cache = fixture.createCache();
      await cache.write(
        lyricsTranslationCacheKey(
          sourceHash: LyricsTranslationSource.of(lyrics).hash,
          language: 'es',
          config: lyricsAiConfigFor(translationSettings),
        ),
        const LyricsTranslationResult(
          ['misterio', 'gato'],
          romanizations: [null, 'neko da'],
        ),
      );
      final container = await fixture.containerFor(
        cache: cache,
        japanese: JapaneseReadingLoader(
          enabled: true,
          cacheDirectory: Directory.systemTemp,
        ),
      );
      final controller = container.read(lyricsTranslationProvider.notifier);
      expect((await controller.translate(lyrics)).error, isNull);
      final body = jsonDecode(fixture.requests.single.body) as Map;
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
      final container = await fixture.containerFor();
      final controller = container.read(lyricsTranslationProvider.notifier);
      await controller.translate(song(['사랑해', '좋아']));
      expect(asksRomanization(), isFalse);
      fixture.requests.clear();
      await controller.translate(song(['きみの', '君の名前']));
      expect(asksRomanization(), isTrue);
    });

    test('the app language keeps its script unromanized', () async {
      final container = await fixture.containerFor(
        settings: translationSettings.copyWith(locale: 'ja'),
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
      final container = await fixture.containerFor(
        settings: translationSettings.copyWith(lyricsRomanize: false),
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
      final container = await fixture.containerFor(pinyin: loader);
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
      final container = await fixture.containerFor(
        settings: translationSettings.copyWith(lyricsRomanizedMainLine: true),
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
