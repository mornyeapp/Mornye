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
import 'package:mornye/services/lyrics_romanization.dart';
import 'package:mornye/services/lyrics_translation.dart';
import 'package:mornye/services/romanization/japanese.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

class DelayedLyricsCache extends LyricsTranslationCache {
  final readGate = Completer<LyricsTranslationResult?>();

  @override
  Future<LyricsTranslationResult?> read(String key) => readGate.future;
}

const translationSettings = AppSettings(
  lyricsAiProvider: 'openai',
  lyricsAiModel: 'gpt-4.1-mini',
  lyricsTranslationLanguage: 'es',
);

final englishLyrics = ParsedLyrics(
  synced: true,
  wordSynced: false,
  lines: const [
    LyricLine(time: Duration.zero, text: 'Hello'),
    LyricLine(time: Duration(seconds: 1), text: 'World'),
    LyricLine(time: Duration(seconds: 2), text: 'Hello'),
  ],
  plainText: 'Hello\nWorld\nHello',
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

/// Shared provider overrides and per-test state for translation and readings.
class LyricsTranslationFixture {
  late Directory directory;
  late StreamController<MediaItem?> mediaItems;
  late List<http.Request> requests;
  late Completer<void> gate;

  Future<void> setUp() async {
    SharedPreferences.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('lyrics_translation');
    mediaItems = StreamController<MediaItem?>.broadcast();
    requests = [];
    gate = Completer<void>()..complete();
  }

  Future<void> tearDown() async {
    await mediaItems.close();
    if (await directory.exists()) await directory.delete(recursive: true);
  }

  LyricsTranslationCache createCache() =>
      LyricsTranslationCache(directory: () async => directory);

  Future<ProviderContainer> containerFor({
    AppSettings settings = translationSettings,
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
          cache ?? createCache(),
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
}
