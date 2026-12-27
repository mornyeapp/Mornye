import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/recognized_song.dart';
import 'package:mornye/screens/recognition/desk/desk_cell.dart';
import 'package:mornye/screens/recognition/desk/desk_view.dart';
import 'package:mornye/screens/recognition/desk/desk_words.dart';
import 'package:mornye/screens/recognition/recognition_flow.dart';
import 'package:mornye/services/music_recognition.dart';
import 'package:mornye/widgets/desktop/desktop_navigation.dart';
import 'package:mornye/widgets/desktop/desktop_player_bar.dart';
import 'package:mornye/widgets/page_ground.dart';

import 'music_recognition_test.dart' show FakeLibrary, miss;
import 'support/recognition_window.dart';

final l10n = lookupAppLocalizations(const Locale('en'));

RecognizedSong _song(int index, {String? title, int daysAgo = 0}) =>
    RecognizedSong(
      key: '$index',
      title: title ?? 'Heard $index',
      artist: 'Artist $index',
      album: 'Album',
      release: '2024-05-03',
      isrc: 'XX$index',
      webUrl: 'https://example.com/$index',
      recognizedAt: DateTime.now().subtract(Duration(days: daysAgo)),
    );

List<RecognizedSong> _heard(int count) => [
  for (var i = 0; i < count; i++) _song(i, daysAgo: i ~/ 3),
];

Finder _button(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(DeskAction));

Object? get _focused => FocusManager.instance.primaryFocus?.debugLabel;

/// Three requests are made of one recording before it is given up.
Future<void> _miss(RecognitionWindow window) async {
  for (var i = 0; i < 4; i++) {
    window.mic.feed(4);
    await window.settle(2);
    if (window.recognizer.requests.any((request) => !request.$3.isCompleted)) {
      window.recognizer.reply(miss);
    }
    await window.settle(2);
  }
  await window.settle();
}

void main() {
  setUpAll(RecognitionWindow.loadFont);
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  group('where it is', () {
    testWidgets('it opens beside the sidebar and the player stays', (
      tester,
    ) async {
      final window = await RecognitionWindow.pump(tester, history: _heard(9));
      await window.open();
      expect(find.byType(RecognitionDesk), findsOneWidget);
      expect(window.pane.left, greaterThan(200));
      expect(find.byType(DesktopPlayerBar).hitTestable(), findsOneWidget);
      expect(find.text(l10n.recognizeListening), findsOneWidget);
      expect(find.text(l10n.recognizeComputerListeningMessage), findsOneWidget);
    });

    testWidgets('the title bar of a narrow window takes the song\'s colour', (
      tester,
    ) async {
      final window = await RecognitionWindow.pump(
        tester,
        size: const Size(420, 720),
        titleBar: true,
      );
      await window.open();
      Color strip() => tester
          .widgetList<ColoredBox>(
            find.descendant(
              of: find.byType(DesktopShellLayout),
              matching: find.byType(ColoredBox),
            ),
          )
          .firstWhere(
            (box) => tester.getTopLeft(find.byWidget(box)) == Offset.zero,
          )
          .color;
      final before = strip();
      await window.hear(RecognitionMatched(_song(40)));
      await window.settle();
      expect(strip(), PageGround.shown.value!.color);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await window.settle();
      expect(strip(), before);
    });

    testWidgets('the other style keeps its page', (tester) async {
      final window = await RecognitionWindow.pump(tester, mornye: true);
      await window.open(listens: false);
      expect(find.byType(RecognitionDesk), findsNothing);
    });
  });

  group('sizes', () {
    for (final (size, text, scale) in [
      (const Size(1280, 800), 1.0, null),
      (const Size(1600, 1000), 1.0, null),
      (const Size(900, 640), 1.0, null),
      (const Size(420, 720), 1.0, null),
      (const Size(1000, 420), 1.0, null),
      (const Size(1280, 800), 1.5, null),
      (const Size(900, 640), 1.5, null),
      (const Size(420, 720), 1.5, null),
      (const Size(1000, 420), 1.5, null),
      (const Size(1280, 800), 1.0, 1.5),
      (const Size(900, 640), 1.0, 1.5),
    ]) {
      for (final (language, rtl) in [
        ('en', false),
        ('de', false),
        ('en', true),
      ]) {
        final name =
            '${size.width.toInt()}x${size.height.toInt()} $language'
            '${rtl ? ', right to left' : ''}, '
            'text $text, interface ${scale ?? 1}';
        testWidgets(name, (tester) async {
          final window = await RecognitionWindow.pump(
            tester,
            size: size,
            text: text,
            interface: scale,
            locale: Locale(language),
            rtl: rtl,
            history: _heard(14),
            still: true,
            // The player's own title does not fit large text.
            player: text == 1,
          );
          final words = lookupAppLocalizations(Locale(language));

          void fits(String label) {
            final button = tester.getRect(_button(label));
            expect(button.left, greaterThanOrEqualTo(window.pane.left));
            expect(button.right, lessThanOrEqualTo(window.pane.right));
            expect(button.top, greaterThan(window.pane.top));
            expect(_button(label).hitTestable(), findsOneWidget);
            // Buttons and words stand clear of the large shape's middle.
            final hero = window.stage.shapeAt;
            if (hero != null) {
              final middle = hero.middle + window.pane.topLeft;
              expect(button.contains(middle), isFalse);
            }
          }

          await window.open(listens: false);
          expect(tester.takeException(), isNull);
          fits(words.recognizeStartListening);

          await tester.tap(_button(words.recognizeStartListening));
          await window.settle(5);
          fits(words.dialogCancel);
          await window.hear(
            RecognitionMatched(
              _song(40, title: 'Somewhere Between the Mountains and the Sea'),
            ),
          );
          await window.settle();
          expect(tester.takeException(), isNull);
          fits(words.recognizeSearch);

          // Listen again, and nobody knows the song.
          await tester.sendKeyEvent(LogicalKeyboardKey.space);
          await window.settle(5);
          await _miss(window);
          expect(tester.takeException(), isNull);
          fits(words.recognizeTryAgain);

          final all = find.text(words.searchShowAll);
          await tester.tap(
            all.evaluate().isEmpty ? _button(words.recognizeHistory) : all,
          );
          await window.settle();
          expect(tester.takeException(), isNull);
          expect(find.byType(DeskSongCell).hitTestable(), findsWidgets);
        });
      }
    }

    testWidgets('a window resized in every motion keeps its things in place', (
      tester,
    ) async {
      final window = await RecognitionWindow.pump(tester, history: _heard(14));
      const sizes = [
        Size(420, 720),
        Size(1600, 1000),
        Size(1000, 420),
        Size(900, 640),
        Size(1280, 800),
      ];
      Future<void> resizes() async {
        for (final size in sizes) {
          tester.view.physicalSize = size;
          await tester.pump(const Duration(milliseconds: 70));
          await tester.pump(const Duration(milliseconds: 70));
          expect(tester.takeException(), isNull);
        }
        await window.settle();
      }

      await window.open(settles: false);
      await resizes();
      await window.hear(RecognitionMatched(_song(40)));
      await resizes();
      final right = window.pane.right - window.pane.left;
      expect(window.stage.song!.at.middle.dx, greaterThan(right / 2));
      await tester.tap(find.text(l10n.searchShowAll));
      await resizes();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await resizes();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await resizes();
      expect(find.byType(RecognitionDesk), findsNothing);
    });
  });

  group('states', () {
    testWidgets('a quiet song asks to be turned up, then says thanks', (
      tester,
    ) async {
      final window = await RecognitionWindow.pump(tester);
      await window.open();
      window.mic.audio!.add(Uint8List(recognitionBytesPerSecond * 3));
      await window.settle(10);
      expect(find.text(l10n.recognizeLouderTitle), findsOneWidget);
    });

    testWidgets('no match offers another try', (tester) async {
      final window = await RecognitionWindow.pump(tester);
      await window.open();
      await _miss(window);
      expect(find.text(l10n.recognizeNoMatchTitle), findsOneWidget);
      expect(find.text(l10n.recognizeComputerNoMatchMessage), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await window.settle(5);
      expect(find.text(l10n.recognizeListening), findsOneWidget);
    });

    testWidgets('without a connection the sound is sent again', (tester) async {
      final window = await RecognitionWindow.pump(tester);
      await window.open();
      await window.hear(const RecognitionFailed(RecognitionFailure.network));
      await window.settle();
      expect(find.text(l10n.recognizeNetworkTitle), findsOneWidget);
      expect(find.text(l10n.recognizeKeptMessage), findsOneWidget);
      final before = window.recognizer.requests.length;
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await window.settle(3);
      expect(window.recognizer.requests, hasLength(before + 1));
      window.recognizer.reply(RecognitionMatched(_song(40)));
      await window.settle();
      expect(_button(l10n.recognizeSearch), findsOneWidget);
    });

    for (final (platform, path) in [
      (TargetPlatform.macOS, l10n.recognizeMicrophonePathMac),
      (TargetPlatform.windows, l10n.recognizeMicrophonePathWindows),
      (TargetPlatform.linux, null),
    ]) {
      testWidgets('a microphone that is off on ${platform.name}', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = platform;
        final window = await RecognitionWindow.pump(tester);
        window.mic
          ..access = MicrophoneAccess.blocked
          ..canOpenSettings = path != null;
        await window.open();
        expect(find.text(l10n.recognizePermissionTitle), findsOneWidget);
        if (path == null) {
          expect(_button(l10n.setupOpenSettings), findsNothing);
          expect(find.byIcon(Icons.chevron_right), findsNothing);
        } else {
          for (final name in path.split('›')) {
            expect(find.text(name.trim()), findsOneWidget);
          }
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await window.settle(2);
          expect(window.mic.settingsOpened, isTrue);
        }
        debugDefaultTargetPlatformOverride = null;
      });
    }

    testWidgets('no microphone and too many tries say so', (tester) async {
      final window = await RecognitionWindow.pump(tester);
      window.mic.failStart = true;
      await window.open();
      expect(find.text(l10n.recognizeMicrophoneTitle), findsOneWidget);
      window.mic.failStart = false;
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await window.settle(5);
      await window.hear(
        const RecognitionFailed(RecognitionFailure.rateLimited),
      );
      await window.settle();
      expect(find.text(l10n.recognizeRateLimitedTitle), findsOneWidget);
    });

    testWidgets('the main button is what this person can do', (tester) async {
      final window = await RecognitionWindow.pump(tester, searches: false);
      await window.open();
      await window.hear(RecognitionMatched(_song(40)));
      await window.settle();
      final lead = tester.widget<DeskAction>(find.byType(DeskAction).first);
      expect(lead.action.label, l10n.recognizeOpenInShazam);
      expect(_button(l10n.recognizeListenAgain), findsOneWidget);
    });

    testWidgets('a song of the Library plays', (tester) async {
      final window = await RecognitionWindow.pump(
        tester,
        library: FakeLibrary(isrcs: {'XX40': '/music/a.flac'}),
      );
      await window.open();
      await window.hear(RecognitionMatched(_song(40)));
      await window.settle();
      expect(find.text(l10n.recognizeInLibrary), findsOneWidget);
      final lead = tester.widget<DeskAction>(find.byType(DeskAction).first);
      expect(lead.action.label, l10n.recognizePlay);
    });
  });

  group('keys', () {
    testWidgets('Space listens and stops, and leaves the player alone', (
      tester,
    ) async {
      final window = await RecognitionWindow.pump(tester, history: _heard(3));
      await window.open(listens: false);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await window.settle(8);
      expect(find.text(l10n.recognizeListening), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await window.settle(8);
      expect(find.text(l10n.recognizeIdleTitle), findsOneWidget);
      expect(window.playerCalls, isEmpty);
    });

    testWidgets('they belong to a button that has the focus', (tester) async {
      final window = await RecognitionWindow.pump(tester, history: _heard(3));
      await window.open(listens: false);
      Focus.of(tester.element(find.text(l10n.searchShowAll))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await window.settle();
      // Show all was pressed, and nobody listens.
      expect(window.mic.audio, isNull);
      expect(find.byTooltip(l10n.recognizeClearHistory), findsOneWidget);
    });

    testWidgets('Escape goes from a song to the start and out', (tester) async {
      final window = await RecognitionWindow.pump(tester, history: _heard(3));
      await window.open();
      await window.hear(RecognitionMatched(_song(40)));
      await window.settle();
      expect(PageGround.shown.value, isNotNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await window.settle();
      expect(find.text(l10n.recognizeIdleTitle), findsOneWidget);
      expect(PageGround.shown.value, isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await window.settle();
      expect(find.byType(RecognitionDesk), findsNothing);
      expect(window.popped, [null]);
    });

    testWidgets('Enter searches for the song', (tester) async {
      final window = await RecognitionWindow.pump(tester);
      await window.open();
      await window.hear(RecognitionMatched(_song(40)));
      await window.settle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await window.settle();
      expect(window.popped.single, contains('Heard 40'));
      expect(PageGround.shown.value, isNull);
    });

    testWidgets('the arrows walk along the row and between open songs', (
      tester,
    ) async {
      final window = await RecognitionWindow.pump(tester, history: _heard(6));
      await window.open(listens: false);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await window.settle(4);
      expect(_focused, isNot('Identify Song'));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await window.settle();
      expect(window.stage.song!.id, _song(1).historyKey);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await window.settle();
      expect(window.stage.song!.id, _song(2).historyKey);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await window.settle();
      expect(window.stage.song!.id, _song(1).historyKey);
    });

    testWidgets('the arrows walk through the list', (tester) async {
      final window = await RecognitionWindow.pump(tester, history: _heard(9));
      await window.open(listens: false);
      await tester.tap(find.text(l10n.searchShowAll));
      await window.settle();
      // Three songs a day, each day on a line of its own.
      for (final key in [
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.enter,
      ]) {
        await tester.sendKeyEvent(key);
        await window.settle(3);
      }
      await window.settle();
      expect(window.stage.song!.id, _song(4).historyKey);
      // Back to the list, where it was opened.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await window.settle();
      expect(find.byTooltip(l10n.recognizeClearHistory), findsOneWidget);
    });

    testWidgets('the arrows follow the direction of the language', (
      tester,
    ) async {
      final window = await RecognitionWindow.pump(
        tester,
        history: _heard(6),
        rtl: true,
      );
      await window.open(listens: false);
      await tester.tap(find.byType(DeskSongCell).first);
      await window.settle();
      final first = window.stage.song!.id;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await window.settle();
      expect(window.stage.song!.id, isNot(first));
    });
  });

  group('pointer', () {
    testWidgets('the shape listens and a cover opens', (tester) async {
      final window = await RecognitionWindow.pump(tester, history: _heard(6));
      await window.open(listens: false);
      await tester.tap(find.byType(DeskSongCell).at(1));
      await window.settle();
      expect(window.stage.song!.id, _song(1).historyKey);
      expect(_button(l10n.recognizeSearch), findsOneWidget);
      await tester.tap(find.byTooltip('Back (Esc)').hitTestable());
      await window.settle();
      await tester.tapAt(
        window.stage.shapeAt!.middle + window.pane.topLeft + Offset.zero,
      );
      await window.settle(6);
      expect(find.text(l10n.recognizeListening), findsOneWidget);
    });

    testWidgets('the list shows every song and can be cleared', (tester) async {
      final window = await RecognitionWindow.pump(tester, history: _heard(14));
      await window.open(listens: false);
      await tester.tap(find.text(l10n.searchShowAll));
      await window.settle();
      expect(find.text('Heard 0'), findsOneWidget);
      await tester.tap(find.byTooltip(l10n.recognizeClearHistory));
      await window.settle(6);
      await tester.tap(find.text(l10n.dialogClear));
      await window.settle();
      expect(find.text(l10n.recognizeIdleTitle), findsOneWidget);
      expect(find.byType(DeskSongCell), findsNothing);
      expect(find.text(l10n.recognizeHistory), findsNothing);
    });

    testWidgets('a right click opens the menu of a song', (tester) async {
      final window = await RecognitionWindow.pump(
        tester,
        history: _heard(4),
        library: FakeLibrary(isrcs: {'XX1': '/music/a.flac'}),
      );
      await window.open(listens: false);
      Future<void> menuOf(int index) async {
        await tester.tap(
          find.byType(DeskSongCell).at(index),
          buttons: kSecondaryMouseButton,
          kind: PointerDeviceKind.mouse,
        );
        await window.settle(6);
      }

      await menuOf(1);
      expect(find.bySemanticsLabel(l10n.recognizePlay), findsOneWidget);
      expect(find.text(l10n.trackOptionCopyTrackName), findsOneWidget);
      expect(find.text(l10n.collectionPlaylist), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await window.settle(6);
      // Escape closed the menu only.
      expect(find.text(l10n.recognizeIdleTitle), findsOneWidget);
      await menuOf(2);
      expect(find.text(l10n.recognizeSearch), findsOneWidget);
      expect(find.text(l10n.collectionPlaylist), findsNothing);
    });

    testWidgets('the name of a song stands under it while the pointer does', (
      tester,
    ) async {
      final window = await RecognitionWindow.pump(tester, history: _heard(6));
      await window.open(listens: false);
      final name = find.textContaining('Heard 4', findRichText: true);
      expect(name, findsNothing);
      final cell = tester.getRect(find.byType(DeskSongCell).at(4));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: cell.center);
      await window.settle(6);
      final words = tester.getRect(name);
      expect(words.top, greaterThan(cell.bottom));
      expect(words.center.dx, closeTo(cell.center.dx, 2));
      await mouse.removePointer();
    });

    testWidgets('a page that goes out of sight stops listening', (
      tester,
    ) async {
      final window = await RecognitionWindow.pump(tester, history: _heard(3));
      await window.open();
      await window.hear(RecognitionMatched(_song(40)));
      await window.settle();
      expect(PageGround.shown.value, isNotNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await window.settle();
      expect(PageGround.shown.value, isNull);
      expect(find.text(l10n.recognizeListening), findsOneWidget);
      final stops = window.mic.stops;
      final navigator = Navigator.of(
        tester.element(find.byType(RecognitionDesk)),
      );
      navigator.push(
        PageRouteBuilder<void>(
          pageBuilder: (_, _, _) => const ColoredBox(color: Colors.black),
        ),
      );
      await window.settle();
      expect(window.mic.stops, greaterThan(stops));
      navigator.pop();
      await window.settle();
      expect(find.text(l10n.recognizeIdleTitle), findsOneWidget);
    });
  });

  group('motion', () {
    testWidgets('reduced motion shows every state at once', (tester) async {
      final window = await RecognitionWindow.pump(
        tester,
        history: _heard(6),
        still: true,
      );
      await window.open(listens: false, settles: false);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text(l10n.recognizeIdleTitle).hitTestable(), findsOneWidget);
      await tester.tap(find.byType(DeskSongCell).first);
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final at = window.stage.song!.at;
      await window.settle();
      expect(window.stage.song!.at.middle, at.middle);
      expect(window.stage.song!.at.radius, closeTo(at.radius, .5));
    });

    testWidgets('nothing ticks when nobody listens', (tester) async {
      final window = await RecognitionWindow.pump(tester, history: _heard(9));
      Future<void> rests() async {
        // The large button turns a little while after it has come.
        await window.settle(170);
        expect(SchedulerBinding.instance.transientCallbackCount, 0);
        expect(tester.binding.hasScheduledFrame, isFalse);
      }

      await window.open(listens: false);
      await rests();
      await tester.tap(find.text(l10n.searchShowAll));
      await rests();
      await tester.tap(find.byType(DeskSongCell).first);
      await rests();
    });

    testWidgets('what the microphone hears rebuilds no words', (tester) async {
      final window = await RecognitionWindow.pump(tester, history: _heard(9));
      await window.open();
      final words = tester.widget(find.byType(DeskWords));
      for (var i = 0; i < 4; i++) {
        window.mic.audio!.add(
          Uint8List(recognitionBytesPerSecond ~/ 10)
            ..fillRange(0, recognitionBytesPerSecond ~/ 10, 0x30),
        );
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(tester.widget(find.byType(DeskWords)), same(words));
    });

    testWidgets('a found song leaves an empty place in the row', (
      tester,
    ) async {
      final window = await RecognitionWindow.pump(tester, history: _heard(6));
      await window.open();
      await window.hear(RecognitionMatched(_song(40)));
      await window.settle();
      final first = tester.widget<DeskSongCell>(
        find.byType(DeskSongCell).first,
      );
      expect(first.song.title, 'Heard 40');
      expect(first.ghost, isNotNull);
      expect(
        window.stage.placeOf((RecognitionPage.ready, _song(40).historyKey)),
        isNotNull,
      );
    });
  });
}
