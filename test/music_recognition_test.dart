import 'dart:async';
import 'dart:math' show max;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/recognized_song.dart';
import 'package:mornye/models/song_shape.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/music_recognition_provider.dart';
import 'package:mornye/screens/music_recognition_screen.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart'
    show placePath, softPath;
import 'package:mornye/screens/recognition/recognition_route.dart';
import 'package:mornye/screens/recognition/recognition_stage.dart';
import 'package:mornye/screens/recognition/recognition_view.dart';
import 'package:mornye/services/music_recognition.dart';
import 'package:mornye/services/music_recognition_library.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/painted_objects.dart';
import 'support/tooltip_finder.dart';

RecognizedSong song({
  String key = '1',
  String title = 'Song',
  String artist = 'Artist',
  String? coverUrl,
  String? isrc,
  int minute = 0,
}) => RecognizedSong(
  key: key,
  title: title,
  artist: artist,
  coverUrl: coverUrl,
  isrc: isrc,
  recognizedAt: DateTime.utc(2026, 1, 1, 0, minute),
);

class FakeMicrophone implements RecognitionMicrophone {
  FakeMicrophone({this.access = MicrophoneAccess.granted});

  MicrophoneAccess access;
  bool failStart = false;

  /// Windows tells blocked access only here.
  bool blocksStart = false;
  int asks = 0;
  StreamController<Uint8List>? audio;
  int stops = 0;
  bool settingsOpened = false;

  /// Sends [seconds] of a loud 16 kHz mono signal.
  void feed(int seconds) {
    // A stopped recorder hears nothing more.
    if (audio!.isClosed) return;
    for (var i = 0; i < seconds; i++) {
      final chunk = Uint8List(recognitionBytesPerSecond);
      for (var byte = 1; byte < chunk.length; byte += 2) {
        chunk[byte] = byte % 4 == 1 ? 0x40 : 0xC0;
      }
      audio!.add(chunk);
    }
  }

  @override
  Future<bool> hasAccess() async => access == MicrophoneAccess.granted;

  @override
  Future<MicrophoneAccess> requestAccess() async {
    asks++;
    return access;
  }

  @override
  Future<Stream<Uint8List>> start() async {
    if (failStart) throw StateError('busy');
    if (blocksStart) throw const MicrophoneBlocked();
    audio = StreamController<Uint8List>();
    return audio!.stream;
  }

  @override
  Future<void> stop() async {
    stops++;
    unawaited(audio?.close());
  }

  @override
  bool canOpenSettings = true;

  @override
  Future<void> openSettings() async => settingsOpened = true;

  @override
  Future<void> dispose() async {}
}

class FakeRecognizer implements MusicRecognizer {
  final requests = <(int, String, Completer<RecognitionResponse>)>[];
  final cancelled = <String>[];

  void reply(RecognitionResponse response) {
    final pending = requests.lastWhere((request) => !request.$3.isCompleted);
    pending.$3.complete(response);
  }

  List<int> get sentSeconds => [
    for (final request in requests) request.$1 ~/ recognitionBytesPerSecond,
  ];

  @override
  Future<RecognitionResponse> recognize(
    Uint8List pcm, {
    required String requestId,
  }) {
    final reply = Completer<RecognitionResponse>();
    requests.add((pcm.length, requestId, reply));
    return reply.future;
  }

  @override
  Future<void> cancel(String requestId) async => cancelled.add(requestId);
}

class FakeLibrary implements RecognitionLibrary {
  FakeLibrary({this.isrcs = const {}, this.songs = const {}});

  final Map<String, String> isrcs;
  final Map<String, String> songs;
  final lookups = <String>[];

  RecognitionLibraryMatch _match(String path) =>
      RecognitionLibraryMatch(path: path, title: 't', artist: 'a');

  @override
  Future<RecognitionLibraryMatch?> byIsrc(String isrc) async {
    lookups.add('isrc:$isrc');
    final path = isrcs[isrc];
    return path == null ? null : _match(path);
  }

  @override
  Future<RecognitionLibraryMatch?> byTitleArtist(
    String title,
    String artist,
  ) async {
    lookups.add('$title|$artist');
    final path = songs['${title.toLowerCase()}|${artist.toLowerCase()}'];
    return path == null ? null : _match(path);
  }
}

const miss = RecognitionMissed(RecognitionMiss.noMatch);
const quiet = RecognitionMissed(RecognitionMiss.quiet);

/// Answers only when told to.
class _SlowLibrary extends FakeLibrary {
  final answer = Completer<RecognitionLibraryMatch?>();

  @override
  Future<RecognitionLibraryMatch?> byTitleArtist(String title, String artist) =>
      answer.future;
}

/// Changes in level that do not cross a checkpoint or change the words.
Future<void> _levels(WidgetTester tester, FakeMicrophone mic) async {
  const length = recognitionBytesPerSecond ~/ 8;
  for (var i = 0; i < 6; i++) {
    mic.audio!.add(Uint8List(length)..fillRange(0, length, i.isEven ? 30 : 60));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  group('native response', () {
    test('maps every status and never trusts a malformed song', () {
      final now = DateTime.utc(2026, 10, 26);
      final matched = parseRecognitionResponse({
        'status': 'match',
        'song': {
          'key': '644597356',
          'title': ' Kill Bill ',
          'artist': 'SZA',
          'album': 'SOS',
          'cover_url': 'https://example.com/hq.jpg',
          'release': '2022',
          'genre': 'R&B/Soul',
          'label': 'Top Dawg',
          'isrc': 'USRC12204584',
          'web_url': 'javascript:alert(1)',
          'lyrics': 'never kept',
        },
      }, now: now);
      final found = (matched as RecognitionMatched).song;
      expect(found.title, 'Kill Bill');
      expect(found.album, 'SOS');
      expect(found.coverUrl, 'https://example.com/hq.jpg');
      expect(found.webUrl, isNull);
      expect(found.recognizedAt, now);
      expect(found.toJson().containsKey('lyrics'), isFalse);

      RecognitionResponse parse(Object? status) =>
          parseRecognitionResponse({'status': status});
      expect(
        (parse('no_match') as RecognitionMissed).miss,
        RecognitionMiss.noMatch,
      );
      expect((parse('quiet') as RecognitionMissed).miss, RecognitionMiss.quiet);
      expect(
        (parse('too_short') as RecognitionMissed).miss,
        RecognitionMiss.tooShort,
      );
      for (final (status, failure) in [
        ('rate_limited', RecognitionFailure.rateLimited),
        ('network', RecognitionFailure.network),
        ('unavailable', RecognitionFailure.unavailable),
        ('something new', RecognitionFailure.unavailable),
        (null, RecognitionFailure.unavailable),
      ]) {
        expect((parse(status) as RecognitionFailed).failure, failure);
      }
      expect(
        parseRecognitionResponse({
          'status': 'match',
          'song': {'title': 'No artist'},
        }),
        isA<RecognitionFailed>(),
      );
    });

    test('history entries survive a round trip', () {
      final original = RecognizedSong(
        key: '7',
        title: 'Title',
        artist: 'Artist',
        album: 'Album',
        coverUrl: 'https://example.com/c.jpg',
        release: '1997',
        genre: 'Rock',
        label: 'Label',
        isrc: 'GBAYE9702004',
        webUrl: 'https://www.shazam.com/track/7',
        recognizedAt: DateTime.utc(2026, 10, 26, 12),
      );
      final copy = RecognizedSong.fromJson(original.toJson())!;
      expect(copy.toJson(), original.toJson());
      expect(RecognizedSong.fromJson({'title': 'x'}), isNull);
      expect(RecognizedSong.fromJson('nope'), isNull);
    });
  });

  group('history', () {
    test('keeps the newest first, one entry per song, up to the limit', () {
      var history = <RecognizedSong>[];
      history = addToRecognitionHistory(history, song(key: 'a'));
      history = addToRecognitionHistory(history, song(key: 'b'));
      history = addToRecognitionHistory(history, song(key: 'a', minute: 5));
      expect(history.map((entry) => entry.key), ['a', 'b']);
      expect(history.first.recognizedAt.minute, 5);

      // Without a track key, title, artist and ISRC identify the song.
      history = addToRecognitionHistory(
        history,
        song(key: '', title: 'Song', artist: 'Band', isrc: 'X1'),
      );
      history = addToRecognitionHistory(
        history,
        song(key: '', title: 'SONG', artist: 'band', isrc: 'x1'),
      );
      history = addToRecognitionHistory(
        history,
        song(key: '', title: 'Song', artist: 'Band', isrc: 'X2'),
      );
      expect(history, hasLength(4));

      for (var i = 0; i < 150; i++) {
        history = addToRecognitionHistory(history, song(key: '$i'));
      }
      expect(history, hasLength(recognitionHistoryLimit));
      expect(history.first.key, '149');
      expect(history.last.key, '50');
    });

    test('persists across notifiers and clears', () async {
      SharedPreferences.setMockInitialValues({});
      final first = ProviderContainer();
      addTearDown(first.dispose);
      first.read(recognitionHistoryProvider);
      await first.read(recognitionHistoryProvider.notifier).add(song(key: 'a'));
      await first.read(recognitionHistoryProvider.notifier).add(song(key: 'b'));

      final second = ProviderContainer();
      addTearDown(second.dispose);
      second.read(recognitionHistoryProvider);
      await pumpEventQueue();
      expect(
        second.read(recognitionHistoryProvider).map((entry) => entry.key),
        ['b', 'a'],
      );
      await second.read(recognitionHistoryProvider.notifier).clear();
      expect(second.read(recognitionHistoryProvider), isEmpty);
      expect(
        (await SharedPreferences.getInstance()).getString(
          'music_recognition_history',
        ),
        isNull,
      );
    });
  });

  group('request details', () {
    test('time zone names come from the system or the offset', () {
      String zone({
        String? tz,
        String? link,
        Duration offset = Duration.zero,
      }) => deviceTimeZoneName(
        environment: {'TZ': ?tz},
        localtimeTarget: () => link,
        offset: offset,
      );
      expect(zone(tz: 'Europe/Paris'), 'Europe/Paris');
      expect(zone(tz: ':America/New_York'), 'America/New_York');
      expect(
        zone(tz: 'garbage', link: '/var/db/timezone/zoneinfo/Asia/Jakarta'),
        'Asia/Jakarta',
      );
      expect(zone(link: '/usr/share/zoneinfo/Etc/UTC'), 'Etc/UTC');
      expect(zone(offset: const Duration(hours: 7)), 'Etc/GMT-7');
      expect(zone(offset: const Duration(hours: -5)), 'Etc/GMT+5');
      expect(zone(offset: const Duration(hours: 5, minutes: 30)), 'UTC');
      expect(zone(), 'UTC');
    });

    test('level follows the PCM loudness', () {
      expect(pcmLevel(Uint8List(0)), 0);
      expect(pcmLevel(Uint8List(3200)), 0);
      final full = Uint8List(3200);
      for (var i = 0; i < full.length; i += 2) {
        full[i] = 0x00;
        full[i + 1] = 0x80; // -32768
      }
      expect(pcmLevel(full), closeTo(1, 1e-6));
      // A tenth of full scale is -20 dBFS.
      final quieter = ByteData(3200);
      for (var i = 0; i < 1600; i++) {
        quieter.setInt16(i * 2, i.isEven ? 3277 : -3277, Endian.little);
      }
      expect(pcmLevel(quieter.buffer.asUint8List()), closeTo(2 / 3, 0.01));
    });
  });

  group('library match', () {
    test('lookup pairs loosen the title and artist', () {
      expect(
        recognitionLookupPairs(
          'Lies (feat. Lana Del Rey)',
          'Zach Bryan & Lana Del Rey',
        ),
        [
          ('Lies (feat. Lana Del Rey)', 'Zach Bryan & Lana Del Rey'),
          ('Lies', 'Zach Bryan & Lana Del Rey'),
          ('Lies (feat. Lana Del Rey)', 'Zach Bryan'),
          ('Lies', 'Zach Bryan'),
        ],
      );
      expect(recognitionLookupPairs('Song', 'Solo'), [('Song', 'Solo')]);
      expect(recognitionLookupPairs('Track ft. Guest', 'Main x Other'), [
        ('Track ft. Guest', 'Main x Other'),
        ('Track', 'Main x Other'),
        ('Track ft. Guest', 'Main'),
        ('Track', 'Main'),
      ]);
    });

    test('ISRC wins, then title and artist, else nothing', () async {
      final byIsrc = FakeLibrary(
        isrcs: {'USRC1': '/isrc.flac'},
        songs: {'song|artist': '/title.flac'},
      );
      expect(
        (await findRecognizedSong(song(isrc: 'usrc1'), byIsrc))?.path,
        '/isrc.flac',
      );
      expect(byIsrc.lookups, ['isrc:USRC1']);

      final byTitle = FakeLibrary(songs: {'lies|zach bryan': '/lies.flac'});
      final found = await findRecognizedSong(
        song(
          title: 'Lies (feat. Lana Del Rey)',
          artist: 'Zach Bryan & Lana Del Rey',
          isrc: 'USX',
        ),
        byTitle,
      );
      expect(found?.path, '/lies.flac');
      expect(byTitle.lookups.first, 'isrc:USX');

      expect(await findRecognizedSong(song(), FakeLibrary()), isNull);
    });
  });

  group('listening', () {
    late FakeMicrophone mic;
    late FakeRecognizer recognizer;
    late ProviderContainer container;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      mic = FakeMicrophone();
      recognizer = FakeRecognizer();
      container = ProviderContainer(
        overrides: [
          recognitionMicrophoneProvider.overrideWithValue(mic),
          musicRecognizerProvider.overrideWithValue(recognizer),
        ],
      );
      container.listen(musicRecognitionProvider, (_, _) {});
    });

    tearDown(() => container.dispose());

    MusicRecognitionState state() => container.read(musicRecognitionProvider);
    MusicRecognitionController controller() =>
        container.read(musicRecognitionProvider.notifier);

    // Widget tests run in fake time, where only the tester flushes work.
    Future<void> Function() flush = pumpEventQueue;

    Future<void> listen() async {
      await controller().start();
      await flush();
    }

    Future<void> feed(int seconds) async {
      mic.feed(seconds);
      await flush();
    }

    Future<void> reply(RecognitionResponse response) async {
      recognizer.reply(response);
      await flush();
    }

    test('asks after 4, 8 and 12 seconds and stops at the match', () async {
      await listen();
      expect(state().phase, RecognitionPhase.listening);
      await feed(3);
      expect(recognizer.requests, isEmpty);
      expect(state().progress, closeTo(0.25, 1e-9));
      expect(state().level, greaterThan(0.5));
      await feed(1);
      expect(recognizer.sentSeconds, [4]);
      await reply(miss);
      await feed(4);
      expect(recognizer.sentSeconds, [4, 8]);
      await reply(miss);
      await feed(4);
      // Twelve seconds is the whole listen: the microphone turns off.
      expect(recognizer.sentSeconds, [4, 8, 12]);
      expect(mic.stops, 1);
      expect(state().phase, RecognitionPhase.processing);
      await reply(RecognitionMatched(song(key: 'found')));
      expect(state().phase, RecognitionPhase.result);
      expect(state().song?.key, 'found');
      await pumpEventQueue();
      expect(container.read(recognitionHistoryProvider).single.key, 'found');
    });

    test('an early match turns the microphone off at once', () async {
      await listen();
      await feed(4);
      await reply(RecognitionMatched(song()));
      expect(state().phase, RecognitionPhase.result);
      expect(mic.stops, 1);
      await feed(4);
      expect(recognizer.requests, hasLength(1));
    });

    test('audio heard during a request goes into the next one', () async {
      await listen();
      await feed(4);
      await feed(5);
      expect(recognizer.sentSeconds, [4]);
      await reply(miss);
      expect(recognizer.sentSeconds, [4, 9]);
    });

    test('no match after the whole listen', () async {
      await listen();
      for (var i = 0; i < 3; i++) {
        await feed(4);
        await reply(miss);
      }
      expect(state().phase, RecognitionPhase.noMatch);
      expect(mic.stops, 1);
    });

    test('a quiet room is not enough audio', () async {
      await listen();
      for (var i = 0; i < 3; i++) {
        await feed(4);
        await reply(quiet);
      }
      expect(state().phase, RecognitionPhase.failed);
      expect(state().failure, RecognitionFailure.notEnoughAudio);
    });

    test('a failed request ends with its kind', () async {
      await listen();
      await feed(4);
      await reply(const RecognitionFailed(RecognitionFailure.rateLimited));
      expect(state().phase, RecognitionPhase.failed);
      expect(state().failure, RecognitionFailure.rateLimited);
      expect(mic.stops, 1);
    });

    test('what was heard can be sent again after a failed request', () async {
      await listen();
      await feed(5);
      await reply(const RecognitionFailed(RecognitionFailure.network));
      expect(state().canSendAgain, isTrue);
      expect(state().shape!.petals, isNotEmpty);

      controller().sendAgain();
      await flush();
      expect(state().phase, RecognitionPhase.processing);
      expect(recognizer.sentSeconds, [4, 5]);
      expect(mic.stops, 1);
      controller().sendAgain();
      await flush();
      expect(recognizer.requests, hasLength(2));

      // No match for the whole of it: there is nothing left to try.
      await reply(miss);
      expect(state().phase, RecognitionPhase.noMatch);
      expect(state().canSendAgain, isFalse);
    });

    test(
      'access that is only refused at the start points to settings',
      () async {
        mic.blocksStart = true;
        await listen();
        expect(state().phase, RecognitionPhase.permissionDenied);
        expect(state().canOpenSettings, isTrue);
        mic
          ..blocksStart = false
          ..failStart = true;
        await listen();
        expect(state().failure, RecognitionFailure.microphone);
      },
    );

    test('there is nothing to send again without a sound', () async {
      await listen();
      await feed(4);
      await reply(const RecognitionFailed(RecognitionFailure.network));
      await controller().cancel();
      controller().sendAgain();
      await flush();
      expect(state().phase, RecognitionPhase.idle);
      expect(recognizer.requests, hasLength(1));

      mic.failStart = true;
      await listen();
      expect(state().canSendAgain, isFalse);
    });

    test('the history keeps the shape a song drew', () async {
      await listen();
      await feed(4);
      final shape = state().shape!;
      expect(shape.petals.length, greaterThan(1));
      await reply(RecognitionMatched(song(key: 'found')));
      expect(state().song!.shape!.toJson(), shape.toJson());
      expect(
        container.read(recognitionHistoryProvider).single.shape!.toJson(),
        shape.toJson(),
      );
      // The next song starts with a new drawing.
      await listen();
      expect(state().shape, isNull);
    });

    test('cancel stops the microphone and the request', () async {
      await listen();
      await feed(5);
      expect(recognizer.requests, hasLength(1));
      await controller().cancel();
      expect(state().phase, RecognitionPhase.idle);
      expect(mic.stops, 1);
      expect(recognizer.cancelled, [recognizer.requests.single.$2]);
      // A late answer changes nothing.
      await reply(RecognitionMatched(song()));
      expect(state().phase, RecognitionPhase.idle);
      expect(container.read(recognitionHistoryProvider), isEmpty);
    });

    test('closing the screen releases the microphone', () async {
      await listen();
      await feed(2);
      container.dispose();
      await pumpEventQueue();
      expect(mic.stops, 1);
    });

    test('denied access offers settings only when blocked', () async {
      mic.access = MicrophoneAccess.denied;
      await listen();
      expect(state().phase, RecognitionPhase.permissionDenied);
      expect(state().canOpenSettings, isFalse);
      expect(mic.audio, isNull);

      mic.access = MicrophoneAccess.blocked;
      await listen();
      expect(state().canOpenSettings, isTrue);
      await controller().openSettings();
      expect(mic.settingsOpened, isTrue);
    });

    test('the question for the microphone waits for the page', () async {
      mic.access = MicrophoneAccess.denied;
      final opened = Completer<void>();
      unawaited(controller().start(opened: opened.future));
      await pumpEventQueue();
      expect(state().phase, RecognitionPhase.listening);
      expect(mic.asks, 0);
      opened.complete();
      await pumpEventQueue();
      expect(mic.asks, 1);
      expect(state().phase, RecognitionPhase.permissionDenied);

      // With access there is nothing to ask, so it listens meanwhile.
      mic.access = MicrophoneAccess.granted;
      unawaited(controller().start(opened: Completer<void>().future));
      await pumpEventQueue();
      expect(mic.audio, isNotNull);
    });

    test('a microphone that does not start is reported', () async {
      mic.failStart = true;
      await listen();
      expect(state().phase, RecognitionPhase.failed);
      expect(state().failure, RecognitionFailure.microphone);
    });

    test('history songs can be shown while idle', () async {
      controller().show(song(key: 'old'));
      expect(state().phase, RecognitionPhase.result);
      expect(state().song?.key, 'old');
    });

    testWidgets('a stalled microphone ends after the time limit', (
      tester,
    ) async {
      flush = () async {
        for (var i = 0; i < 20; i++) {
          await tester.pump();
        }
      };
      addTearDown(() => flush = pumpEventQueue);
      await listen();
      await feed(2);
      await tester.pump(MusicRecognitionController.listenTimeout);
      await flush();
      expect(mic.stops, 1);
      expect(recognizer.sentSeconds, [2]);
      await reply(const RecognitionMissed(RecognitionMiss.tooShort));
      expect(state().failure, RecognitionFailure.notEnoughAudio);

      mic.stops = 0;
      await listen();
      await tester.pump(MusicRecognitionController.listenTimeout);
      await flush();
      expect(mic.stops, 1);
      expect(state().failure, RecognitionFailure.microphone);
    });
  });

  group('screen', () {
    for (final (style, reduceMotion) in [
      ('material', false),
      ('mornye', false),
      ('material', true),
    ]) {
      final name = '$style${reduceMotion ? ', reduced motion' : ''}';

      Future<(FakeMicrophone, FakeRecognizer, List<String?>)> open(
        WidgetTester tester, {
        RecognitionLibrary? library,
        bool builtInPlayer = true,
        bool listens = false,
      }) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = const Size(393, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final mic = FakeMicrophone();
        final recognizer = FakeRecognizer();
        final popped = <String?>[];
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              recognitionMicrophoneProvider.overrideWithValue(mic),
              musicRecognizerProvider.overrideWithValue(recognizer),
              recognitionLibraryProvider.overrideWithValue(
                library ?? FakeLibrary(),
              ),
              playbackPlayingProvider.overrideWith((ref) => false),
              extensionProvider.overrideWith(SearchExtension.new),
              if (!builtInPlayer)
                playerUiEnabledProvider.overrideWithValue(false),
            ],
            child: MaterialApp(
              theme: style == 'mornye'
                  ? MornyeTheme.build(Brightness.light)
                  : ThemeData(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: MediaQuery(
                data: MediaQueryData(
                  size: const Size(393, 1400),
                  disableAnimations: reduceMotion,
                ),
                child: Builder(
                  builder: (context) => TextButton(
                    onPressed: () async => popped.add(
                      await Navigator.of(context).push<String>(
                        MaterialPageRoute(
                          builder: (_) =>
                              MusicRecognitionScreen(listenOnOpen: listens),
                        ),
                      ),
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        if (listens) return (mic, recognizer, popped);
        await settle(tester);
        return (mic, recognizer, popped);
      }

      if (style == 'mornye') {
        testWidgets('opens on Listening, with no word of the start', (
          tester,
        ) async {
          await open(tester, listens: true);
          for (var i = 0; i < 20; i++) {
            await tester.pump(const Duration(milliseconds: 16));
            expect(find.text("What's playing?"), findsNothing);
          }
          expect(find.text('Listening…'), findsOneWidget);
          await tester.tap(find.text('Cancel'));
          await settle(tester);
          expect(find.text("What's playing?"), findsOneWidget);
        });

        testWidgets('the list glides to its place under a new state', (
          tester,
        ) async {
          final (mic, recognizer, _) = await open(tester);
          final container = ProviderScope.containerOf(
            tester.element(find.byType(MusicRecognitionScreen)),
          );
          await container.read(recognitionHistoryProvider.notifier).add(song());
          await tester.tap(find.bySemanticsLabel('Start listening'));
          await settle(tester);
          for (var i = 0; i < 2; i++) {
            mic.feed(4);
            await settle(tester);
            recognizer.reply(miss);
            await settle(tester);
          }
          mic.feed(4);
          await settle(tester);
          double top() =>
              tester.getTopLeft(find.text('Recently Identified')).dy;
          final from = top();
          recognizer.reply(miss);
          var last = from;
          var step = 0.0;
          for (var i = 0; i < 60; i++) {
            await tester.pump(const Duration(milliseconds: 16));
            step = max(step, (top() - last).abs());
            last = top();
          }
          expect(find.text('No match found'), findsOneWidget);
          expect((last - from).abs(), greaterThan(20));
          expect(step, lessThan((last - from).abs() * .5));
        });

        testWidgets('the main button comes in once it is known what it does', (
          tester,
        ) async {
          final library = _SlowLibrary();
          final (mic, recognizer, _) = await open(tester, library: library);
          await tester.tap(find.bySemanticsLabel('Start listening'));
          await settle(tester);
          mic.feed(4);
          await settle(tester);
          recognizer.reply(RecognitionMatched(song()));
          await settle(tester);
          double shown(String label) => tester
              .widget<AnimatedOpacity>(
                find
                    .ancestor(
                      of: find.text(label),
                      matching: find.byType(AnimatedOpacity),
                    )
                    .first,
              )
              .opacity;
          expect(shown('Search in Mornye'), 0);
          library.answer.complete(
            const RecognitionLibraryMatch(
              path: '/m.flac',
              title: 't',
              artist: 'a',
            ),
          );
          await settle(tester);
          expect(find.text('Search in Mornye'), findsNothing);
          expect(shown('Play in Mornye'), 1);
        });
      }

      if (style == 'mornye') {
        testWidgets('desktop levels leave the page alone ($name)', (
          tester,
        ) async {
          debugDesktopPlatformOverride = true;
          addTearDown(() => debugDesktopPlatformOverride = null);
          final (mic, _, _) = await open(tester);
          await tester.tap(find.bySemanticsLabel('Start listening'));
          await settle(tester);
          final built = await builtWidgets(() => _levels(tester, mic));
          expect(
            built.where((type) => type == MusicRecognitionScreen),
            isEmpty,
          );
          final ring = tester.widget<AppProgressIndicator>(
            find.byType(AppProgressIndicator),
          );
          expect(ring.value, .75 / 12);
          expect(find.text('Listening…'), findsOneWidget);
          await tester.tap(find.text('Cancel'));
          await settle(tester);
          expect(mic.stops, 1);
        });
      }

      testWidgets('listens, then searches for an unknown song ($name)', (
        tester,
      ) async {
        final (mic, recognizer, popped) = await open(tester);
        expect(find.text("What's playing?"), findsOneWidget);
        expect(find.bySemanticsLabel('Start listening'), findsOneWidget);

        await tester.tap(find.bySemanticsLabel('Start listening'));
        await settle(tester);
        expect(find.text('Listening…'), findsOneWidget);
        expect(find.text('Cancel'), findsOneWidget);

        mic.feed(4);
        await settle(tester);
        recognizer.reply(
          RecognitionMatched(
            RecognizedSong(
              key: '9',
              title: 'Found Song',
              artist: 'Found Artist',
              album: 'Found Album',
              isrc: 'USX1',
              recognizedAt: DateTime.utc(2026),
            ),
          ),
        );
        await settle(tester);
        if (style == 'material') {
          // The cover comes first, then the title word by word.
          await settle(tester);
          await settle(tester);
          expect(
            find.bySemanticsLabel('Found Song by Found Artist'),
            findsOneWidget,
          );
          expect(find.byTooltip('Recently Identified'), findsOneWidget);
          expect(find.text('Not in your Library yet'), findsOneWidget);
        } else {
          expect(find.text('Found Song'), findsWidgets);
          expect(find.text('Recently Identified'), findsOneWidget);
        }
        expect(find.text('Found Album'), findsOneWidget);
        expect(find.text('Open in Shazam'), findsOneWidget);
        expect(mic.stops, 1);

        await tester.tap(find.text('Search in Mornye'));
        await settle(tester);
        expect(popped, ['Found Song Found Artist']);
        expect(tester.takeException(), isNull);
      });

      testWidgets('searching reads once and keeps Cancel still ($name)', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        final (mic, recognizer, _) = await open(tester);
        await tester.tap(find.bySemanticsLabel('Start listening'));
        await settle(tester);
        final cancel = tester.getRect(find.text('Cancel'));
        // Twelve seconds heard with no match closes the microphone.
        for (var i = 0; i < 2; i++) {
          mic.feed(4);
          await settle(tester);
          recognizer.reply(miss);
          await settle(tester);
        }
        mic.feed(4);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 32));
        expect(find.semantics.byLabel('Searching…'), findsOneWidget);
        expect(find.semantics.byLabel('Listening…'), findsNothing);
        await settle(tester);
        expect(find.text('Searching…'), findsOneWidget);
        expect(
          find.semantics.byLabel('Keep the music playing near your device.'),
          findsNothing,
        );
        // A phone keeps the message's room; Mornye closes it as before.
        final now = tester.getRect(find.text('Cancel'));
        expect((now.center - cancel.center).distance < .1, style == 'material');
        semantics.dispose();
      });

      testWidgets('offers to play a song from the library ($name)', (
        tester,
      ) async {
        final (mic, recognizer, _) = await open(
          tester,
          library: FakeLibrary(isrcs: {'USX1': '/music/song.flac'}),
        );
        await tester.tap(find.bySemanticsLabel('Start listening'));
        await settle(tester);
        mic.feed(4);
        await settle(tester);
        recognizer.reply(RecognitionMatched(song(isrc: 'USX1')));
        await settle(tester);
        expect(find.text('Play in Mornye'), findsOneWidget);
        expect(find.text('Search in Mornye'), findsNothing);
      });

      testWidgets('with another player the button only says Play ($name)', (
        tester,
      ) async {
        final (mic, recognizer, _) = await open(
          tester,
          library: FakeLibrary(isrcs: {'USX1': '/music/song.flac'}),
          builtInPlayer: false,
        );
        await tester.tap(find.bySemanticsLabel('Start listening'));
        await settle(tester);
        mic.feed(4);
        await settle(tester);
        recognizer.reply(RecognitionMatched(song(isrc: 'USX1')));
        await settle(tester);
        expect(find.text('Play'), findsOneWidget);
        expect(find.text('Play in Mornye'), findsNothing);
      });

      testWidgets('shows no match, then cancel returns to idle ($name)', (
        tester,
      ) async {
        final (mic, recognizer, _) = await open(tester);
        await tester.tap(find.bySemanticsLabel('Start listening'));
        await settle(tester);
        for (var i = 0; i < 3; i++) {
          mic.feed(4);
          await settle(tester);
          recognizer.reply(miss);
          await settle(tester);
        }
        expect(find.text('No match found'), findsOneWidget);

        await tester.tap(find.text('Try Again'));
        await settle(tester);
        expect(find.text('Listening…'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await settle(tester);
        expect(find.text("What's playing?"), findsOneWidget);
      });

      testWidgets('blocked access points to settings ($name)', (tester) async {
        final (mic, _, _) = await open(tester);
        mic.access = MicrophoneAccess.blocked;
        await tester.tap(find.bySemanticsLabel('Start listening'));
        await settle(tester);
        expect(find.text('Microphone access is off'), findsOneWidget);
        await tester.tap(find.text('Open Settings'));
        await settle(tester);
        expect(mic.settingsOpened, isTrue);

        // Coming back with access turned on listens instead of still
        // saying access is off.
        mic.access = MicrophoneAccess.granted;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await settle(tester);
        expect(find.text('Microphone access is off'), findsNothing);
        expect(find.text('Listening…'), findsOneWidget);
      });

      testWidgets('coming back without settings leaves access off ($name)', (
        tester,
      ) async {
        final (mic, _, _) = await open(tester);
        mic.access = MicrophoneAccess.blocked;
        await tester.tap(find.bySemanticsLabel('Start listening'));
        await settle(tester);
        mic.access = MicrophoneAccess.granted;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await settle(tester);
        expect(find.text('Microphone access is off'), findsOneWidget);
      });
    }

    testWidgets('a Mornye computer sets a calm centered state in small type', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final mic = FakeMicrophone();
      final recognizer = FakeRecognizer();
      final theme = MornyeTheme.build(Brightness.dark);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            recognitionMicrophoneProvider.overrideWithValue(mic),
            musicRecognizerProvider.overrideWithValue(recognizer),
            recognitionLibraryProvider.overrideWithValue(FakeLibrary()),
            playbackPlayingProvider.overrideWith((ref) => false),
          ],
          child: MaterialApp(
            theme: theme,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const MusicRecognitionScreen(listenOnOpen: false),
          ),
        ),
      );
      await settle(tester);
      // The window keeps its own gray instead of the black settings page.
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor ??
            Theme.of(
              tester.element(find.byType(Scaffold)),
            ).scaffoldBackgroundColor,
        theme.scaffoldBackgroundColor,
      );
      final title = tester.widget<Text>(find.text("What's playing?"));
      expect(title.style?.fontSize, 15);
      expect(
        tester.getSize(find.bySemanticsLabel('Start listening')).width,
        96,
      );

      await tester.tap(find.bySemanticsLabel('Start listening'));
      await settle(tester);
      mic.feed(4);
      await settle(tester);
      recognizer.reply(
        RecognitionMatched(
          RecognizedSong(
            key: '9',
            title: 'Found Song',
            artist: 'Found Artist',
            album: 'Found Album',
            recognizedAt: DateTime.utc(2026),
          ),
        ),
      );
      await settle(tester);
      expect(find.text('Search in Mornye'), findsOneWidget);
      // One line as an album page's actions: the capsule, then round
      // buttons named by their help tags.
      final shazam = findByTooltip('Open in Shazam');
      final again = findByTooltip('Listen Again');
      expect(shazam, findsOneWidget);
      expect(again, findsOneWidget);
      expect(find.text('Open in Shazam'), findsNothing);
      final line = tester.getCenter(find.text('Search in Mornye')).dy;
      expect(tester.getCenter(shazam).dy, moreOrLessEquals(line, epsilon: 1));
      expect(tester.getCenter(again).dy, moreOrLessEquals(line, epsilon: 1));
      expect(
        tester.getCenter(find.text('Search in Mornye')).dx,
        lessThan(tester.getCenter(shazam).dx),
      );
      expect(find.text('Found Album'), findsOneWidget);
      // Details and history sit on hairlines, not in filled groups.
      expect(find.byType(SettingsGroup), findsNothing);
      expect(find.byType(ListTile), findsNothing);
      expect(find.text('Recently Identified'), findsOneWidget);
      final history = tester.widget<Text>(find.text('Found Song').last);
      expect(history.style?.fontSize, 13);
      expect(tester.takeException(), isNull);
    });
  });

  group('moving page', () {
    testWidgets('each new beat replaces the previous outline at rest', (
      tester,
    ) async {
      const seat = (middle: Offset(155, 206), radius: 128.0);
      final stage = RecognitionStage()
        ..still = true
        ..hold(#microphone, () => seat)
        ..sit(#microphone)
        ..show(RecognitionLook.listening, Icons.mic);
      addTearDown(stage.dispose);
      for (final key in ['first', 'second', 'first']) {
        final shape = SongShape.fromKey(key);
        stage.hear(.8, shape, faint: false);
        stage.step(.05);
        final canvas = TestRecordingCanvas();
        stage.paintAhead(canvas, const ColorScheme.light());
        final draw = canvas.invocations.lastWhere(
          (call) => call.invocation.memberName == #drawPath,
        );
        final path = draw.invocation.positionalArguments.first as Path;
        final expected = placePath(
          softPath(shape.radii),
          seat.middle.dx,
          seat.middle.dy,
          seat.radius,
        );
        expect(path.getBounds(), expected.getBounds());
        expect(
          path.computeMetrics().single.length,
          closeTo(expected.computeMetrics().single.length, .01),
        );
        expect(stage.isMoving, isFalse);
      }
    });

    testWidgets('the microphone paints its shape without rebuilding the page', (
      tester,
    ) async {
      final page = _MovingPage(tester);
      await page.open(listens: true);
      final ahead = page.paint(true);
      final behind = page.paint(false);
      late List<Type> built;
      final painted = await paintedObjects(() async {
        built = await builtWidgets(() => _levels(tester, page.mic));
      });
      expect(built.where((type) => type == RecognitionView), isEmpty);
      expect(painted, isNot(contains(behind)));
      expect(painted, contains(ahead));
      expect(find.text('Listening…'), findsOneWidget);
      await page.hear(4);
      expect(find.text('Still listening…'), findsOneWidget);
      await page.back();
      expect(page.mic.stops, 1);
    });

    for (final (tier, still) in [
      (MaterialMotionTier.flagship, true),
      (MaterialMotionTier.low, false),
      (MaterialMotionTier.mid, false),
      (MaterialMotionTier.high, false),
    ]) {
      final name = still ? 'reduced motion' : tier.name;
      testWidgets('the shape and the match can come to rest ($name)', (
        tester,
      ) async {
        final page = _MovingPage(tester);
        await page.open(listens: true, tier: tier, still: still);
        expect(page.stage.isMoving, isFalse);
        await page.hear(4);
        await page.reply(RecognitionMatched(song()));
        expect(find.bySemanticsLabel('Song by Artist'), findsOneWidget);
        if (!still && tier.atLeast(MaterialMotionTier.high)) {
          expect(page.stage.isMoving, isTrue);
          for (var i = 0; i < 5; i++) {
            await page.wait();
          }
        }
        expect(page.stage.isMoving, isFalse);
        final clock = page.stage.clock;
        await tester.pump(const Duration(seconds: 1));
        expect(page.stage.clock, clock);
        await page.tap(find.text('Listen Again'));
        expect(page.phase, RecognitionPhase.listening);
        await page.back();
      });
    }

    for (final tier in [MaterialMotionTier.low, MaterialMotionTier.mid]) {
      testWidgets('a late cover paints on the settled match (${tier.name})', (
        tester,
      ) async {
        final page = _MovingPage(tester);
        await page.open(listens: true, tier: tier);
        await page.hear(4);
        final uri = 'file:///late-${tier.name}.png';
        final width = tester.view.physicalSize.shortestSide.round();
        final provider = coverImageProvider(uri, cacheWidth: width)!;
        final key = await provider.obtainKey(ImageConfiguration.empty);
        final cover = Completer<ImageInfo>();
        final cache = PaintingBinding.instance.imageCache;
        cache.putIfAbsent(
          key,
          () => OneFrameImageStreamCompleter(cover.future),
        );
        addTearDown(() => cache.evict(key));
        final image = (await tester.runAsync(() => createTestImage()))!;
        addTearDown(image.dispose);

        await page.reply(RecognitionMatched(song(coverUrl: uri)));
        await page.wait();
        final stage = page.stage;
        expect(stage.song!.art.ready, isFalse);
        expect(stage.isMoving, isFalse);
        final ahead = page.paint(true);
        final painted = await paintedObjects(() async {
          cover.complete(ImageInfo(image: image.clone()));
          await tester.pump();
          await tester.pump();
        });
        expect(stage.song!.art.picture, isNotNull);
        expect(painted, contains(ahead));
        final clock = stage.clock;
        await tester.pump(const Duration(seconds: 1));
        expect(stage.clock, clock);
        await page.back();
      });
    }

    testWidgets('a steady turn rests between decorative frames', (
      tester,
    ) async {
      final visible = ValueNotifier(true);
      addTearDown(visible.dispose);
      final page = _MovingPage(tester);
      await page.open(tier: MaterialMotionTier.high, visible: visible);
      final ahead = page.paint(true);
      final before = page.stage.shapeTurn;
      final painted = await paintedObjects(() async {
        for (var i = 0; i < 24; i++) {
          await tester.pump(const Duration(milliseconds: 8));
        }
      });
      final frames = painted.where((object) => object == ahead).length;
      expect(frames, inInclusiveRange(4, 7));
      expect(page.stage.shapeTurn, greaterThan(before));
      expect(DecorativePhase.debugClockRunning, isTrue);
      visible.value = false;
      await tester.pump();
      expect(DecorativePhase.debugClockRunning, isFalse);
      visible.value = true;
      await page.wait();
      await page.tap(find.bySemanticsLabel('Start listening'));
      expect(page.phase, RecognitionPhase.listening);
      expect(DecorativePhase.debugClockRunning, isFalse);
      await page.back();
    });

    testWidgets('a covered microphone keeps the answer until it can show it', (
      tester,
    ) async {
      final visible = ValueNotifier(true);
      addTearDown(visible.dispose);
      final page = _MovingPage(tester);
      await page.open(listens: true, visible: visible);
      await page.hear(4);
      visible.value = false;
      await tester.pump();
      final clock = page.stage.clock;
      await page.reply(RecognitionMatched(song()));
      expect(page.phase, RecognitionPhase.result);
      expect(page.stage.clock, clock);
      visible.value = true;
      await page.wait();
      expect(find.bySemanticsLabel('Song by Artist'), findsOneWidget);
      expect(page.stage.clock, greaterThan(clock));
      await page.back();
    });

    testWidgets('quiet samples leave a still microphone at rest', (
      tester,
    ) async {
      final page = _MovingPage(tester);
      await page.open(listens: true, still: true);
      final ahead = page.paint(true);
      final painted = await paintedObjects(() async {
        for (var i = 0; i < 6; i++) {
          page.mic.audio!.add(Uint8List(recognitionBytesPerSecond ~/ 8));
          await tester.pump(const Duration(milliseconds: 50));
        }
      });
      expect(painted, isNot(contains(ahead)));
      expect(page.phase, RecognitionPhase.listening);
      await page.back();
    });

    for (final still in [false, true]) {
      final name = still ? ', reduced motion' : '';

      testWidgets('back goes from a song to the list, the start and out$name', (
        tester,
      ) async {
        final page = _MovingPage(tester);
        await page.open(history: _heard(9), still: still);
        expect(find.text("What's playing?"), findsOneWidget);
        // The row holds what fits; the list holds them all, by day.
        expect(find.text('Heard 2'), findsOneWidget);
        expect(find.text('Heard 3'), findsNothing);

        await page.tap(find.text('Show all'));
        expect(find.text('Today'), findsOneWidget);
        expect(find.text('Yesterday'), findsOneWidget);
        expect(find.text("What's playing?"), findsNothing);
        await tester.scrollUntilVisible(
          find.text('Heard 7'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await page.wait();
        final place = tester.getCenter(find.text('Heard 7'));

        await page.tap(find.text('Heard 7'));
        expect(find.bySemanticsLabel('Heard 7 by Artist 7'), findsOneWidget);
        expect(find.text('Today'), findsNothing);

        await page.back();
        expect(tester.getCenter(find.text('Heard 7')), place);
        await page.back();
        expect(find.text("What's playing?"), findsOneWidget);
        expect(page.popped, isEmpty);
        await page.back();
        expect(page.popped, [null]);
        expect(find.byType(MusicRecognitionScreen), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('a lost connection keeps the sound to send again$name', (
        tester,
      ) async {
        final page = _MovingPage(tester);
        await page.open(listens: true, still: still);
        await page.hear(4);
        await page.reply(const RecognitionFailed(RecognitionFailure.network));
        expect(find.text('No connection'), findsOneWidget);
        expect(find.text('Listen Again'), findsOneWidget);

        await page.tap(find.text('Send Again'));
        expect(find.text('Searching…'), findsOneWidget);
        expect(page.mic.stops, 1);
        await page.reply(RecognitionMatched(song()));
        expect(find.bySemanticsLabel('Song by Artist'), findsOneWidget);
        expect(find.text('Search in Mornye'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('music that is hard to hear asks to move closer', (
      tester,
    ) async {
      final page = _MovingPage(tester);
      await page.open(listens: true);
      expect(find.text('Listening…'), findsOneWidget);
      page.mic.audio!.add(Uint8List(recognitionBytesPerSecond * 3));
      await page.wait();
      expect(find.text('Move closer'), findsOneWidget);
      page.mic.feed(1);
      await page.wait();
      expect(find.text('Listening…'), findsOneWidget);
      expect(find.text('Much better. Stay here.'), findsOneWidget);
      await page.back();
      expect(page.mic.stops, 1);
      expect(page.phase, RecognitionPhase.idle);
    });

    testWidgets('without an extension that searches, Shazam comes first', (
      tester,
    ) async {
      final page = _MovingPage(tester);
      await page.open(listens: true, searches: false);
      await page.hear(4);
      await page.reply(RecognitionMatched(song()));
      expect(find.text('Saved in Recently Identified'), findsOneWidget);
      expect(find.text('Search in Mornye'), findsNothing);
      expect(find.text('Get extensions'), findsOneWidget);
      expect(
        tester.getSize(find.text('Open in Shazam')).height,
        greaterThan(0),
      );
      expect(
        tester.getCenter(find.text('Open in Shazam')).dy,
        lessThan(tester.getCenter(find.text('Get extensions')).dy),
      );
    });

    testWidgets('the song can be listened for again', (tester) async {
      final page = _MovingPage(tester);
      await page.open(listens: true);
      await page.hear(4);
      await page.reply(RecognitionMatched(song()));
      await page.tap(find.text('Listen Again'));
      expect(find.text('Listening…'), findsOneWidget);
      expect(find.bySemanticsLabel('Song by Artist'), findsNothing);
      expect(page.phase, RecognitionPhase.listening);
      await page.tap(find.text('Cancel'));
      expect(find.text("What's playing?"), findsOneWidget);
    });

    testWidgets('both old buttons and the corner fade when it listens again', (
      tester,
    ) async {
      final page = _MovingPage(tester);
      await page.open(history: _heard(3), listens: true);
      for (var i = 0; i < 3; i++) {
        await page.hear(4);
        await page.reply(miss);
      }
      final old = find.text('Try Again');
      final before = tester.getCenter(old);
      await tester.tap(old);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      // Nothing cuts the upper button off while it fades.
      expect(tester.getCenter(old), within(distance: 1, from: before));
      final stack = find.ancestor(of: old, matching: find.byType(Stack)).first;
      expect(tester.widget<Stack>(stack).clipBehavior, Clip.none);
      final corner = tester
          .widget<FadeTransition>(
            find
                .ancestor(
                  of: findByTooltip('Recently Identified'),
                  matching: find.byType(FadeTransition),
                )
                .first,
          )
          .opacity
          .value;
      expect(corner, inExclusiveRange(0, 1));
      await page.wait();
      expect(old, findsNothing);
      expect(findByTooltip('Recently Identified'), findsNothing);
    });

    testWidgets('an emptied list leads back to the start', (tester) async {
      final page = _MovingPage(tester);
      await page.open(history: _heard(5));
      await page.tap(find.text('Show all'));
      await page.tap(findByTooltip('Clear identified songs'));
      await page.tap(find.text('Clear').last);
      expect(find.text("What's playing?"), findsOneWidget);
      expect(find.text('Recently Identified'), findsNothing);
      expect(page.container.read(recognitionHistoryProvider), isEmpty);
    });

    testWidgets('a second request keeps the page that is open', (tester) async {
      final page = _MovingPage(tester);
      await page.open();
      final context = tester.element(find.byType(MusicRecognitionScreen));
      expect(await openMusicRecognition(context), isNull);
      await page.wait();
      expect(find.byType(MusicRecognitionScreen), findsOneWidget);
    });

    for (final (name, size, scale) in [
      ('a small phone with large type', const Size(320, 568), 2.0),
      ('a phone on its side', const Size(740, 340), 1.0),
      ('a tablet', const Size(1180, 820), 1.0),
    ]) {
      testWidgets('every page fits $name', (tester) async {
        final page = _MovingPage(tester);
        await page.open(history: _heard(9), size: size, textScale: scale);
        expect(tester.takeException(), isNull);
        await page.tap(find.text('Show all'));
        expect(tester.takeException(), isNull);
        await page.back();
        await page.tap(find.bySemanticsLabel('Start listening'));
        expect(tester.takeException(), isNull);
        await page.hear(4);
        await page.reply(const RecognitionFailed(RecognitionFailure.network));
        expect(tester.takeException(), isNull);
        await page.tap(find.text('Send Again'));
        await page.reply(
          RecognitionMatched(
            song(
              title: 'A long title that needs more than a single line',
              artist: 'One Artist, Another Artist and a Third Artist',
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        await page.tap(find.text('Search in Mornye'));
        expect(page.popped.single, startsWith('A long title'));
        expect(tester.takeException(), isNull);
      });
    }
  });
}

/// Identify Song on a phone in the Material style, opened from a button.
class _MovingPage {
  _MovingPage(this.tester);

  final WidgetTester tester;
  final mic = FakeMicrophone();
  final recognizer = FakeRecognizer();
  final popped = <String?>[];
  late final ProviderContainer container;

  Future<void> open({
    List<RecognizedSong> history = const [],
    RecognitionLibrary? library,
    bool searches = true,
    bool listens = false,
    bool still = false,
    MaterialMotionTier tier = MaterialMotionTier.flagship,
    ValueNotifier<bool>? visible,
    double textScale = 1,
    Size size = const Size(393, 852),
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    container = ProviderContainer(
      overrides: [
        recognitionMicrophoneProvider.overrideWithValue(mic),
        musicRecognizerProvider.overrideWithValue(recognizer),
        recognitionLibraryProvider.overrideWithValue(library ?? FakeLibrary()),
        playbackPlayingProvider.overrideWith((ref) => false),
        extensionProvider.overrideWith(
          () => SearchExtension(searches: searches),
        ),
      ],
    );
    addTearDown(container.dispose);
    for (final song in history.reversed) {
      unawaited(container.read(recognitionHistoryProvider.notifier).add(song));
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: ThemeData(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: still,
              textScaler: TextScaler.linear(textScale),
            ),
            child: MaterialMotionScope(
              tier: tier,
              child: visible == null
                  ? child!
                  : ValueListenableBuilder(
                      valueListenable: visible,
                      child: child,
                      builder: (context, shown, child) =>
                          TickerMode(enabled: shown, child: child!),
                    ),
            ),
          ),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topRight,
              child: Builder(
                builder: (context) => IconButton(
                  icon: const Icon(Icons.mic),
                  onPressed: () async => popped.add(
                    await openMusicRecognition(
                      context,
                      listenOnOpen: listens,
                      from: context,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tap(find.byIcon(Icons.mic));
  }

  Future<void> tap(Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await wait();
  }

  /// Longer than any move of the page.
  Future<void> wait() async {
    for (var i = 0; i < 25; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> hear(int seconds) async {
    mic.feed(seconds);
    await wait();
  }

  Future<void> reply(RecognitionResponse response) async {
    recognizer.reply(response);
    await wait();
  }

  Future<void> back() async {
    await tester.binding.handlePopRoute();
    await wait();
  }

  RecognitionPhase get phase => container.read(musicRecognitionProvider).phase;

  Finder _canvas(bool ahead) => find.byWidgetPredicate(
    (widget) =>
        widget is CustomPaint &&
        widget.painter is RecognitionPainter &&
        (widget.painter! as RecognitionPainter).ahead == ahead,
  );

  RenderObject paint(bool ahead) => tester.renderObject(_canvas(ahead));

  RecognitionStage get stage =>
      (tester.widget<CustomPaint>(_canvas(true)).painter! as RecognitionPainter)
          .stage;
}

/// [count] songs, a day between each two.
List<RecognizedSong> _heard(int count) => [
  for (var i = 0; i < count; i++)
    RecognizedSong(
      key: 'k$i',
      title: 'Heard $i',
      artist: 'Artist $i',
      recognizedAt: DateTime.now().subtract(Duration(days: i)),
    ),
];

class SearchExtension extends ExtensionNotifier {
  SearchExtension({this.searches = true});

  final bool searches;

  @override
  ExtensionState build() => ExtensionState(
    isInitialized: true,
    extensions: searches ? _extensions : const [],
  );

  static const _extensions = [
    Extension(
      id: 'example',
      name: 'example',
      displayName: 'Example',
      version: '1.0.0',
      description: '',
      enabled: true,
      status: 'loaded',
      searchBehavior: SearchBehavior(enabled: true),
    ),
  ];
}

/// Pumps a fixed time; listening indicators animate without end.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
