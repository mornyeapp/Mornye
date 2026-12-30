import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/recognized_song.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/music_recognition_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/music_recognition_screen.dart';
import 'package:mornye/screens/recognition/mornye/identify_art.dart';
import 'package:mornye/screens/recognition/mornye/identify_controls.dart';
import 'package:mornye/screens/recognition/mornye/identify_route.dart';
import 'package:mornye/screens/recognition/mornye/identify_songs.dart';
import 'package:mornye/screens/recognition/mornye/mornye_identify.dart';
import 'package:mornye/screens/recognition/recognition_route.dart';
import 'package:mornye/services/music_recognition.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'music_recognition_test.dart'
    show FakeLibrary, FakeMicrophone, FakeRecognizer, SearchExtension, miss;
import 'support/fixed_settings.dart';

class _Playback extends PlaybackController {
  final played = <String>[];

  @override
  Future<void> playLocalPath({
    required String path,
    required String title,
    required String artist,
    String album = '',
    String? genre,
    String coverUrl = '',
    Duration? duration,
    int? bitDepth,
    int? sampleRate,
    int? bitrate,
    String? format,
    bool? explicit,
  }) async => played.add(path);
}

class _History extends RecognitionHistoryNotifier {
  _History(this.songs);

  final List<RecognizedSong> songs;

  @override
  List<RecognizedSong> build() => songs;

  @override
  Future<void> add(RecognizedSong song) async =>
      state = addToRecognitionHistory(state, song);

  @override
  Future<void> clear() async => state = const [];
}

RecognizedSong _song(int number, {String? title, String? artist}) =>
    RecognizedSong(
      key: '$number',
      title: title ?? 'Song $number',
      artist: artist ?? 'Artist $number',
      album: 'Album $number',
      release: '2024',
      isrc: 'XX$number',
      webUrl: 'https://www.shazam.com/track/$number',
      recognizedAt: DateTime.utc(2026, 1, 20 - number % 20),
    );

final _heard = [for (var i = 1; i <= 12; i++) _song(i)];

enum _Device {
  phone(Size(393, 852)),
  tablet(Size(1180, 820)),
  computer(Size(1280, 800));

  const _Device(this.size);

  final Size size;
}

/// A page with a microphone button, and Identify Song opened from it.
class _Page {
  _Page(this.tester);

  final WidgetTester tester;
  final mic = FakeMicrophone();
  final recognizer = FakeRecognizer();
  final playback = _Playback();
  final popped = <String?>[];
  final button = GlobalKey();
  final _root = GlobalKey<NavigatorState>();
  late BuildContext _context;

  static Future<_Page> pump(
    WidgetTester tester,
    _Device device, {
    Size? size,
    List<RecognizedSong>? history,
    FakeLibrary? library,
    double text = 1,
    bool still = false,
    bool rtl = false,
    bool searches = true,
  }) async {
    final page = _Page(tester);
    SharedPreferences.setMockInitialValues({});
    debugDesktopPlatformOverride = device == _Device.computer;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = size ?? device.size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          recognitionMicrophoneProvider.overrideWithValue(page.mic),
          musicRecognizerProvider.overrideWithValue(page.recognizer),
          recognitionLibraryProvider.overrideWithValue(
            library ?? FakeLibrary(),
          ),
          recognitionHistoryProvider.overrideWith(
            () => _History(history ?? _heard),
          ),
          extensionProvider.overrideWith(
            () => SearchExtension(searches: searches),
          ),
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          playbackPlayingProvider.overrideWith((ref) => false),
          playbackProvider.overrideWith(() => page.playback),
        ],
        child: MaterialApp(
          navigatorKey: page._root,
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: still,
              textScaler: TextScaler.linear(text),
            ),
            child: Directionality(
              textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              child: child!,
            ),
          ),
          home: Scaffold(
            body: Align(
              alignment: AlignmentDirectional.topEnd,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Builder(
                  builder: (context) {
                    page._context = context;
                    return IdentifyButtonLight(
                      child: IconButton(
                        key: page.button,
                        icon: const Icon(Icons.mic_none),
                        onPressed: page.request,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return page;
  }

  bool _listens = true;

  Future<void> request() async => popped.add(
    await openMusicRecognition(
      _context,
      listenOnOpen: _listens,
      from: button.currentContext,
    ),
  );

  Future<void> open({bool listens = true}) async {
    _listens = listens;
    await tester.tap(find.byKey(button));
    await settle();
  }

  Future<void> settle([int turns = 12]) async {
    for (var i = 0; i < turns; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(Finder finder) async {
    await tester.tap(finder);
    await settle();
  }

  /// Four seconds of music, and the answer to them.
  Future<void> hear(RecognitionResponse answer) async {
    mic.feed(4);
    await tester.pump();
    await tester.pump();
    recognizer.reply(answer);
    await settle();
  }

  Future<void> hearNothingKnown() async {
    for (final seconds in [3, 2, 3, 4]) {
      mic.feed(seconds);
      await tester.pump();
      await tester.pump();
      recognizer.reply(miss);
      await tester.pump();
    }
    await settle();
  }

  Future<void> back() async {
    await tester.binding.handlePopRoute();
    await settle();
  }

  bool get isOpen => MornyeIdentify.isOpen;
  Rect get box => tester.getRect(find.byType(MornyeIdentify));
}

Finder _disc(IconData icon) => find.byWidgetPredicate(
  (widget) => widget is IdentifyDisc && widget.icon == icon,
);

Finder _capsule(String label) => find.byWidgetPredicate(
  (widget) => widget is IdentifyCapsule && widget.action.label == label,
);

void main() {
  // Lines have to be as long as on a device.
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/fonts/InterVariable.ttf'))).load();
  });

  for (final device in _Device.values) {
    group(device.name, () {
      testWidgets('it listens, finds a song and plays it', (tester) async {
        final page = await _Page.pump(
          tester,
          device,
          library: FakeLibrary(isrcs: {'XX40': '/music/a.flac'}),
        );
        await page.open();
        expect(find.text('Listening…'), findsOneWidget);
        await page.hear(RecognitionMatched(_song(40)));
        expect(find.text('Listening…'), findsNothing);
        expect(find.text('Album 40 · 2024'), findsOneWidget);

        await page.tap(_capsule('Play'));
        expect(page.playback.played, ['/music/a.flac']);
        // It stays, as the song can be played and paused from here.
        expect(page.isOpen, isTrue);
        expect(tester.takeException(), isNull);
      });

      testWidgets('it closes to search for a song it does not have', (
        tester,
      ) async {
        final page = await _Page.pump(tester, device);
        await page.open();
        await page.hear(RecognitionMatched(_song(40)));
        await page.tap(_capsule('Search'));
        expect(page.popped, ['Song 40 Artist 40']);
        expect(page.isOpen, isFalse);
      });

      testWidgets('without a match it tries again', (tester) async {
        final page = await _Page.pump(tester, device);
        await page.open();
        await page.hearNothingKnown();
        expect(find.text('No match found'), findsOneWidget);
        final asked = page.recognizer.requests.length;
        await page.tap(_capsule('Try Again'));
        expect(find.text('Listening…'), findsOneWidget);
        await page.hear(RecognitionMatched(_song(40)));
        expect(find.text('Album 40 · 2024'), findsOneWidget);
        expect(page.recognizer.requests, hasLength(asked + 1));
      });

      testWidgets('without a connection it sends the same sound again', (
        tester,
      ) async {
        final page = await _Page.pump(tester, device);
        await page.open();
        await page.hear(const RecognitionFailed(RecognitionFailure.network));
        expect(find.text('No connection'), findsOneWidget);
        expect(
          find.text("Send it again when you're back online."),
          findsOneWidget,
        );
        await page.tap(_capsule('Send Again'));
        expect(page.mic.audio!.isClosed, isTrue);
        page.recognizer.reply(RecognitionMatched(_song(40)));
        await page.settle();
        expect(find.text('Album 40 · 2024'), findsOneWidget);
        // All of it, also what came in while the first try was on its way.
        expect(page.recognizer.sentSeconds, [3, 4]);
      });

      testWidgets('it is as tall whatever it says', (tester) async {
        final page = await _Page.pump(tester, device);
        await page.open();
        final before = page.box;
        await page.hear(RecognitionMatched(_song(40)));
        expect(page.box, before);
        await page.tap(_disc(Icons.mic));
        expect(find.text('Listening…'), findsOneWidget);
        expect(page.box, before);
        await page.hear(const RecognitionFailed(RecognitionFailure.network));
        expect(page.box, before);
      });

      testWidgets('it stops listening as it closes', (tester) async {
        final page = await _Page.pump(tester, device);
        await page.open();
        page.mic.feed(4);
        await tester.pump();
        await tester.pump();
        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(page.mic.audio!.isClosed, isTrue);
        expect(page.recognizer.cancelled, hasLength(1));
        // The words do not change on the way out.
        expect(find.text('Listening…'), findsOneWidget);
        await page.settle();
        expect(page.isOpen, isFalse);
        expect(page.popped, [null]);
      });

      testWidgets('a second request keeps the one that is open', (
        tester,
      ) async {
        final page = await _Page.pump(tester, device);
        await page.open();
        await page.request();
        await page.settle();
        expect(page.popped, [null]);
        expect(find.byType(MusicRecognitionScreen), findsOneWidget);
      });

      testWidgets('a song of the list opens, and the list can be cleared', (
        tester,
      ) async {
        final page = await _Page.pump(tester, device);
        await page.open(listens: false);
        // A phone has room for one of the two, and the songs were asked for.
        expect(
          find.text("What's playing?"),
          device == _Device.phone ? findsNothing : findsOneWidget,
        );
        await page.tap(find.text('Song 2'));
        expect(find.text('Album 2 · 2024'), findsOneWidget);

        if (device == _Device.phone) {
          await page.tap(find.text('Recently Identified'));
        }
        await page.tap(find.text('Clear'));
        expect(find.text('Remove every song from this list?'), findsOneWidget);
        await page.tap(find.text('Clear').last);
        expect(find.byType(IdentifySongs), findsNothing);
        expect(find.text('Recently Identified'), findsNothing);
        expect(find.text('Album 2 · 2024'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('More has what is done less often', (tester) async {
        final page = await _Page.pump(
          tester,
          device,
          library: FakeLibrary(isrcs: {'XX40': '/music/a.flac'}),
        );
        await page.open();
        await page.hear(RecognitionMatched(_song(40)));
        await page.tap(_disc(Icons.more_horiz));
        for (final label in [
          'Add to playlist',
          'Copy track name',
          'Open in Shazam',
        ]) {
          expect(find.text(label), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('nothing moves with reduced motion', (tester) async {
        final page = await _Page.pump(tester, device, still: true);
        await page.open();
        page.mic.feed(1);
        await tester.pump();
        await tester.pump();
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(tester.takeException(), isNull);
      });
    });
  }

  group('the sheet', () {
    testWidgets('turning to the history keeps its list on every frame', (
      tester,
    ) async {
      final page = await _Page.pump(tester, _Device.phone);
      await page.open();
      await tester.tap(find.text('Recently Identified'));
      await tester.pump();
      final lists = <IdentifySongs>{};
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(microseconds: 8333));
        lists.add(tester.widget<IdentifySongs>(find.byType(IdentifySongs)));
      }
      expect(lists, hasLength(1));
      await tester.binding.handlePopRoute();
      await page.settle();
      expect(page.isOpen, isTrue);
      expect(find.byType(IdentifySongs), findsNothing);
    });

    testWidgets('back goes from the songs to the song, then out', (
      tester,
    ) async {
      final page = await _Page.pump(tester, _Device.phone);
      await page.open();
      expect(find.byType(IdentifySongs), findsNothing);
      final song = page.box;
      await page.tap(find.text('Recently Identified'));
      expect(find.byType(IdentifySongs), findsOneWidget);
      expect(page.box.top, lessThan(song.top));
      expect(
        tester.getCenter(find.text('Recently Identified')).dx,
        closeTo(page.box.center.dx, .5),
      );

      await page.back();
      expect(find.byType(IdentifySongs), findsNothing);
      expect(page.box, song);
      await page.back();
      expect(page.isOpen, isFalse);
    });

    testWidgets('a press beside it closes it from the songs too', (
      tester,
    ) async {
      final page = await _Page.pump(tester, _Device.phone);
      await page.open(listens: false);
      expect(find.byType(IdentifySongs), findsOneWidget);
      await tester.tapAt(const Offset(40, 40));
      await page.settle();
      expect(page.isOpen, isFalse);
    });

    testWidgets('it can be pulled down', (tester) async {
      final page = await _Page.pump(tester, _Device.phone);
      await page.open();
      await tester.fling(
        find.text('Identify Song'),
        const Offset(0, 400),
        1500,
      );
      await page.settle();
      expect(page.isOpen, isFalse);
    });

    testWidgets('its small buttons take a finger beside them', (tester) async {
      final page = await _Page.pump(tester, _Device.phone);
      await page.open();
      final close = _disc(Icons.close);
      expect(tester.getSize(close), const Size.square(IdentifyDisc.reach));
      await tester.tapAt(tester.getTopLeft(close) + const Offset(2, 2));
      await page.settle();
      expect(page.isOpen, isFalse);
    });

    testWidgets('without songs there is no way to a list', (tester) async {
      final page = await _Page.pump(tester, _Device.phone, history: const []);
      await page.open();
      expect(find.text('Recently Identified'), findsNothing);
      await page.hear(RecognitionMatched(_song(40)));
      expect(find.text('Recently Identified'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the panel', () {
    for (final device in [_Device.tablet, _Device.computer]) {
      for (final rtl in [false, true]) {
        testWidgets('it hangs from the button on a ${device.name}'
            '${rtl ? ', right to left' : ''}', (tester) async {
          final page = await _Page.pump(tester, device, rtl: rtl);
          final button = tester.getRect(find.byKey(page.button));
          await page.open();
          final box = page.box;
          expect(box.top, greaterThan(button.bottom));
          expect(box.top, lessThan(button.bottom + 16));
          expect(box.bottom, lessThan(device.size.height));
          if (rtl) {
            expect(box.left, closeTo(button.left, 5));
          } else {
            expect(box.right, closeTo(button.right, 5));
          }
          expect(find.byType(IdentifySongs), findsOneWidget);
        });
      }

      testWidgets('the songs give way to the search field (${device.name})', (
        tester,
      ) async {
        final page = await _Page.pump(
          tester,
          device,
          size: Size(device.size.width, 540),
        );
        final button = tester.getRect(find.byKey(page.button));
        await page.open();
        expect(page.box.top, greaterThan(button.bottom));
        expect(page.box.bottom, lessThan(540));
        expect(find.text('Song 1'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('without a button it stands in the middle', (tester) async {
      for (final device in [_Device.tablet, _Device.computer]) {
        final page = await _Page.pump(tester, device);
        final opened = openMusicRecognition(
          tester.element(find.byType(Scaffold)),
        );
        await page.settle();
        expect(page.box.center.dx, closeTo(device.size.width / 2, 1));
        await page.back();
        expect(await opened, isNull);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('Escape and a press beside it close it', (tester) async {
      final page = await _Page.pump(tester, _Device.computer);
      await page.open();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await page.settle();
      expect(page.isOpen, isFalse);
      await page.open();
      await tester.tapAt(const Offset(40, 600));
      await page.settle();
      expect(page.isOpen, isFalse);
    });

    testWidgets('a right click opens the menu of a song', (tester) async {
      final page = await _Page.pump(tester, _Device.computer);
      await page.open(listens: false);
      await tester.tap(find.text('Song 2'), buttons: 2);
      await page.settle();
      expect(find.text('Copy track name'), findsOneWidget);
      expect(page.isOpen, isTrue);
    });
  });

  testWidgets('its bars rest in a quiet room and follow the music', (
    tester,
  ) async {
    final page = await _Page.pump(tester, _Device.phone);
    await page.open();
    page.mic.audio!.add(Uint8List(recognitionBytesPerSecond));
    await page.settle();
    expect(tester.binding.transientCallbackCount, 0);
    page.mic.feed(1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    expect(find.byType(IdentifyArt), findsOneWidget);
  });

  for (final (name, device, size, text) in [
    ('a small phone with large type', _Device.phone, const Size(320, 568), 2.0),
    ('a phone on its side', _Device.phone, const Size(740, 340), 1.0),
    (
      'a phone on its side, large type',
      _Device.phone,
      const Size(740, 340),
      2.0,
    ),
    ('a tablet with large type', _Device.tablet, const Size(820, 1180), 2.0),
    ('a low window', _Device.computer, const Size(800, 420), 1.0),
  ]) {
    testWidgets('everything fits $name', (tester) async {
      final page = await _Page.pump(tester, device, size: size, text: text);
      await page.open(listens: false);
      expect(tester.takeException(), isNull);
      while (page.isOpen) {
        await page.back();
      }
      await page.open();
      expect(tester.takeException(), isNull);
      await page.hear(const RecognitionFailed(RecognitionFailure.network));
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(_capsule('Send Again'));
      await page.settle();
      await page.tap(_capsule('Send Again'));
      page.recognizer.reply(
        RecognitionMatched(
          _song(
            40,
            title: 'A long title that needs more than a single line',
            artist: 'One Artist, Another Artist and a Third Artist',
          ),
        ),
      );
      await page.settle();
      expect(tester.takeException(), isNull);
      final window = Offset.zero & size;
      expect(window.contains(page.box.topLeft), isTrue);
      expect(page.box.bottom, lessThanOrEqualTo(size.height));
      if (find.byType(IdentifySongs).evaluate().isEmpty) {
        await tester.ensureVisible(find.text('Recently Identified'));
        await page.settle();
        await page.tap(find.text('Recently Identified'));
        expect(find.byType(IdentifySongs), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
