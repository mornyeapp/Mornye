import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoButton, CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/played_songs_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/listening_rewind/rewind_chrome.dart';
import 'package:mornye/screens/listening_rewind_screen.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/tv_navigation.dart';

import 'support/fixed_settings.dart';
import 'support/listening_year.dart';
import 'support/tooltip_finder.dart';

const _phone = Size(412, 892);

/// How the fourteen pages of a full year begin, in their order.
const _year = [
  'Year-end Rewind',
  'Where your year began',
  'You listened for',
  'Month by month',
  'You found 4 new artists',
  'Artists on rotation',
  'Your top artist',
  'Always by your side',
  'Songs on repeat',
  'Your top song',
  "Couldn't stop playing",
  'The album you kept coming back to',
  'Thursday is your day',
  'That was your 2026',
];

Future<void> _open(
  WidgetTester tester, {
  ListeningRewind? rewind,
  ListeningRewindPeriod period = ListeningRewindPeriod.year,
  Size size = _phone,
  bool mornye = false,
  bool still = true,
  bool recording = true,
  double text = 1,
  TextDirection? direction,
  Widget Function(Widget child)? around,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final told = rewind ?? rewindOf(listeningYear(), period);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(
            AppSettings(listeningStatisticsEnabled: recording),
          ),
        ),
        listeningRewindProvider.overrideWith((ref, period) async => told),
        listeningRewindCoversProvider.overrideWith((ref, period) async => []),
        shownSongsInLibraryProvider.overrideWith((ref, shown) async => []),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
        locale: const Locale('en'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: still,
            textScaler: TextScaler.linear(text),
          ),
          child: Directionality(
            textDirection: direction ?? Directionality.of(context),
            child: around?.call(child!) ?? child!,
          ),
        ),
        home: ListeningRewindScreen(period: period),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

/// What a screen reader hears of the page that shows.
String _told(WidgetTester tester) => tester
    .widgetList<Semantics>(
      find.descendant(
        of: find.byType(ListeningRewindScreen),
        matching: find.byType(Semantics),
      ),
    )
    .map((widget) => widget.properties.label)
    .whereType<String>()
    .firstWhere((label) => label.startsWith('Slide '));

int _page(WidgetTester tester) => int.parse(_told(tester).split(' ')[1]);

/// Time in steps as short as a slow frame, which the story counts whole.
Future<void> _run(WidgetTester tester, double seconds) async {
  for (var i = 0; i < seconds * 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _next(WidgetTester tester, {bool back = false}) async {
  final story = tester.getRect(find.byType(ListeningRewindScreen));
  await tester.tapAt(
    Offset(back ? story.left + 40 : story.right - 40, story.center.dy),
  );
  await tester.pump();
}

Future<void> _toEnd(WidgetTester tester) async {
  for (var i = 0; i < 20 && find.text('Share').evaluate().isEmpty; i++) {
    await _next(tester);
  }
  expect(find.text('Share'), findsOneWidget);
}

/// Takes the shared file's path instead of the system's share sheet, and
/// fails with [error].
Completer<String> _shareTarget(WidgetTester tester, {Object? error}) {
  final folder = Directory.systemTemp.createTempSync('rewind-share-');
  addTearDown(() => folder.deleteSync(recursive: true));
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const share = MethodChannel('dev.fluttercommunity.plus/share');
  final shared = Completer<String>();
  messenger
    ..setMockMethodCallHandler(paths, (_) async => folder.path)
    ..setMockMethodCallHandler(share, (call) async {
      shared.complete(
        ((call.arguments as Map)['paths'] as List).single as String,
      );
      if (error != null) throw error;
      return 'dev.fluttercommunity.plus/share/success';
    });
  addTearDown(() {
    messenger
      ..setMockMethodCallHandler(paths, null)
      ..setMockMethodCallHandler(share, null);
  });
  return shared;
}

Future<void> _choose(
  WidgetTester tester,
  String choice,
  Completer<String> shared,
) async {
  await tester.tap(find.text('Share'));
  await tester.pumpAndSettle();
  expect(find.byType(RewindShareCard), findsOneWidget);
  await tester.runAsync(() => tester.tap(find.text(choice)));
  await tester.pump();
  for (var i = 0; i < 200 && !shared.isCompleted; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 10));
  }
  expect(shared.isCompleted, isTrue);
}

void main() {
  for (final mornye in [false, true]) {
    testWidgets('a year tells its pages in order, by hand only with reduced '
        'motion (Mornye: $mornye)', (tester) async {
      await _open(tester, mornye: mornye);
      for (final (i, begins) in _year.indexed) {
        expect(
          _told(tester),
          startsWith('Slide ${i + 1} of ${_year.length}. $begins'),
        );
        expect(tester.takeException(), isNull);
        if (i < _year.length - 1) await _next(tester);
      }
      // The last page stays, and the left third goes back.
      await _next(tester);
      expect(_page(tester), _year.length);
      await _next(tester, back: true);
      expect(_page(tester), _year.length - 1);

      // Nothing moves and nothing goes on by itself.
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pump(const Duration(minutes: 1));
      expect(_page(tester), _year.length - 1);
    });
  }

  testWidgets('a page names what its period holds', (tester) async {
    await _open(tester, period: ListeningRewindPeriod.weeks);
    // The pages about a whole year are not part of four weeks.
    expect(_told(tester), 'Slide 1 of 11. Rewind. Last 4 weeks');
    await _next(tester);
    expect(_told(tester), contains('16% more than the period before'));
    final told = <String>[];
    for (var i = 0; i < 9; i++) {
      await _next(tester);
      told.add(_told(tester));
    }
    expect(told.join(), isNot(contains('Month by month')));
    expect(told.join(), isNot(contains('Always by your side')));
    expect(told.last, contains("That's your Rewind"));
  });

  testWidgets('a page without anything to tell is left out', (tester) async {
    await _open(
      tester,
      rewind: rewindOf([
        listeningRow(DateTime(2026, 12, 20), 1, 30),
        listeningRow(DateTime(2026, 12, 21), 2, 20),
      ], ListeningRewindPeriod.weeks),
      period: ListeningRewindPeriod.weeks,
    );
    final told = <String>[];
    for (var i = 0; i < 12; i++) {
      told.add(_told(tester));
      await _next(tester);
      expect(tester.takeException(), isNull);
    }
    expect(told.join(), contains('Your top song'));
    // Two songs and two artists make no ranking.
    expect(told.join(), isNot(contains('Songs on repeat')));
    expect(told.join(), isNot(contains('Artists on rotation')));
  });

  testWidgets('a page goes on by itself, and holding stops its time', (
    tester,
  ) async {
    await _open(tester, still: false);
    await _run(tester, 3);
    expect(_page(tester), 1);

    final finger = await tester.startGesture(const Offset(300, 450));
    await _run(tester, 12);
    expect(_page(tester), 1);
    // A held page rests completely, and the row over it is away.
    expect(tester.binding.hasScheduledFrame, isFalse);
    await finger.up();
    await _run(tester, 1);
    expect(_page(tester), 1);
    await _run(tester, 5);
    expect(_page(tester), 2);

    // Time away, in one long frame, is not told time.
    await tester.pump(const Duration(minutes: 1));
    expect(_page(tester), 2);
    await _run(tester, 8);
    expect(_page(tester), 3);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a finger turns the page and lets it fall back', (tester) async {
    await _open(tester, still: false);
    await _run(tester, 1);
    var finger = await tester.startGesture(const Offset(380, 450));
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(-45, 0));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await finger.up();
    await _run(tester, 1);
    expect(_page(tester), 2);

    finger = await tester.startGesture(const Offset(380, 450));
    for (var i = 0; i < 4; i++) {
      await finger.moveBy(const Offset(-15, 0));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 300));
    await finger.up();
    await _run(tester, 1);
    expect(_page(tester), 2);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Left and Right on a remote turn the pages', (tester) async {
    debugAndroidTvOverride = true;
    addTearDown(() => debugAndroidTvOverride = null);
    await _open(
      tester,
      size: const Size(960, 540),
      around: (child) => TvNavigation(child: child),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(_page(tester), 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(_page(tester), 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(_page(tester), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('right to left, the left side and the left key go on', (
    tester,
  ) async {
    await _open(tester, direction: TextDirection.rtl);
    await _next(tester, back: true);
    expect(_page(tester), 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(_page(tester), 3);
    await _next(tester);
    expect(_page(tester), 2);
  });

  for (final (name, size, text) in [
    ('small phone', const Size(320, 568), 1.6),
    ('phone on its side', const Size(780, 360), 1.6),
    ('tablet', const Size(800, 1280), 1.0),
    ('wide window', const Size(1920, 1000), 1.0),
  ]) {
    for (final mornye in [false, true]) {
      testWidgets('long names fit every page of a $name while it moves '
          '(Mornye: $mornye)', (tester) async {
        final long = 'A very long name that cannot fit on one line ' * 3;
        final rows = [
          for (final row in listeningYear())
            {
              ...row,
              'title': '${row['title']} $long',
              'album': '${row['album']} $long',
            },
        ];
        await _open(
          tester,
          rewind: rewindOf(rows, ListeningRewindPeriod.year),
          size: size,
          mornye: mornye,
          still: false,
          text: text,
        );
        for (var page = 1; page < _year.length; page++) {
          await _next(tester);
          await _run(tester, .4);
          expect(tester.takeException(), isNull);
          await _run(tester, 1.6);
          expect(_page(tester), page + 1);
          expect(tester.takeException(), isNull);
        }
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  testWidgets('a phone ends on a wide Share in the page\'s own ink', (
    tester,
  ) async {
    await _open(tester);
    await _toEnd(tester);
    final share = find.ancestor(
      of: find.text('Share'),
      matching: find.byType(ExpressiveButton),
    );
    final style = tester.widget<ExpressiveButton>(share).style!;
    final page = tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor;
    expect(style.foregroundColor?.resolve({}), page);
    expect(style.backgroundColor?.resolve({}), isNot(page));
    expect(tester.getSize(share).height, greaterThanOrEqualTo(56));
    expect(tester.getSize(share).width, greaterThan(_phone.width * .8));
  });

  for (final (choice, fileName, size) in [
    ('Share summary card', 'mornye_rewind_card.png', const Size(1080, 1920)),
    ('Share this slide', 'mornye_rewind.png', _phone),
  ]) {
    testWidgets('$choice shares $fileName at $size', (tester) async {
      await _open(tester);
      final shared = _shareTarget(tester);
      await _toEnd(tester);
      await _choose(tester, choice, shared);
      final path = await shared.future;
      expect(path, endsWith(fileName));
      final image = await tester.runAsync(() async {
        final codec = await ui.instantiateImageCodec(
          await File(path).readAsBytes(),
        );
        return (await codec.getNextFrame()).image;
      });
      expect(Size(image!.width + .0, image.height + .0), size);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a failed card share says so inside the sheet', (tester) async {
    await _open(tester);
    final shared = _shareTarget(
      tester,
      error: PlatformException(code: 'unavailable'),
    );
    await _toEnd(tester);
    await _choose(tester, 'Share summary card', shared);
    await tester.pump();
    expect(find.text('Could not share your Rewind'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(RewindShareCard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets('the summary card keeps its size with long names '
        '(Mornye: $mornye)', (tester) async {
      final long = 'A very long name that cannot fit on one line ' * 3;
      await tester.pumpWidget(
        MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Center(
            child: FittedBox(
              child: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(2)),
                child: RewindShareCard(
                  rewind: rewindOf([
                    for (var i = 0; i < 6; i++)
                      {
                        ...listeningRow(DateTime(2026, 10, i + 1), i, 400000),
                        'title': '$long$i',
                        'artist': '$long$i',
                      },
                  ], ListeningRewindPeriod.year),
                  period: ListeningRewindPeriod.year,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.getSize(find.byType(RewindShareCard)), rewindShareCardSize);
      expect(tester.takeException(), isNull);
    });
  }

  for (final recording in [true, false]) {
    testWidgets('an empty period explains how to fill a Rewind '
        '(recording: $recording)', (tester) async {
      await _open(
        tester,
        rewind: ListeningRewind.compute(
          range: ListeningRewindRange.of(
            ListeningRewindPeriod.weeks,
            listeningToday,
          ),
          summary: const ListeningSummary(),
          previousMilliseconds: 0,
        ),
        recording: recording,
      );
      expect(find.textContaining('Not enough listening'), findsOneWidget);
      // Off, the message says so instead of asking for more listening.
      expect(
        find.textContaining('Record listening is off'),
        recording ? findsNothing : findsOneWidget,
      );
      expect(
        find.textContaining('Play some music'),
        recording ? findsOneWidget : findsNothing,
      );
      expect(findByTooltip('Close'), findsOneWidget);
    });
  }

  group('on a computer', () {
    setUp(() {
      debugDesktopPlatformOverride = true;
      debugDesktopTitleBarInContentOverride = true;
    });
    tearDown(() {
      debugDesktopPlatformOverride = null;
      debugDesktopTitleBarInContentOverride = null;
    });
    const window = Size(1400, 900);

    Finder glyph(IconData icon) => find.ancestor(
      of: find.byIcon(icon),
      matching: find.byType(CupertinoButton),
    );

    testWidgets('Mornye gives the story window chrome and side buttons', (
      tester,
    ) async {
      await _open(tester, size: window, mornye: true);
      // Close is a small glyph button after the window controls.
      final close = glyph(CupertinoIcons.xmark);
      expect(close, findsOneWidget);
      expect(tester.getSize(close), const Size.square(28));
      expect(
        tester.getTopLeft(close).dx,
        greaterThanOrEqualTo(desktopWindowControlsWidth),
      );
      expect(tester.getCenter(close).dy, desktopTitleBarHeight / 2);
      expect(find.byType(DesktopWindowDragArea), findsOneWidget);

      // Nothing leads back from the first page.
      final back = glyph(CupertinoIcons.chevron_left);
      final forward = glyph(CupertinoIcons.chevron_right);
      expect(back, findsNothing);
      await tester.tap(forward);
      await tester.pump();
      expect(_page(tester), 2);
      await tester.tap(back);
      await tester.pump();
      expect(_page(tester), 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(_page(tester), 2);
    });

    testWidgets('Material starts the story bars past the window controls', (
      tester,
    ) async {
      addTearDown(() => desktopWindowFullScreen.value = false);
      await _open(tester, size: window);
      final bars = find.byType(RewindProgress);
      expect(
        tester.getTopLeft(bars).dx,
        greaterThan(desktopWindowControlsWidth),
      );
      expect(find.byType(DesktopWindowDragArea), findsOneWidget);
      desktopWindowFullScreen.value = true;
      await tester.pump();
      expect(tester.getTopLeft(bars).dx, 16);
      expect(findByTooltip('Close').hitTestable(), findsOneWidget);
    });

    testWidgets('Mornye ends on capsules, Share and the card in the accent', (
      tester,
    ) async {
      await _open(tester, size: window, mornye: true);
      await _toEnd(tester);
      expect(glyph(CupertinoIcons.chevron_right), findsNothing);
      final share = find.widgetWithText(DesktopPushButton, 'Share');
      expect(tester.widget<DesktopPushButton>(share).accent, isTrue);
      expect(find.byType(AppActionButton), findsNothing);

      await tester.tap(share);
      await tester.pumpAndSettle();
      final card = find.widgetWithText(DesktopPushButton, 'Share summary card');
      final page = find.widgetWithText(DesktopPushButton, 'Share this slide');
      expect(tester.widget<DesktopPushButton>(card).accent, isTrue);
      expect(tester.widget<DesktopPushButton>(page).accent, isFalse);
      expect(tester.getCenter(card).dy, tester.getCenter(page).dy);
      expect(tester.getRect(page).right, lessThan(tester.getRect(card).left));
    });

    testWidgets('Material keeps its own row and a full Share', (tester) async {
      await _open(tester, size: window);
      expect(findByTooltip('Next'), findsOneWidget);
      await _toEnd(tester);
      expect(find.byType(DesktopPushButton), findsNothing);
      expect(find.widgetWithText(ExpressiveButton, 'Share'), findsOneWidget);
    });

    testWidgets('an empty Rewind says so in a short gray line', (tester) async {
      await _open(
        tester,
        size: window,
        mornye: true,
        rewind: rewindOf([], ListeningRewindPeriod.year),
      );
      final line = tester.widget<Text>(
        find.textContaining('Not enough listening'),
      );
      expect(line.style?.fontSize, 13);
      expect(line.style?.color?.a, lessThan(1));
      expect(glyph(CupertinoIcons.xmark), findsOneWidget);
    });
  });
}
