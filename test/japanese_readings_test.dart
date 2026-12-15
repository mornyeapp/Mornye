import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/lyrics_romanization.dart';
import 'package:mornye/services/romanization/japanese.dart';
import 'package:mornye/services/romanization/text_romanizer.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/lyrics_parser.dart';

import 'support/japanese_readings_mock.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late JapaneseReadingLoader loader;
  final requests = <List<String>>[];
  setUp(() {
    requests.clear();
    loader = JapaneseReadingLoader(
      enabled: true,
      cacheDirectory: Directory.systemTemp,
    );
    mockJapaneseReadings((lines) {
      requests.add(lines);
      return {
        '君の名前': ['君', 'キミ', 'の', ' ノ', '名前', ' ナマエ'],
        '歌っている': ['歌っ', 'ウタッ', 'て', 'テ', 'いる', 'イル'],
        '一人': ['一人', 'ヒトリ'],
        'お客様へ': ['お客様', 'オキャクサマ', 'へ', ' エ'],
        '君の引っ越し': ['君', 'キミ', 'の', ' ノ', '引っ越し', ' ヒッコシ'],
        '君と Hello！': [
          '君',
          'キミ',
          'と',
          ' ト',
          ' ',
          ' ',
          'Hello',
          'Hello',
          '！',
          '！',
        ],
        '謎の': ['謎', '謎', 'の', ' ノ'],
      };
    });
  });

  LyricLine timed(int start, List<String> words) => LyricLine(
    time: Duration(seconds: start),
    text: words.join(),
    words: [
      for (var i = 0; i < words.length; i++)
        LyricWord(
          text: words[i],
          time: Duration(seconds: start + i),
          end: Duration(seconds: start + i + 1),
        ),
    ],
  );

  ParsedLyrics song(List<LyricLine> lines) => ParsedLyrics(
    synced: true,
    wordSynced: lines.any((line) => line.hasWordTiming),
    lines: lines,
    plainText: lines.map((line) => line.text).join('\n'),
  );

  test(
    'each repeated reading follows its own words and compound duration',
    () async {
      final lyrics = song([
        timed(1, ['君', 'の', '名前']),
        timed(10, ['君', 'の', '名', '前']),
        timed(20, ['歌', 'っ', 'て', 'いる']),
        timed(30, ['一', '人']),
      ]);
      final parts = await loadJapaneseReadings(loader, lyrics, const {});
      final shown = lyricsWithOfflineRomanization(lyrics, japanese: parts!);
      final lines = shown.lines;
      expect(lines.first.romanizationWords.map((w) => w.text), [
        'kimi',
        ' no',
        ' namae',
      ]);
      expect(lines[1].romanizationWords.last.time.inSeconds, 12);
      expect(lines[1].romanizationWords.last.end!.inSeconds, 14);
      expect(lines[2].romanization, 'utatteiru');
      expect(lines[2].romanizationWords.map((w) => w.text), [
        'uta',
        't',
        'te',
        'iru',
      ]);
      expect(lines[3].romanizationWords.single.text, 'hitori');
      expect(lines[3].romanizationWords.single.end!.inSeconds, 32);
      expect(
        lyricsWithRomanizedMainLines(shown).lines[1].text,
        'kimi no namae',
      );
    },
  );

  test(
    'uses Japanese timestamps even when embedded romaji disagrees',
    () async {
      final lyrics = LyricsParser.parse(
        '[x-romanized:1000:An unrelated reading]\n'
        '[00:01.000]v1:<00:01.000>君<00:01.300><00:01.500>の<00:01.700>'
        '<00:01.700>名前<00:02.300>',
      );
      final original = lyrics.lines.single;
      expect(original.romanizationWords, isEmpty);
      final parts = await loadJapaneseReadings(loader, lyrics, const {});
      final shown = lyricsWithOfflineRomanization(lyrics, japanese: parts!);
      final line = shown.lines.single;
      expect(original.romanization, 'An unrelated reading');
      expect(line.romanization, 'kimi no namae');
      expect(line.words, same(original.words));
      expect(line.romanizationWords.map((w) => w.text), [
        'kimi',
        ' no',
        ' namae',
      ]);
      expect(
        line.romanizationWords.map((w) => (w.time, w.end)),
        original.words.map((w) => (w.time, w.end)),
      );
      expect(
        lyricsWithRomanizedMainLines(shown).lines.single.text,
        'kimi no namae',
      );
    },
  );

  test('splits a compound at a matching small tsu for karaoke', () async {
    final line = timed(1, [
      '君の',
      '引っ',
      '越し',
    ]).withTranslation(null, romanization: 'Kimi no hikkoshi!');
    final lyrics = song([line]);
    final parts = await loadJapaneseReadings(loader, lyrics, const {});
    final shown = lyricsWithOfflineRomanization(lyrics, japanese: parts!);
    final words = shown.lines.single.romanizationWords;
    expect(words.map((w) => w.text), ['kimi no', ' hik', 'koshi']);
    expect(
      words.map((w) => (w.time, w.end)),
      line.words.map((w) => (w.time, w.end)),
    );
  });

  LyricLine supplied(int start, List<String> chunks, {String? text}) =>
      timed(start, ['君', 'の', '名前']).withTranslation(
        'Your name',
        romanization: text ?? chunks.join(),
        romanizationWords: timed(start, chunks).words,
      );

  test('skips the dictionary when all readings are usable', () async {
    final lyrics = song([
      supplied(1, ['「Kími ', 'no nāmae!」']),
      supplied(5, ['Hello ', '2U']),
      timed(10, ['そうだ。']).withTranslation(
        null,
        romanization: 'sou da.',
        romanizationWords: timed(10, ['sou da.']).words,
      ),
    ]);
    final parts = await loadJapaneseReadings(loader, lyrics, const {});
    expect(requests, isEmpty);
    expect(parts, isEmpty);
    expect(
      lyricsWithOfflineRomanization(lyrics, japanese: parts!),
      same(lyrics),
    );
  });

  test('repairs only incomplete repeats in one cached batch', () async {
    final good = supplied(1, ['Kimi no ', 'Namae!']);
    final lyrics = song([
      good,
      supplied(5, ['kimi no ', '名前']),
      supplied(9, ['kimi ', 'の namae']),
      supplied(13, ['キミ ', 'no namae']),
      supplied(17, ['kimi ', 'no'], text: 'kimi no namae'),
      supplied(21, ['kimi no namae']),
      timed(25, ['歌っ', 'て', 'いる']),
    ]);
    final parts = await loadJapaneseReadings(loader, lyrics, const {});
    expect(await loadJapaneseReadings(loader, lyrics, const {}), same(parts));
    expect(requests, [
      ['君の名前', '歌っている'],
    ]);
    final lines = lyricsWithOfflineRomanization(lyrics, japanese: parts!).lines;
    expect(lines.first, same(good));
    expect(lines.last.romanization, 'utatteiru');
    for (var i = 1; i < lines.length - 1; i++) {
      expect(lines[i].translation, 'Your name');
      expect(lines[i].romanization, 'kimi no namae');
      expect(
        lines[i].romanizationWords.map((w) => (w.time, w.end)),
        lyrics.lines[i].words.map((w) => (w.time, w.end)),
      );
    }
    expect(lyrics.lines[1].romanization, 'kimi no 名前');
  });

  test('rejects unreadable, backwards and out-of-range timings', () {
    expect(hasTimedRomaji(supplied(1, ['123', '...'])), isFalse);
    expect(hasTimedRomaji(supplied(1, ['kimi ', '  '])), isFalse);
    final source = timed(5, ['君', 'の', '名前']);
    final words = timed(5, ['ki', 'mi']).words;
    for (final broken in [
      words.reversed.toList(),
      timed(1, ['ki', 'mi']).words,
      timed(12, ['ki', 'mi']).words,
      [words.first, words.first],
      [LyricWord(time: words.first.time, end: words.first.time, text: 'ki')],
    ]) {
      expect(
        hasTimedRomaji(
          source.withTranslation(
            null,
            romanization: broken.map((w) => w.text).join(),
            romanizationWords: broken,
          ),
        ),
        isFalse,
      );
    }
  });

  test(
    'a failed reading leaves the original text and timings intact',
    () async {
      final line = timed(1, ['謎', 'の']).withTranslation(
        null,
        romanization: 'nazo の',
        romanizationWords: timed(1, ['nazo ', 'の']).words,
      );
      final lyrics = song([line]);
      final parts = await loadJapaneseReadings(loader, lyrics, const {});
      expect(requests, [
        ['謎の'],
      ]);
      expect(
        lyricsWithOfflineRomanization(lyrics, japanese: parts!),
        same(lyrics),
      );
    },
  );

  test(
    'preserves a separately timed honorific inside a dictionary token',
    () async {
      final lyrics = song([
        timed(3, [
          'お客',
          '様',
          'へ',
        ]).withTranslation(null, romanization: 'okyakusama e'),
      ]);
      final parts = await loadJapaneseReadings(loader, lyrics, const {});
      final shown = lyricsWithOfflineRomanization(lyrics, japanese: parts!);
      expect(shown.lines.single.romanizationWords.map((w) => w.text), [
        'okyaku',
        'sama',
        ' e',
      ]);
    },
  );

  test('only unresolved lines with no saved reading qualify for AI', () async {
    final lyrics = song(const [
      LyricLine(time: Duration.zero, text: '君と Hello！'),
      LyricLine(time: Duration.zero, text: '一人', romanization: 'solo'),
      LyricLine(time: Duration.zero, text: '謎の'),
      LyricLine(time: Duration.zero, text: '謎の', romanization: 'saved'),
    ]);
    final parts = await loadJapaneseReadings(loader, lyrics, const {});
    final shown = lyricsWithOfflineRomanization(lyrics, japanese: parts!);
    expect(shown.lines.map((line) => line.romanization), [
      'kimi to Hello!',
      'hitori',
      null,
      'saved',
    ]);
    expect(segmentsNeedingAiRomanization(lyrics, japanese: parts), {2});
  });

  test('malformed native rows leave other lines usable', () async {
    mockJapaneseReadings(
      (_) => {
        '君の名前': ['君', 'キミ', 'の', ' ノ', '名前', ' ナマエ'],
        '君と': ['君', null],
        '彼の': ['彼', 'カレ', 'の'],
        '私の': ['君', 'キミ', 'の', ' ノ'],
      },
    );
    final lyrics = song([
      timed(1, ['君', 'と']),
      timed(3, ['彼', 'の']),
      timed(5, ['私', 'の']),
      timed(7, ['君', 'の', '名前']),
    ]);
    final parts = await loadJapaneseReadings(loader, lyrics, const {});
    expect(parts!.keys, [3]);
    final shown = lyricsWithOfflineRomanization(lyrics, japanese: parts);
    expect(shown.lines.last.romanization, 'kimi no namae');
  });

  test('desktop enables the shared Japanese dictionary by default', () {
    final previous = debugDesktopPlatformOverride;
    addTearDown(() => debugDesktopPlatformOverride = previous);
    debugDesktopPlatformOverride = true;
    expect(JapaneseReadingLoader().enabled, isTrue);
  });

  test('skips other languages, Japanese readers and unsupported platforms', () {
    final chinese = song([
      timed(0, ['我爱你']),
    ]);
    final lyrics = song([
      timed(0, ['君の名前']),
    ]);
    expect(loadJapaneseReadings(loader, chinese, const {}), isNull);
    expect(loadJapaneseReadings(loader, lyrics, scriptsReadIn('ja')), isNull);
    expect(
      loadJapaneseReadings(
        JapaneseReadingLoader(enabled: false),
        lyrics,
        const {},
      ),
      isNull,
    );
  });

  test('missing dictionary leaves offline kana out of AI requests', () async {
    mockJapaneseReadings(null);
    final lyrics = song([
      timed(0, ['君の名前']),
      timed(4, ['ちょっと']),
    ]);
    final parts = await loadJapaneseReadings(loader, lyrics, const {});
    expect(parts, isEmpty);
    expect(
      lyricsWithOfflineRomanization(
        lyrics,
        japanese: parts!,
      ).lines.last.romanization,
      'chotto',
    );
    expect(segmentsNeedingAiRomanization(lyrics, japanese: parts), {0});
  });
}
