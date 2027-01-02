import 'dart:async';
import 'dart:convert';

import 'package:audio_service_platform_interface/audio_service_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/lyrics_output_offset_provider.dart';
import 'package:mornye/providers/song_lyrics_offset_provider.dart';
import 'package:mornye/services/lock_screen_lyrics.dart';
import 'package:mornye/services/lyrics_output.dart';
import 'package:mornye/services/lyrics_sidecar.dart';
import 'package:mornye/services/lyrics_translation.dart';
import 'package:mornye/services/romanization/text_romanizer.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

Duration _seconds(num seconds) =>
    Duration(microseconds: (seconds * Duration.microsecondsPerSecond).round());

LyricLine _line(num start, String text, {num? end, bool background = false}) =>
    LyricLine(
      time: _seconds(start),
      end: end == null ? null : _seconds(end),
      text: text,
      isBackground: background,
    );

/// The system's end of the session: each request in the order it arrived.
class _Os extends AudioServicePlatform {
  final requests = <Object>[];

  /// The titles the system was given, in order.
  List<String> get titles => [
    for (final request in requests)
      if (request case SetMediaItemRequest(:final mediaItem)) mediaItem.title,
  ];

  /// The artists the system was given, in order.
  List<String?> get artists => [
    for (final request in requests)
      if (request case SetMediaItemRequest(:final mediaItem)) mediaItem.artist,
  ];

  @override
  Future<void> setState(SetStateRequest request) async => requests.add(request);

  @override
  Future<void> setMediaItem(SetMediaItemRequest request) async =>
      requests.add(request);

  @override
  Future<void> stopService(StopServiceRequest request) async =>
      requests.add(request);
}

const _lyrics = {
  'music/a.flac':
      '[00:01.00]First line\n'
      '[00:04.00]Second line\n'
      '[00:20.00]\n'
      '[00:30.00]Third line',
  'music/b.flac': '[00:02.00]Another song',
  'music/d.flac':
      '[00:01.00]青い空\n'
      '[x-romanized:1000:Aoi sora]\n'
      '[x-translated:1000:Blue sky]\n'
      '[00:05.00]雲\n'
      '[x-translated:5000:Clouds]',
  'content://library/c.flac': '[00:01.00]From a picked folder',
};

class _Sidecar extends LyricsSidecarStore {
  _Sidecar(this.text);

  final String text;

  @override
  Future<String?> read(String source) async => text;
}

SetMediaItemRequest _item(String id, String title, {String? source}) =>
    SetMediaItemRequest(
      mediaItem: MediaItemMessage(
        id: id,
        title: title,
        artist: 'Artist',
        extras: {'source': source ?? 'music/$id.flac'},
      ),
    );

SetStateRequest _state(DateTime at, {bool playing = true, num position = 0}) =>
    SetStateRequest(
      state: PlaybackStateMessage(
        processingState: AudioProcessingStateMessage.ready,
        playing: playing,
        updatePosition: _seconds(position),
        updateTime: at,
      ),
    );

/// A session over [os] with lyrics for [_lyrics], at the test's fake time.
class _Harness {
  _Harness(
    this.tester, {
    this.restatePosition = false,
    this.storedOffsets,
    this.outputChanges,
    this.carAudioActive,
    this.fillVersions,
  });

  final WidgetTester tester;
  final bool restatePosition;
  int reads = 0;
  final pending = <String, Future<String>>{};
  LyricsSidecarStore? lrcFile;
  LyricsSidecarStore? sidecar;
  late PlayerMetadataController metadata;

  /// True reads the offsets the app stores; otherwise lyrics are in sync.
  final bool? storedOffsets;

  /// Tells the session the audio output changed.
  final Listenable? outputChanges;
  final bool Function()? carAudioActive;

  /// Adds the versions the song was saved without.
  final LyricVersionFiller? fillVersions;
  final os = _Os();
  final _lockScreen = StreamController<bool>.broadcast(sync: true);
  final _screenOn = StreamController<bool>.broadcast(sync: true);

  /// What the player widget is given of the line.
  final widget = ValueNotifier<PlacedLyricLine?>(null);

  late final session = LockScreenLyrics(
    os,
    widgetLine: widget,
    lockScreen: () => _lockScreen.stream,
    screenOn: () => _screenOn.stream,
    metadata: () => metadata = PlayerMetadataController(
      readMetadata: (path) async {
        reads++;
        return {'lyrics': await pending[path] ?? _lyrics[path] ?? ''};
      },
      parseLyrics: (raw) async => LyricsParser.parse(raw),
      lrcFile: lrcFile,
      sidecar: sidecar,
    ),
    lyricsOffset: storedOffsets == true ? null : (_) async => Duration.zero,
    outputChanges: outputChanges,
    carAudioActive: carAudioActive,
    fillVersions: fillVersions,
    restatePosition: restatePosition,
    now: () => now,
  );

  DateTime get now => tester.binding.clock.now();

  Future<void> flush() => tester.pump();

  Future<void> elapse(num seconds) => tester.pump(_seconds(seconds));

  Future<void> lock(bool showing) {
    _lockScreen.add(showing);
    return flush();
  }

  /// Turns the display on or off.
  Future<void> screen(bool on) {
    _screenOn.add(on);
    return flush();
  }

  /// Plays [id] from the start.
  Future<void> play(String id, String title, {String? source}) {
    session.setMediaItem(_item(id, title, source: source));
    session.setState(_state(now));
    return flush();
  }

  /// Turns the session off and lets its last change go out.
  Future<void> close() async {
    session.enabled = false;
    await elapse(1);
    await _lockScreen.close();
    await _screenOn.close();
  }
}

void main() {
  const original = LockScreenLyricsPreference.original;
  const romanization = LockScreenLyricsPreference.romanization;
  const translation = LockScreenLyricsPreference.translation;

  group('LockScreenLyricTimeline', () {
    for (final (choice, expected) in [
      (original, ['雨', '雪', '風', '空', '海']),
      (romanization, ['雨', 'Yuki', '風', 'Sora', '海']),
      (translation, ['雨', '雪', 'Wind', 'Sky', '海']),
    ]) {
      test('selects $choice independently for every line', () {
        final timeline = LockScreenLyricTimeline([
          _line(1, '雨'),
          _line(2, '雪').withTranslation(null, romanization: 'Yuki'),
          _line(3, '風').withTranslation('Wind'),
          _line(4, '空').withTranslation('Sky', romanization: ' Sora '),
          _line(5, '海').withTranslation(' \n ', romanization: ''),
        ], preference: choice);
        expect([
          for (var i = 1; i <= 5; i++) timeline.at(_seconds(i)).line,
        ], expected);
      });
    }

    test('alternatives leave simultaneous leads, echoes and breaks alone', () {
      final timeline = LockScreenLyricTimeline([
        _line(1, '月').withTranslation('Moon 🌙'),
        _line(1, '星').withTranslation('Stars'),
        _line(2, '声', background: true).withTranslation('Voice'),
        _line(3, ' ').withTranslation('Ignore'),
        _line(8, '光').withTranslation('Light'),
      ], preference: translation);
      expect(timeline.at(_seconds(2)), (line: 'Moon 🌙', next: _seconds(3)));
      expect(timeline.at(_seconds(4)), (line: null, next: _seconds(8)));
      expect(timeline.at(_seconds(8)).line, 'Light');
    });

    test('splits each saved text by its own words inside the original bounds', () {
      final lyrics = LyricsParser.parse(
        '[00:01.00]<00:01.00>朝<00:09.00>\n'
        '[x-romanized:1000:Asa no hikari sora ni afureru]\n'
        '[x-romanized-words:1000:<00:01.00>Asa no hikari <00:03.00>sora ni afureru<00:06.00>]\n'
        '[x-translated:1000:Morning light fills the sky]\n'
        '[x-translated-words:1000:<00:01.00>Morning light <00:06.00>fills the sky<00:11.00>]',
      );
      for (final (choice, first, second, split) in [
        (romanization, 'Asa no hikari', 'sora ni afureru', 3.5),
        (translation, 'Morning light', 'fills the sky', 6.5),
      ]) {
        final timeline = LockScreenLyricTimeline(
          lyrics.lines,
          offset: _seconds(0.5),
          preference: choice,
        );
        expect(timeline.at(_seconds(1)).line, isNull);
        expect(timeline.at(_seconds(1.5)), (
          line: first,
          next: _seconds(split),
        ));
        expect(timeline.at(_seconds(split)), (
          line: second,
          next: _seconds(9.5),
        ));
        expect(timeline.at(_seconds(9.5)).line, isNull);
      }
      expect(lyrics.lines.single.text, '朝');
    });

    test(
      'untimed text uses the source word end but never its word positions',
      () {
        final line = LyricLine(
          time: _seconds(1),
          text: 'Sunlight over the distant hill',
          words: [
            LyricWord(time: _seconds(1), text: 'Sunlight over '),
            LyricWord(
              time: _seconds(3),
              text: 'the distant hill',
              end: _seconds(9),
            ),
          ],
          romanization: '  ',
          translation: 'Morning light fills the sky',
        );
        final fallback = LockScreenLyricTimeline([
          line,
        ], preference: romanization);
        expect(fallback.at(_seconds(1)).next, _seconds(3));
        final translated = LockScreenLyricTimeline([
          line,
        ], preference: translation);
        expect(translated.at(_seconds(4)).line, 'Morning light');
        expect(translated.at(_seconds(6)), (
          line: 'fills the sky',
          next: _seconds(9),
        ));
        expect(translated.at(_seconds(9)).line, isNull);
      },
    );

    test('ignores saved word starts outside the lead line', () {
      final lyrics = LyricsParser.parse(
        '[00:01.00]朝\n'
        '[x-translated:1000:Morning light fills the sky]\n'
        '[x-translated-words:1000:<00:01.00>Morning light <00:12.00>fills the sky]\n'
        '[00:08.00]昼',
      );
      final timeline = LockScreenLyricTimeline(
        lyrics.lines,
        preference: translation,
      );
      expect(timeline.at(_seconds(1)).line, 'Morning light');
      expect(timeline.at(_seconds(5)).line, 'fills the sky');
      expect(timeline.at(_seconds(8)).line, '昼');
    });

    test('shows each lead line until the next one', () {
      final timeline = LockScreenLyricTimeline([
        _line(1, 'First'),
        _line(4, 'Second'),
        _line(4.5, 'Echo', background: true),
      ]);

      expect(timeline.at(_seconds(0.5)), (line: null, next: _seconds(1)));
      expect(timeline.at(_seconds(2)), (line: 'First', next: _seconds(4)));
      expect(timeline.at(_seconds(5)), (line: 'Second', next: null));
    });

    test('keeps the sung line over one timed with it', () {
      final timeline = LockScreenLyricTimeline(
        LyricsParser.parse(
          '[00:01.00]Sung line\n[00:01.00]Its translation\n'
          '[00:04.00]Next line\n[00:04.00]Next translation',
        ).lines,
      );

      expect(timeline.at(_seconds(2)), (line: 'Sung line', next: _seconds(4)));
      expect(timeline.at(_seconds(5)), (line: 'Next line', next: null));
    });

    test('shows no line in a break of three seconds or more', () {
      final timeline = LockScreenLyricTimeline([
        _line(1, 'First'),
        _line(5, ''),
        _line(6, 'Second'),
        _line(10, ''),
        _line(20, 'Third'),
      ]);

      // One second of silence keeps the line.
      expect(timeline.at(_seconds(5.5)).line, 'First');
      expect(timeline.at(_seconds(12)), (line: null, next: _seconds(20)));
      expect(timeline.at(_seconds(21)).line, 'Third');
    });

    test('ends a line at its known end, and after the last one', () {
      final timeline = LockScreenLyricTimeline([
        _line(1, 'First', end: 3),
        _line(10, 'Overlapping', end: 20),
        _line(12, 'Short', end: 13),
        _line(18, 'Last', end: 19),
      ]);

      expect(timeline.at(_seconds(5)), (line: null, next: _seconds(10)));
      // The longer line is still sung, so no break starts after the short.
      expect(timeline.at(_seconds(17)).line, 'Short');
      expect(timeline.at(_seconds(18.5)).line, 'Last');
      expect(timeline.at(_seconds(25)), (line: null, next: null));
    });

    test('follows the lyrics timing setting and tidies spacing', () {
      final timeline = LockScreenLyricTimeline([
        _line(1, '  Two\n words  '),
      ], offset: const Duration(milliseconds: 500));

      expect(timeline.at(_seconds(1.2)).line, isNull);
      expect(timeline.at(_seconds(1.6)).line, 'Two words');
    });

    const long = 'You got that long hair slicked back, white t-shirt';

    test('shows a long line in parts at a steady pace', () {
      final timeline = LockScreenLyricTimeline([
        _line(10, long, end: 16),
        _line(20, 'Next'),
      ]);

      // The second part starts 18 of 50 characters in, the third after the
      // comma, 37 characters in.
      expect(timeline.at(_seconds(11)), (
        line: 'You got that long',
        next: _seconds(12.16),
      ));
      expect(timeline.at(_seconds(13)).line, 'hair slicked back,');
      expect(timeline.at(_seconds(15)).line, 'white t-shirt');
      expect(timeline.at(_seconds(21)).line, 'Next');
    });

    test('starts each part with its first sung word', () {
      final words = long.split(' ');
      final timeline = LockScreenLyricTimeline([
        LyricLine(
          time: _seconds(10),
          end: _seconds(18),
          text: long,
          words: [
            for (final (index, word) in words.indexed)
              LyricWord(
                time: _seconds(10 + index * 0.9),
                end: _seconds(10.9 + index * 0.9),
                text: index + 1 < words.length ? '$word ' : word,
              ),
          ],
        ),
      ]);

      // "hair" is the fifth word, "white" the eighth.
      expect(timeline.at(_seconds(13.5)).line, 'You got that long');
      expect(timeline.at(_seconds(13.6)).line, 'hair slicked back,');
      expect(timeline.at(_seconds(16.2)).line, 'hair slicked back,');
      expect(timeline.at(_seconds(16.3)).line, 'white t-shirt');
    });

    test('paces a long line before a break no slower than singing', () {
      // The next line starts 30 s later; the parts keep 150 ms a character.
      final timeline = LockScreenLyricTimeline([
        _line(10, long),
        _line(40, 'After the break'),
      ]);

      expect(timeline.at(_seconds(14)).line, 'hair slicked back,');
      expect(timeline.at(_seconds(16)).line, 'white t-shirt');
    });

    test('keeps a line sung too fast to read in parts whole', () {
      final timeline = LockScreenLyricTimeline([_line(10, long, end: 12)]);

      expect(timeline.at(_seconds(11.9)).line, long);
    });

    test('cuts lines that fit and wide characters sensibly', () {
      expect(lyricPartCount('Short line', 24), 1);
      expect(lyricTextWidth('我们'), 4);
      // Chinese has no spaces; the comma is the natural place to cut.
      const chinese = '我们一起走过的那些日子，永远留在我的心里';
      expect(lyricPartCount(chinese, 24), 2);
      expect(lyricPartStarts(chinese, 2), [0, 12]);
    });
  });

  group('LockScreenLyrics', () {
    testWidgets('changes the current line without reading or searching again', (
      tester,
    ) async {
      final h = _Harness(tester);
      h.session
        ..inWidget = true
        ..inNotification = true
        ..enabled = true;
      await h.play('d', 'Song');
      await h.elapse(1.5);
      expect(h.os.titles.last, '青い空');
      h.session.preference = romanization;
      expect(h.os.titles.last, 'Aoi sora');
      expect(h.widget.value?.text, 'Aoi sora');
      h.session.preference = translation;
      await h.elapse(0.5);
      expect(h.os.titles.last, 'Blue sky');
      h.session.keepTitle = true;
      expect(h.os.titles.last, 'Song');
      expect(h.os.artists.last, 'Blue sky');
      expect(h.widget.value, (text: 'Blue sky', keepTitle: true));
      h.session.preference = original;
      await h.elapse(0.5);
      expect(h.os.artists.last, '青い空');
      // Only the last choice should reach the pending publish and next line.
      h.session.preference = romanization;
      h.session.preference = translation;
      await h.elapse(0.5);
      expect(h.os.artists.last, 'Blue sky');
      await h.elapse(2);
      expect(h.os.artists.last, 'Clouds');
      expect(h.widget.value?.text, 'Clouds');
      expect(h.reads, 1);
      await h.close();
    });

    testWidgets(
      'applies changes while hidden, after seeking and on re-enable',
      (tester) async {
        final h = _Harness(tester, restatePosition: true)
          ..session.enabled = true;
        await h.play('d', 'Song');
        await h.lock(true);
        await h.elapse(2);
        await h.lock(false);
        h.session.preference = romanization;
        await h.elapse(1);
        expect(h.os.titles.last, 'Song');
        await h.lock(true);
        expect(h.os.titles.last, 'Aoi sora');
        h.session.setState(_state(h.now, position: 6));
        await h.elapse(0.5);
        expect(h.os.titles.last, '雲');
        h.session.setState(_state(h.now, position: 2, playing: false));
        await h.elapse(0.5);
        expect(h.os.titles.last, 'Song');
        h.session.setState(_state(h.now, position: 2));
        await h.elapse(0.5);
        expect(h.os.titles.last, 'Aoi sora');
        h.session.enabled = false;
        await h.elapse(0.5);
        expect(h.os.titles.last, 'Song');
        h.session.enabled = true;
        await h.lock(true);
        await h.elapse(0.5); // The title was just restored on disable.
        expect(h.os.titles.last, 'Aoi sora');
        expect(h.widget.value, isNull);
        await h.close();
      },
    );

    testWidgets('uses LRC and saved MLRC, independent of unsaved player text', (
      tester,
    ) async {
      final h = _Harness(tester)
        ..lrcFile = _Sidecar(
          '[00:01.00]空\n[x-romanized:1000:Sora]\n[00:04.00]海',
        )
        ..sidecar = _Sidecar(
          '[x-mlrc:2]\n[00:01.00]空\n[x-translated:1000:Sky]',
        );
      h.session
        ..preference = romanization
        ..enabled = true;
      await h.lock(true);
      await h.play('sidecar', 'Song');
      await h.elapse(2);
      expect(h.os.titles.last, 'Sora');
      final file = h.metadata.lyrics;
      final shown = applyLyricsTranslation(
        file,
        LyricsTranslationSource.of(file),
        ['Draft sky', 'Draft sea'],
        romanizations: [null, 'Umi'],
      );
      expect(shown.lines.last.translation, 'Draft sea');
      expect(shown.lines.last.romanization, 'Umi');
      h.session.preference = translation;
      expect(h.os.titles.last, 'Sky');
      await h.elapse(2);
      expect(h.os.titles.last, '海');
      h.session.preference = romanization;
      await h.elapse(1);
      expect(h.os.titles.last, '海');
      expect(h.metadata.lyrics, same(file));
      // An item without a file cannot inherit the previous song's sidecar.
      await h.play('stream', 'Station', source: '');
      await h.elapse(2);
      expect(h.os.titles.last, 'Station');
      await h.close();
    });

    testWidgets('romanizes a song saved without romanization', (tester) async {
      final h = _Harness(tester, fillVersions: fillLyricVersions)
        ..lrcFile = _Sidecar('[00:01.00]ਦਿਲ\n[00:04.00]Hello\n[00:06.00]사랑해');
      h.session
        ..preference = romanization
        ..inNotification = true
        ..inWidget = true
        ..enabled = true;
      await h.play('sidecar', 'Song');
      await h.elapse(1.5);
      expect(h.os.titles, ['Song', 'dil']);
      expect(h.widget.value?.text, 'dil');
      await h.elapse(3);
      expect(h.os.titles.last, 'Hello');
      await h.elapse(2);
      expect(h.os.titles.last, 'saranghae');
      h.session.preference = original;
      await h.elapse(0.5);
      expect(h.os.titles.last, '사랑해');
      expect(h.reads, 1);
      await h.close();
    });

    testWidgets('never shows the original on the way to the version', (
      tester,
    ) async {
      final fills = <Completer<ParsedLyrics>>[];
      final h = _Harness(
        tester,
        fillVersions: (_, _) => (fills..add(Completer())).last.future,
      );
      ParsedLyrics sung(String text) => ParsedLyrics(
        synced: true,
        wordSynced: false,
        plainText: text,
        lines: [_line(1, '雲').withTranslation(text)],
      );
      h.session
        ..preference = translation
        ..inNotification = true
        ..enabled = true;
      await h.play('d', 'Song');
      await h.elapse(2);
      expect(h.os.titles, ['Song']);
      fills.single.complete(sung('First'));
      await h.elapse(0.5);
      expect(h.os.titles, ['Song', 'First']);

      // A newer translation replaces the line once it is there.
      h.session.versionsChanged();
      await h.elapse(0.5);
      expect(h.os.titles.last, 'First');
      h.session.versionsChanged();
      fills[2].complete(sung('Newest'));
      await h.elapse(0.5);
      fills[1].complete(sung('Late'));
      await h.elapse(0.5);
      expect(h.os.titles, ['Song', 'First', 'Newest']);

      // One for the song before is dropped, and a failure leaves the song's
      // own lyrics.
      h.session.versionsChanged();
      await h.play('a', 'Next');
      fills[3].complete(sung('Previous'));
      fills[4].completeError(StateError('no cache'));
      await h.elapse(1.5);
      expect(h.os.titles.last, 'First line');
      expect(h.os.titles, isNot(contains('Previous')));
      await h.close();
    });

    test('leaves lines the listener reads as they are', () async {
      final lyrics = LyricsParser.parse('[00:01.00]ਦਿਲ\n[00:04.00]사랑해');
      Future<List<String?>> romanized(Set<LyricsScript> readers) async {
        configureLockScreenLyrics(enabled: false, readerScripts: readers);
        final filled = await fillLyricVersions(lyrics, romanization);
        return [for (final line in filled.lines) line.romanization];
      }

      addTearDown(() => configureLockScreenLyrics(enabled: false));
      expect(await romanized(const {}), ['dil', 'saranghae']);
      expect(await romanized(const {LyricsScript.gurmukhi}), [
        null,
        'saranghae',
      ]);
      expect(await fillLyricVersions(lyrics, translation), same(lyrics));
    });

    testWidgets('a late previous song cannot replace the new choice', (
      tester,
    ) async {
      final lateFile = Completer<String>();
      final h = _Harness(tester)..pending['music/a.flac'] = lateFile.future;
      h.session.enabled = true;
      await h.lock(true);
      await h.play('a', 'Old');
      h.session.preference = translation;
      await h.play('d', 'New');
      await h.elapse(2);
      lateFile.complete(_lyrics['music/a.flac']);
      await h.elapse(1);
      expect(h.os.titles, ['Old', 'New', 'Blue sky']);
      await h.close();
    });

    testWidgets('shows the line being sung only while the lock screen shows', (
      tester,
    ) async {
      final h = _Harness(tester);
      h.session.enabled = true;
      await h.play('a', 'Song');
      expect(h.os.titles, ['Song']);

      await h.lock(true);
      await h.elapse(1);
      expect(h.os.titles.last, 'First line');
      await h.elapse(3);
      expect(h.os.titles.last, 'Second line');
      // The empty line at 20 s starts a ten-second break.
      await h.elapse(17);
      expect(h.os.titles.last, 'Song');
      await h.elapse(9);
      expect(h.os.titles.last, 'Third line');

      await h.lock(false);
      await h.elapse(0.5);
      expect(h.os.titles.last, 'Song');
      await h.close();
    });

    testWidgets('CarPlay keeps the artist while widget lyrics advance', (
      tester,
    ) async {
      final car = ValueNotifier(false);
      addTearDown(car.dispose);
      final h = _Harness(
        tester,
        restatePosition: true,
        outputChanges: car,
        carAudioActive: () => car.value,
      );
      h.session
        ..keepTitle = true
        ..inWidget = true
        ..enabled = true;
      await h.play('a', 'Song');
      await h.lock(true);
      await h.elapse(1);
      expect(h.os.artists.last, 'First line');
      car.value = true;
      await h.flush();
      expect(h.os.artists.last, 'Artist');
      final count = h.os.artists.length;
      await h.elapse(3);
      expect(h.widget.value?.text, 'Second line');
      expect(h.os.artists, hasLength(count));
      car.value = false;
      await h.flush();
      expect(h.os.artists.last, 'Second line');
      expect(h.os.titles.toSet(), {'Song'});
      await h.close();
    });

    testWidgets('CarPlay connected before play keeps the original title', (
      tester,
    ) async {
      final car = ValueNotifier(true);
      addTearDown(car.dispose);
      final h = _Harness(
        tester,
        restatePosition: true,
        outputChanges: car,
        carAudioActive: () => car.value,
      );
      h.session
        ..inNotification = true
        ..enabled = true;
      await h.play('a', 'Song');
      await h.lock(true);
      await h.elapse(2);
      expect(h.os.titles.toSet(), {'Song'});
      car.value = false;
      await h.flush();
      expect(h.os.titles.last, 'First line');
      await h.close();
    });

    testWidgets('with the title kept, the line takes the artist\'s place', (
      tester,
    ) async {
      final h = _Harness(tester);
      h.session
        ..keepTitle = true
        ..enabled = true;
      await h.play('a', 'Song');
      await h.lock(true);
      await h.elapse(1);
      expect(h.os.titles.last, 'Song');
      expect(h.os.artists.last, 'First line');
      // In a break the artist is back.
      await h.elapse(20);
      expect(h.os.artists.last, 'Artist');
      expect(h.os.titles.toSet(), {'Song'});

      // Changing the place moves a line on show.
      await h.elapse(9);
      expect(h.os.artists.last, 'Third line');
      h.session.keepTitle = false;
      await h.flush();
      expect(h.os.titles.last, 'Third line');
      expect(h.os.artists.last, 'Artist');
      await h.close();
    });

    testWidgets('in the notification, the line shows unlocked too', (
      tester,
    ) async {
      final h = _Harness(tester);
      h.session
        ..inNotification = true
        ..enabled = true;
      await h.play('a', 'Song');
      await h.elapse(1);
      expect(h.os.titles.last, 'First line');
      // Locking and unlocking change nothing of it.
      await h.lock(true);
      await h.lock(false);
      await h.elapse(3);
      expect(h.os.titles.last, 'Second line');
      expect(h.os.titles, ['Song', 'First line', 'Second line']);
      // The widget has its own switch.
      expect(h.widget.value, isNull);

      // Without the option the line is back to the lock screen alone.
      h.session.inNotification = false;
      await h.elapse(1);
      expect(h.os.titles.last, 'Song');
      await h.close();
    });

    testWidgets('the widget gets the line while the system keeps the title', (
      tester,
    ) async {
      final h = _Harness(tester);
      h.session
        ..inWidget = true
        ..enabled = true;
      await h.play('a', 'Song');
      await h.elapse(1);
      expect(h.widget.value, (text: 'First line', keepTitle: false));
      await h.elapse(3);
      expect(h.widget.value, (text: 'Second line', keepTitle: false));
      // Nothing more went to the system than the song itself.
      expect(h.os.titles, ['Song']);

      // The line the widget already shows reaches a lock screen at once.
      await h.elapse(1);
      await h.lock(true);
      expect(h.os.titles.last, 'Second line');
      await h.lock(false);
      await h.elapse(1);
      expect(h.os.titles.last, 'Song');
      expect(h.widget.value?.text, 'Second line');

      h.session.keepTitle = true;
      expect(h.widget.value, (text: 'Second line', keepTitle: true));

      // A break, a pause and another song all clear it.
      await h.elapse(16);
      expect(h.widget.value, isNull);
      await h.elapse(10);
      expect(h.widget.value?.text, 'Third line');
      h.session.setState(_state(h.now, playing: false, position: 31));
      await h.elapse(1);
      expect(h.widget.value, isNull);
      h.session.setState(_state(h.now, position: 31));
      await h.elapse(1);
      expect(h.widget.value?.text, 'Third line');
      await h.play('b', 'Other');
      expect(h.widget.value, isNull);
      await h.elapse(2);
      expect(h.widget.value?.text, 'Another song');

      h.session.inWidget = false;
      await h.elapse(1);
      expect(h.widget.value, isNull);
      await h.close();
    });

    testWidgets('the widget line rests while the display is off', (
      tester,
    ) async {
      final h = _Harness(tester);
      h.session
        ..inWidget = true
        ..enabled = true;
      await h.play('a', 'Song');
      await h.elapse(1);
      expect(h.widget.value?.text, 'First line');

      await h.screen(false);
      await h.elapse(1);
      expect(h.widget.value, isNull);
      // The song went on meanwhile: the line is the one sung now.
      await h.elapse(2);
      await h.screen(true);
      await h.elapse(1);
      expect(h.widget.value?.text, 'Second line');
      expect(h.os.titles, ['Song']);
      await h.close();
    });

    testWidgets('turning it off clears the widget and the notification', (
      tester,
    ) async {
      final h = _Harness(tester);
      h.session
        ..inNotification = true
        ..inWidget = true
        ..enabled = true;
      await h.play('a', 'Song');
      await h.elapse(1);
      expect(h.os.titles.last, 'First line');
      expect(h.widget.value?.text, 'First line');

      await h.close();
      expect(h.os.titles.last, 'Song');
      expect(h.widget.value, isNull);
    });

    testWidgets('keeps the title while off, paused, or for another song', (
      tester,
    ) async {
      final h = _Harness(tester);
      await h.play('a', 'Song');
      await h.lock(true);
      await h.elapse(2);
      expect(h.os.titles, everyElement('Song'));

      h.session.enabled = true;
      await h.lock(true);
      expect(h.os.titles.last, 'First line');

      h.session.setState(_state(h.now, playing: false, position: 2));
      await h.elapse(1);
      expect(h.os.titles.last, 'Song');

      h.session.setState(_state(h.now, position: 2));
      await h.flush();
      expect(h.os.titles.last, 'First line');

      // The next song shows its own title, never the last song's line.
      await h.play('b', 'Other');
      expect(h.os.titles.last, 'Other');
      await h.elapse(2);
      expect(h.os.titles.last, 'Another song');
      await h.close();
      expect(h.os.titles.last, 'Other');
    });

    testWidgets('times each song with the app-wide and its own offset', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        kLyricsOffsetKey: 500,
        kSongLyricsOffsetsKey: jsonEncode({
          songLyricsOffsetKey('Song', 'Artist'): [500, 1],
        }),
      });
      final h = _Harness(tester, storedOffsets: true)..session.enabled = true;
      await h.play('a', 'Song');
      await h.lock(true);
      // The first line at 1 s shows at 2 s: 0.5 s app-wide, 0.5 s its own.
      await h.elapse(1.5);
      expect(h.os.titles.last, 'Song');
      await h.elapse(0.6);
      expect(h.os.titles.last, 'First line');

      // Another song has only the app-wide offset: its line at 2 s shows at
      // 2.5 s.
      await h.play('b', 'Other');
      await h.elapse(2.2);
      expect(h.os.titles.last, 'Other');
      await h.elapse(0.4);
      expect(h.os.titles.last, 'Another song');
      await h.close();
    });

    testWidgets('times the lines for the output playing now and follows a '
        'change of output', (tester) async {
      SharedPreferences.setMockInitialValues({
        kLyricsOutputOffsetsKey: jsonEncode({
          lyricsOutputKey('bluetooth', 'Car Audio'): [
            1000,
            'bluetooth',
            'Car Audio',
          ],
        }),
      });
      final output = LyricsOutputWatcher.instance.current;
      output.value = const LyricsOutput('bluetooth', 'Car Audio');
      addTearDown(() => output.value = null);
      final h = _Harness(tester, storedOffsets: true, outputChanges: output)
        ..session.enabled = true;
      await h.play('a', 'Song');
      await h.lock(true);
      // The car's own second: the line at 1 s shows at 2 s.
      await h.elapse(1.5);
      expect(h.os.titles.last, 'Song');
      await h.elapse(0.6);
      expect(h.os.titles.last, 'First line');

      // On the speaker, which has none, the line at 4 s shows at 4 s.
      output.value = const LyricsOutput('speaker', 'Example Phone');
      await h.flush();
      await h.elapse(2);
      expect(h.os.titles.last, 'Second line');
      await h.close();
    });

    testWidgets('follows a timing changed while the line shows', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final h = _Harness(
        tester,
        storedOffsets: true,
        outputChanges: lyricsTimingSaves,
      )..session.enabled = true;
      await h.play('a', 'Song');
      await h.lock(true);
      await h.elapse(0.5);
      // The line at 1 s now shows at 2 s.
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container
          .read(songLyricsOffsetsProvider.notifier)
          .setOffsetMs(songLyricsOffsetKey('Song', 'Artist'), 1000);
      await h.flush();
      await h.elapse(1);
      expect(h.os.titles.last, 'Song');
      await h.elapse(0.6);
      expect(h.os.titles.last, 'First line');
      await h.close();
    });

    testWidgets('reads a song played straight from a picked folder', (
      tester,
    ) async {
      final h = _Harness(tester)..session.enabled = true;
      // Playback publishes no resolved copy of an SAF document it streams.
      await h.play('c', 'Song', source: 'content://library/c.flac');
      await h.lock(true);
      await h.elapse(1);
      expect(h.os.titles.last, 'From a picked folder');
      await h.close();
    });

    testWidgets('keeps the line when the same item is sent again', (
      tester,
    ) async {
      final h = _Harness(tester)..session.enabled = true;
      await h.play('a', 'Song');
      await h.lock(true);
      await h.elapse(1.5);
      expect(h.os.titles.last, 'First line');

      h.session.setMediaItem(_item('a', 'Song'));
      await h.flush();
      expect(h.os.titles.last, 'First line');
      await h.close();
      expect(h.os.titles.last, 'Song');
    });

    testWidgets('changes the title at most twice a second', (tester) async {
      final h = _Harness(tester)..session.enabled = true;
      await h.lock(true);
      h.session.setMediaItem(_item('a', 'Song'));
      h.session.setState(_state(h.now, position: 2));
      // The lyrics load, then the line waits out the title just sent.
      await h.flush();
      expect(h.os.titles, ['Song']);
      await h.elapse(0.5);
      expect(h.os.titles, ['Song', 'First line']);

      // Into the break and on to the next line, at once.
      h.session.setState(_state(h.now, position: 25));
      h.session.setState(_state(h.now, position: 5));
      await h.flush();
      expect(h.os.titles, ['Song', 'First line']);
      await h.elapse(0.5);
      expect(h.os.titles, ['Song', 'First line', 'Second line']);
      await h.close();
    });

    testWidgets('restates the position before each change for iOS', (
      tester,
    ) async {
      final h = _Harness(tester, restatePosition: true)..session.enabled = true;
      await h.play('a', 'Song');
      await h.lock(true);
      await h.elapse(1);

      final requests = h.os.requests;
      final item = requests.last as SetMediaItemRequest;
      expect(item.mediaItem.title, 'First line');
      expect(item.mediaItem.artist, 'Artist');
      final state = (requests[requests.length - 2] as SetStateRequest).state;
      expect(state.updateTime, h.now);
      expect(state.updatePosition, _seconds(1));
      expect(state.playing, isTrue);
      await h.close();
    });

    testWidgets('attaches lyric capsule extras and clears them on revert', (
      tester,
    ) async {
      final h = _Harness(tester)..session.enabled = true;
      await h.play('a', 'Song');
      await h.lock(true);
      await h.elapse(1);

      final lyricRequest = h.os.requests.last as SetMediaItemRequest;
      expect(lyricRequest.mediaItem.extras?['mornye_lyric_line'], 'First line');
      expect(lyricRequest.mediaItem.extras?['mornye_original_title'], 'Song');
      expect(
        lyricRequest.mediaItem.extras?['mornye_original_artist'],
        'Artist',
      );

      await h.close();
      final revertedRequest = h.os.requests.last as SetMediaItemRequest;
      expect(revertedRequest.mediaItem.title, 'Song');
      expect(
        revertedRequest.mediaItem.extras?.containsKey('mornye_lyric_line') ??
            false,
        isFalse,
      );
    });
  });
}
