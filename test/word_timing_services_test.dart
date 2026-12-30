import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mornye/services/word_timing/song_word_timer.dart';
import 'package:mornye/services/word_timing/word_times.dart';
import 'package:mornye/services/word_timing/word_timing_pack.dart';
import 'package:mornye/services/word_timing/word_timing_pack_store.dart';
import 'package:mornye/utils/lyrics_parser.dart';

ParsedLyrics _lyrics(String raw) => LyricsParser.parse(raw);

void main() {
  group('parts', () {
    test('are words with the spaces and signs after them', () {
      for (final (text, parts) in [
        ('One more, light', ['One ', 'more, ', 'light']),
        ('Wait... (for me)', ['Wait... (', 'for ', 'me)']),
        ("Don't - stop!", ["Don't - ", 'stop!']),
        ('  Hello', ['  Hello']),
        ('- Hello you', ['- Hello ', 'you']),
        ('...', ['...']),
        ('', <String>[]),
        // Written without spaces: a character at a time.
        ('夜を走る', ['夜', 'を', '走', 'る']),
        ('愛 love', ['愛 ', 'love']),
        ('안녕 세상', ['안녕 ', '세상']),
      ]) {
        expect(wordTimingParts(text), parts, reason: text);
        expect(wordTimingParts(text).join(), text);
      }
    });
  });

  group('word times', () {
    final lyrics = _lyrics(
      '[00:01.00]One more light\n[00:05.00]Whole line\n[00:09.00]Last one',
    );
    const times = WordTimes([
      [1000, 1400, 2100],
      null,
      [9000, 9600],
    ]);

    test('light up the lines that were heard and leave the rest whole', () {
      expect(lyricsWantWordTimes(lyrics), isTrue);
      final timed = lyricsWithWordTimes(lyrics, times);
      expect(timed.wordSynced, isTrue);
      expect(timed.lines.map((line) => line.words.length), [3, 0, 2]);
      final words = timed.lines.first.words;
      expect(words.map((word) => word.text).join(), 'One more light');
      expect(words[1].time, const Duration(milliseconds: 1400));
      expect(timed.lines.map((line) => line.text), [
        for (final line in lyrics.lines) line.text,
      ]);
      // Timed lyrics ask for nothing more.
      expect(lyricsWantWordTimes(timed), isFalse);
    });

    test('change nothing when hidden, missed or made for other lines', () {
      for (final other in [
        times.withShown(false),
        const WordTimes([null, null, null]),
        const WordTimes([
          [1000],
        ]),
        const WordTimes([
          [1000],
          null,
          null,
        ]),
      ]) {
        expect(lyricsWithWordTimes(lyrics, other), same(lyrics));
      }
      expect(const WordTimes([null, null]).missed, isTrue);
    });

    test('belong to the lines and their times', () {
      final same = _lyrics(
        '[00:01.00]One more light\n[00:05.00]Whole line\n[00:09.00]Last one',
      );
      final later = _lyrics(
        '[00:02.00]One more light\n[00:05.00]Whole line\n[00:09.00]Last one',
      );
      expect(wordTimesKey(same), wordTimesKey(lyrics));
      expect(wordTimesKey(later), isNot(wordTimesKey(lyrics)));
    });

    test('are asked for with the person\'s offset and a sane end', () {
      final lines = WordTimingRequest(
        source: '/music/song.flac',
        lyrics: lyrics,
        duration: const Duration(seconds: 15),
        shift: const Duration(milliseconds: 250),
      ).toLines();
      expect(lines.first['words'], ['One ', 'more ', 'light']);
      expect(lines.map((line) => (line['start'], line['end'])), [
        (1250, 5250),
        (5250, 9250),
        (9250, 15250),
      ]);
    });
  });

  group('kept on the device', () {
    late Directory root;
    setUp(() => root = Directory.systemTemp.createTempSync('word-times'));
    tearDown(() => root.deleteSync(recursive: true));
    WordTimesStore store([int most = 1000]) =>
        WordTimesStore(root: () async => root, maxSongs: most);

    test('times come back in the next session, hidden ones hidden', () async {
      const times = WordTimes([
        [10, 20],
        null,
      ]);
      await store().write('a', times);
      await store().write('b', times.withShown(false));
      final a = await store().read('a');
      expect(a!.lines, times.lines);
      expect(a.shown, isTrue);
      expect((await store().read('b'))!.shown, isFalse);
      expect(await store().read('c'), isNull);
    });

    test('the songs used longest ago leave first', () async {
      const times = WordTimes([
        [1],
      ]);
      final songs = store(2);
      await songs.write('a', times);
      await songs.write('b', times);
      await songs.read('a');
      await songs.write('c', times);
      expect(await store().read('b'), isNull);
      expect(await store().read('a'), isNotNull);
      expect(await store().read('c'), isNotNull);
    });

    test('many songs are written aside and come back', () async {
      final songs = store();
      await Future.wait([
        for (var i = 0; i < 60; i++)
          songs.write(
            '$i',
            WordTimes([
              [i],
            ]),
          ),
      ]);
      expect((await store().read('0'))!.lines, [
        [0],
      ]);
      expect((await store().read('59'))!.lines, [
        [59],
      ]);
    });

    test('a broken file is an empty one', () async {
      File('${root.path}/word_times.json').writeAsStringSync('{"songs": 3');
      expect(await store().read('a'), isNull);
      await store().write(
        'a',
        const WordTimes([
          [1],
        ]),
      );
      expect(await store().read('a'), isNotNull);
    });
  });

  group('language packs', () {
    test('are listed once, with a download each', () {
      expect(
        wordTimingPacks.map((pack) => pack.id).toSet().length,
        wordTimingPacks.length,
      );
      final codes = [for (final pack in wordTimingPacks) ...pack.languages];
      expect(codes.toSet().length, codes.length);
      for (final pack in wordTimingPacks) {
        expect(pack.checksum, matches(RegExp(r'^[0-9a-f]{64}$')));
        expect(pack.size, inInclusiveRange(25000000, 45000000));
        expect(pack.url.scheme, 'https');
      }
      // Every language has a name of its own, not its code.
      for (final code in codes) {
        expect(wordTimingLanguageName(code), isNot(code), reason: code);
        expect(wordTimingEnglishName(code), isNot(code), reason: code);
      }
    });

    test('are found from the words of a song', () {
      String? packOf(String line) =>
          guessWordTimingLanguage(List.filled(8, line))?.pack.id;
      for (final (language, line) in [
        ('en', 'I will be waiting for you when the morning comes'),
        ('es', 'No puedo vivir sin ti porque todo es para nosotros'),
        ('id', 'Aku tidak bisa hidup tanpa kamu yang di sana'),
        ('ja', 'あなたのことを忘れない夜の歌'),
        ('ko', '너를 기다리는 이 밤이 길어요'),
        ('hi', 'मैं तुम्हारे बिना नहीं रह सकता'),
        ('ru', 'Я буду ждать тебя, когда придёт рассвет'),
        ('pl', 'Nie wiem już gdy jest mnie tylko ty i wszystko'),
        ('ka', 'მე შენ გარეშე ცხოვრება არ შემიძლია'),
      ]) {
        expect(packOf(line), wordTimingPackFor(language)?.id, reason: language);
      }
      expect(guessWordTimingLanguage(['La la la', 'Oh oh']), isNull);
    });
  });

  group('download', () {
    late Directory root;
    late WordTimingPackStore store;
    final model = utf8.encode('a model that hears words ' * 400);
    final packed = gzip.encode(model);
    final pack = WordTimingPack(
      'example',
      const ['en'],
      packed.length,
      '${sha256.convert(packed)}',
    );
    setUp(() {
      root = Directory.systemTemp.createTempSync('word-packs');
      store = WordTimingPackStore(root: () async => root);
    });
    tearDown(() => root.deleteSync(recursive: true));

    List<String> files() => [
      for (final entry in root.listSync(recursive: true))
        if (entry is File) entry.uri.pathSegments.last,
    ];

    test('unpacks a language and tells how much has come', () async {
      final heard = <int>[];
      await store.download(
        pack,
        MockClient.streaming((request, _) async {
          expect(request.url, pack.url);
          return http.StreamedResponse(
            Stream.fromIterable([packed.sublist(0, 40), packed.sublist(40)]),
            200,
          );
        }),
        heard.add,
      );
      expect((await store.file(pack)).readAsBytesSync(), model);
      expect(heard, [40, packed.length]);
      expect(files(), ['example.tzf']);
      await store.remove(pack);
      expect(files(), isEmpty);
    });

    test('keeps nothing of a wrong, short or refused file', () async {
      final other = gzip.encode(utf8.encode('something else ' * 400));
      for (final (reason, body, status) in [
        ('wrong', other, 200),
        ('short', packed.sublist(0, packed.length - 20), 200),
        ('long', [...packed, 0, 0, 0], 200),
        ('refused', packed, 404),
      ]) {
        await expectLater(
          store.download(
            pack,
            MockClient((_) async => http.Response.bytes(body, status)),
            (_) {},
          ),
          throwsA(anything),
          reason: reason,
        );
        expect(files(), isEmpty, reason: reason);
      }
    });
  });
}
