import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mornye/providers/lyrics_translation_provider.dart';
import 'package:mornye/providers/transcript_provider.dart';
import 'package:mornye/services/local_transcription.dart';
import 'package:mornye/services/lyrics_ai_client.dart';
import 'package:mornye/services/lyrics_translation.dart';
import 'package:mornye/services/lyrics_translation_languages.dart';
import 'package:mornye/services/spoken_transcript.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:whisper_ggml_plus/whisper_ggml_plus.dart' show WhisperVadMode;

const _vtt =
    'WEBVTT\n\ncue 1\n00:06.250 --> 00:09.000 align:start\n<i>The train</i> &amp; bus\narrived.';
const _srt = '1\r\n01:03:02,003 --> 01:03:05,077\r\nWelcome home';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late TranscriptStore store;
  late LocalSpeechModel model;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('spoken_test_');
    store = TranscriptStore(root: () async => root);
    model = LocalSpeechModel(root: () async => root);
  });
  tearDown(() => root.delete(recursive: true));

  test('SRT, WebVTT and LRC retain media times, tags and line breaks', () {
    final subtitle = parseTranscript('\uFEFF$_srt').lines.single;
    expect(
      subtitle.time,
      const Duration(hours: 1, minutes: 3, seconds: 2, milliseconds: 3),
    );
    expect(
      subtitle.end,
      const Duration(hours: 1, minutes: 3, seconds: 5, milliseconds: 77),
    );
    final caption = parseTranscript(_vtt).lines.single;
    expect(caption.text, 'The train & bus\narrived.');
    expect(caption.time.inMilliseconds, 6250);
    expect(caption.end?.inSeconds, 9);
    expect(
      parseTranscript(
        '[02:00.50]Title',
        type: 'lrc',
      ).lines.single.time.inMilliseconds,
      120500,
    );
    expect(parseTranscript('00:02.000 --> 00:01.000\nBad').lines, isEmpty);
    expect(parseTranscript('invalid', type: 'srt').isEmpty, isTrue);
  });

  test('publisher JSON and untimed text remain distinct', () {
    final transcript = parseTranscript(
      '{"segments":[{"startTime":1.5,"endTime":4,"body":"Hello"}]}',
    );
    expect(transcript.lines.single.time.inMilliseconds, 1500);
    expect(transcript.lines.single.end?.inSeconds, 4);
    final plain = parseTranscript('<p>One</p><p>Two</p>', type: 'text/html');
    expect(plain.synced, isFalse);
    expect(plain.lines.map((line) => line.text), ['One', 'Two']);
  });

  test(
    'matching sidecars, explicit imports and book parts stay separate',
    () async {
      final source = '${root.path}/chapter.m4b';
      await File('${root.path}/chapter.srt').writeAsString(_srt);
      final client = MockClient(
        (_) async => fail('Unexpected network request'),
      );
      var result = await store.load('one', source, client: client);
      expect(result?.lines.single.text, 'Welcome home');
      await store.save('one', parseTranscript(_vtt));
      result = await store.load('one', source, client: client);
      expect(result?.lines.single.time.inMilliseconds, 6250);
      expect(
        await store.load('two', '${root.path}/two.mp3', client: client),
        isNull,
      );
      expect(await model.installed, isFalse);
    },
  );

  test('prefers timed feed entries and reads the cache offline', () async {
    const feeds = {
      'https://example.org/text': 'text/plain',
      'https://example.org/timed': 'text/vtt',
    };
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      expect(request.url.path, '/timed');
      return http.Response(_vtt, 200);
    });
    for (var i = 0; i < 2; i++) {
      final transcript = await store.load(
        'episode',
        'https://example.org/audio',
        feeds: feeds,
        client: client,
      );
      expect(transcript?.lines.single.time.inMilliseconds, 6250);
    }
    expect(requests, 1);
  });

  test('imported LRC keeps both languages after reopening', () async {
    final data = parseTranscript(
      '[00:01.00]Good morning\n[00:01.00]Selamat pagi\n'
      '[00:04.00]Welcome\n[00:04.00]Selamat datang',
      type: 'lrc',
    );
    await store.save('book', data);
    final saved = await store.read('book', 'selected');
    expect(saved?.provider, TranscriptStore.selectedProvider);
    expect(saved?.lines.first.text, 'Good morning');
    expect(saved?.lines.first.translation, 'Selamat pagi');
    expect(saved?.lines.last.translation, 'Selamat datang');
  });

  test('local transcription needs no bundled activity detector', () {
    final request = LocalSpeechModel.request('speech.wav');
    expect(request.audio, 'speech.wav');
    expect(request.vadMode, WhisperVadMode.disabled);
    expect(request.vadModelPath, '');
  });

  test('cancelled and interrupted downloads leave no model files', () async {
    await File(
      '${root.path}/${LocalSpeechModel.name}.part',
    ).writeAsString('old');
    expect(await model.installed, isFalse);
    expect(await root.list().toList(), isEmpty);
    final client = MockClient((_) async => http.Response('partial', 200));
    var cancelled = false;
    await model.download(
      client,
      (_) => cancelled = true,
      cancelled: () => cancelled,
    );
    expect(cancelled, isTrue);
    expect(await model.installed, isFalse);
    expect(await root.list().toList(), isEmpty);
  });

  test(
    'a truncated speech model is never installed and leaves no partial download',
    () async {
      final client = MockClient((request) async => http.Response('short', 200));
      await expectLater(model.download(client, (_) {}), throwsFormatException);
      expect(await model.installed, isFalse);
      expect(await root.list().toList(), isEmpty);
    },
  );

  test(
    'a long book resumes at the next chunk, with part-relative timestamps',
    () async {
      final file = await (await model.file).open(mode: FileMode.write);
      await file.truncate(LocalSpeechModel.size);
      await file.close();
      final starts = <int>[];
      LocalTranscription make() => LocalTranscription(
        store: store,
        model: model,
        temp: () async => root,
        decode: (source, start, length, output) async {
          starts.add(start);
          expect(length, start == 0 ? 180 : 5);
          await File(output).writeAsString('decoded');
        },
        recognize: (path, model) async => const [
          LyricLine(
            time: Duration(seconds: 1),
            end: Duration(seconds: 3),
            text: 'A line',
          ),
        ],
      );
      final first = make();
      final cancelled = await first.run(
        id: 'part',
        source: 'part.m4b',
        duration: const Duration(seconds: 185),
        progress: (_) => first.cancel(),
      );
      expect(cancelled, isNull);
      expect(await store.read('part', 'selected'), isNull);
      final finished = await make().run(
        id: 'part',
        source: 'part.m4b',
        duration: const Duration(seconds: 185),
        progress: (_) {},
      );
      expect(starts, [0, 180]);
      expect(finished!.lines.last.time.inSeconds, 181);
      expect(finished.lines.last.end?.inSeconds, 183);
      await model.remove();
      expect(await model.installed, isFalse);
      expect((await store.read('part', 'selected'))?.lines, hasLength(2));
      expect(
        await root
            .list(recursive: true)
            .where(
              (f) => f.path.endsWith('.wav') || f.path.contains('.partial-'),
            )
            .toList(),
        isEmpty,
      );
    },
  );

  test(
    'bilingual translation keeps original timings and caches the chosen language',
    () async {
      final cache = LyricsTranslationCache(directory: () async => root);
      final container = ProviderContainer(
        overrides: [
          lyricsTranslationCacheProvider.overrideWithValue(cache),
          lyricsAiHttpClientProvider.overrideWithValue(
            () => MockClient((request) async {
              expect(request.url.host, 'localhost');
              expect(request.body, contains('Welcome home'));
              return http.Response(
                jsonEncode({
                  'choices': [
                    {
                      'message': {
                        'content':
                            '{"lines":[{"id":0,"text":"Selamat datang"}]}',
                      },
                    },
                  ],
                }),
                200,
                headers: {'content-type': 'application/json'},
              );
            }),
          ),
        ],
      );
      addTearDown(container.dispose);
      const config = LyricsAiConfig(
        provider: LyricsAiProvider.custom,
        model: 'example',
        baseUrl: 'http://localhost/v1',
      );
      final data = parseTranscript(_srt);
      final query = transcriptTranslation(
        data,
        lyricsTranslationLanguageFor('id')!,
        config,
      );
      await container
          .read(transcriptJobsProvider.notifier)
          .translate(query, 'Book', config);
      final saved = await cache.read(query.key);
      final bilingual = applyLyricsTranslation(
        data,
        query.source,
        saved!.translations,
      );
      expect(bilingual.lines.single.text, 'Welcome home');
      expect(bilingual.lines.single.translation, 'Selamat datang');
      expect(bilingual.lines.single.time, data.lines.single.time);
      final language = await container.read(
        transcriptLanguageProvider(query.source.hash).future,
      );
      expect(language?.code, 'id');
      expect(container.read(transcriptJobsProvider), isNull);
    },
  );
}
