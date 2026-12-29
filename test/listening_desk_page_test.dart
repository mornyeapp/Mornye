import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_artists.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_bar_stage.dart'
    show DeskSlots;
import 'package:mornye/screens/listening_statistics/desk/desk_bars.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_head.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_songs.dart';
import 'package:mornye/screens/listening_statistics/desk/listening_desk_page.dart';
import 'package:mornye/screens/listening_statistics/listening_touch_page.dart';
import 'package:mornye/screens/listening_statistics/rolling_time.dart';
import 'package:mornye/services/listening_chart.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';

import 'support/listening_desk.dart';
import 'support/listening_year.dart';
import 'support/painted_objects.dart';
import 'support/tooltip_finder.dart';

final _rows = listeningDeskYear();
final _week = listeningSpansOf(_rows, ListeningWindow.week(listeningToday));
final _year = listeningSpansOf(_rows, ListeningWindow.year(2026));

/// The figure on the page, in milliseconds.
int _figure(WidgetTester tester) =>
    tester.widget<RollingTime>(find.byType(RollingTime)).milliseconds;

Offset _bar(WidgetTester tester, int bar, int bars) {
  final chart = tester.getRect(find.byType(DeskBars));
  final edge = tester.widget<DeskBars>(find.byType(DeskBars)).edge;
  return Offset(
    chart.left + edge + (chart.width - edge * 2) / bars * (bar + .5),
    chart.top + chart.height * .6,
  );
}

Future<TestGesture> _mouse(WidgetTester tester) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: const Offset(2, 2));
  addTearDown(mouse.removePointer);
  return mouse;
}

/// Long enough for the lists that follow the pointer.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 150));
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

List<String> _songs(WidgetTester tester) => [
  for (final total in tester.widget<DeskSongs>(find.byType(DeskSongs)).shown)
    total.track.title,
];

void main() {
  testWidgets('only a Material computer shows this page', (tester) async {
    await pumpListeningDesk(tester, rows: _rows);
    expect(find.byType(ListeningDeskPage), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await pumpListeningDesk(tester, rows: _rows, desktop: false);
    expect(find.byType(ListeningDeskPage), findsNothing);
    expect(find.byType(ListeningTouchPage), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await pumpListeningDesk(
      tester,
      rows: _rows,
      theme: MornyeTheme.build(Brightness.dark),
    );
    expect(find.byType(ListeningDeskPage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pointing previews a day and leaving gives the week back', (
    tester,
  ) async {
    await pumpListeningDesk(tester, rows: _rows);
    expect(_figure(tester), _week.chart.summary.milliseconds);
    expect(find.text('Last 7 days'), findsOneWidget);

    final mouse = await _mouse(tester);
    await mouse.moveTo(_bar(tester, 2, 7));
    await tester.pump();
    // The figure at once, the lists a moment later.
    expect(_figure(tester), _week.of(2, 2).milliseconds);
    expect(find.text('Monday, December 21'), findsOneWidget);
    expect(_songs(tester), isNot(contains(_week.of(2, 2).tracks.last)));
    await _settle(tester);
    expect(
      _songs(tester),
      _week.of(2, 2).tracks.take(5).map((total) => total.track.title),
    );

    await mouse.moveTo(const Offset(2, 2));
    await _settle(tester);
    expect(find.text('Last 7 days'), findsOneWidget);
    expect(_figure(tester), _week.chart.summary.milliseconds);
  });

  testWidgets('a click keeps a day, and another or Escape lets go', (
    tester,
  ) async {
    await pumpListeningDesk(tester, rows: _rows);
    final mouse = await _mouse(tester);
    Future<void> click(int bar) async {
      await mouse.moveTo(_bar(tester, bar, 7));
      await mouse.down(_bar(tester, bar, 7));
      await mouse.up();
      await tester.pump(const Duration(milliseconds: 450));
    }

    await click(4);
    await mouse.moveTo(const Offset(2, 2));
    await _settle(tester);
    expect(_figure(tester), _week.of(4, 4).milliseconds);

    await click(4);
    await mouse.moveTo(const Offset(2, 2));
    await _settle(tester);
    expect(find.text('Last 7 days'), findsOneWidget);

    await click(5);
    await mouse.moveTo(const Offset(2, 2));
    await _press(tester, LogicalKeyboardKey.escape);
    expect(find.text('Last 7 days'), findsOneWidget);
  });

  testWidgets('dragging makes a span whose grips move its ends', (
    tester,
  ) async {
    await pumpListeningDesk(tester, rows: _rows);
    final mouse = await _mouse(tester);
    Future<void> drag(Offset from, Offset to) async {
      await mouse.moveTo(from);
      await mouse.down(from);
      await mouse.moveTo(Offset.lerp(from, to, .5)!);
      await mouse.moveTo(to);
      await mouse.up();
      await mouse.moveTo(const Offset(2, 2));
      await _settle(tester);
    }

    await drag(_bar(tester, 1, 7), _bar(tester, 4, 7));
    expect(find.text('Sunday to Wednesday'), findsOneWidget);
    expect(_figure(tester), _week.of(1, 4).milliseconds);

    // The right grip stands on the end of the band.
    final chart = tester.getRect(find.byType(DeskBars));
    final slots = DeskSlots(_week.chart.window, chart.width, 24);
    final grip = Offset(
      chart.left + slots.middle(4) + slots.bar / 2 + slots.bandPad,
      chart.center.dy,
    );
    await drag(grip, _bar(tester, 6, 7));
    expect(_figure(tester), _week.of(1, 6).milliseconds);
  });

  testWidgets('the keys choose, widen, change the period and step back', (
    tester,
  ) async {
    await pumpListeningDesk(tester, rows: _rows);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('Today'), findsWidgets);
    expect(_figure(tester), _week.of(6, 6).milliseconds);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(_figure(tester), _week.of(4, 6).milliseconds);

    await _press(tester, LogicalKeyboardKey.home);
    expect(_figure(tester), _week.of(0, 0).milliseconds);
    await _press(tester, LogicalKeyboardKey.end);
    expect(_figure(tester), _week.of(6, 6).milliseconds);

    await _press(tester, LogicalKeyboardKey.digit2);
    expect(find.text('Last 30 days'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.digit3);
    expect(find.text('This year'), findsOneWidget);
    expect(_figure(tester), _year.chart.summary.milliseconds);

    for (var i = 0; i < 6; i++) {
      await _press(tester, LogicalKeyboardKey.arrowLeft);
    }
    expect(find.text('July'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.enter);
    expect(find.text('July 2026'), findsOneWidget);
    expect(_figure(tester), _year.of(6, 6).milliseconds);

    await _press(tester, LogicalKeyboardKey.escape);
    expect(find.text('This year'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.digit1);
    expect(find.text('Last 7 days'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a double click opens a month and See opens one too', (
    tester,
  ) async {
    await pumpListeningDesk(tester, rows: _rows);
    await _press(tester, LogicalKeyboardKey.digit3);
    final march = _bar(tester, 2, 12);
    await tester.tapAt(march);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(march);
    await tester.pumpAndSettle();
    expect(find.text('March 2026'), findsOneWidget);

    await _press(tester, LogicalKeyboardKey.escape);
    await tester.tapAt(_bar(tester, 6, 12));
    await _settle(tester);
    await tester.tap(find.text('See July'));
    await tester.pumpAndSettle();
    expect(find.text('July 2026'), findsOneWidget);
  });

  testWidgets('the arrows go to other weeks, and never past today', (
    tester,
  ) async {
    await pumpListeningDesk(tester, rows: _rows);
    await tester.tap(findByTooltip('Earlier'));
    await tester.pumpAndSettle();
    final before = listeningSpansOf(
      _rows,
      ListeningWindow.week(listeningToday).step(-1),
    );
    expect(_figure(tester), before.chart.summary.milliseconds);
    await tester.tap(findByTooltip('Later'));
    await tester.pumpAndSettle();
    expect(_figure(tester), _week.chart.summary.milliseconds);
    await tester.tap(findByTooltip('Later'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(_figure(tester), _week.chart.summary.milliseconds);
  });

  testWidgets('the menu of a day plays it, and its time can be copied', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final playback = FakePlayback();
    await pumpListeningDesk(
      tester,
      rows: _rows,
      overrides: [playbackProvider.overrideWith(() => playback)],
    );
    final day = _bar(tester, 4, 7);
    await tester.tapAt(day, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play this day'));
    await tester.pumpAndSettle();
    expect(playback.played.single.titles, [
      for (final total in _week.of(4, 4).tracks) total.track.title,
    ]);
    // Closed, the page speaks about the week again.
    expect(find.text('Last 7 days'), findsOneWidget);

    await tester.tapAt(day, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('Save as playlist'), findsOneWidget);
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(copied, startsWith('Wednesday, December 23: '));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('Play and a row start the songs of what is chosen', (
    tester,
  ) async {
    final playback = FakePlayback();
    await pumpListeningDesk(
      tester,
      rows: _rows,
      overrides: [playbackProvider.overrideWith(() => playback)],
    );
    await _press(tester, LogicalKeyboardKey.home);
    final songs = [
      for (final total in _week.of(0, 0).tracks) total.track.title,
    ];
    await tester.tap(find.text('Play'));
    await tester.pumpAndSettle();
    expect(playback.played.last.titles, songs);
    expect(playback.played.last.start, 0);
    await tester.ensureVisible(find.text(songs[1]));
    await tester.pumpAndSettle();
    await tester.tap(find.text(songs[1]));
    await tester.pumpAndSettle();
    expect(playback.played.last.start, 1);
  });

  testWidgets('the menu of a song asks before it leaves the chosen days', (
    tester,
  ) async {
    await pumpListeningDesk(tester, rows: _rows);
    Future<void> ask(String song) async {
      final row = find.descendant(
        of: find.byType(DeskSongs),
        matching: find.text(song),
      );
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row, buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove from statistics'));
      await tester.pumpAndSettle();
    }

    final week = _songs(tester).first;
    await ask(week);
    expect(find.textContaining('“$week” (Last 7 days)?'), findsOneWidget);
    // No leads back to the menu, which Escape closes.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.escape);
    expect(find.text('Remove from statistics'), findsNothing);

    await tester.ensureVisible(find.byType(DeskBars));
    await tester.pumpAndSettle();
    final mouse = await _mouse(tester);
    await mouse.moveTo(_bar(tester, 4, 7));
    await mouse.down(_bar(tester, 4, 7));
    await mouse.up();
    // A second click would open a month.
    await tester.pump(const Duration(milliseconds: 450));
    await _settle(tester);
    final day = _songs(tester).first;
    await ask(day);
    expect(find.textContaining('“$day” (December 23)?'), findsOneWidget);
    // Yes closes the menu as well.
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Remove from statistics'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the week before comes over the bars and stays on a click', (
    tester,
  ) async {
    await pumpListeningDesk(tester, rows: _rows);
    final line = find.textContaining('than the 7 days before');
    bool comparing() =>
        tester.widget<DeskBars>(find.byType(DeskBars)).choice.comparing;
    final mouse = await _mouse(tester);
    await mouse.moveTo(tester.getCenter(line));
    await tester.pumpAndSettle();
    expect(comparing(), isTrue);
    await mouse.moveTo(const Offset(2, 2));
    await tester.pumpAndSettle();
    expect(comparing(), isFalse);
    await tester.tap(line);
    await mouse.moveTo(const Offset(3, 3));
    await tester.pumpAndSettle();
    expect(comparing(), isTrue);
    // 30 days have too many bars to compare one by one.
    await _press(tester, LogicalKeyboardKey.digit2);
    expect(comparing(), isFalse);
  });

  testWidgets('the Rewind button is there only with a Rewind to open', (
    tester,
  ) async {
    await pumpListeningDesk(tester, rows: _rows, periods: const []);
    expect(find.byType(DeskRewindButton), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await pumpListeningDesk(
      tester,
      rows: _rows,
      periods: const [ListeningRewindPeriod.year],
    );
    expect(find.byType(DeskRewindButton), findsOneWidget);
  });

  testWidgets('nothing played, recording off and the first day', (
    tester,
  ) async {
    await pumpListeningDesk(tester, rows: const []);
    expect(find.text('Nothing played yet'), findsOneWidget);
    expect(find.byType(DeskBars), findsNothing);
    expect(find.text('Clear listening statistics'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await pumpListeningDesk(tester, rows: const [], recording: false);
    expect(find.text('Recording is off'), findsOneWidget);
    await tester.tap(find.text('Turn on recording'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing played yet'), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ListeningDeskPage)),
    );
    expect(container.read(settingsProvider).listeningStatisticsEnabled, true);

    await tester.pumpWidget(const SizedBox());
    await pumpListeningDesk(
      tester,
      rows: [listeningRow(listeningToday, 1, 12)],
    );
    expect(find.text('Your first day'), findsOneWidget);
    expect(find.byType(DeskArtists), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('clearing asks first', (tester) async {
    await pumpListeningDesk(tester, rows: _rows);
    final clear = find.text('Clear listening statistics');
    await tester.ensureVisible(clear);
    await tester.pumpAndSettle();
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(find.textContaining('Delete all listening'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(_figure(tester), _week.chart.summary.milliseconds);
  });

  testWidgets('a screen reader hears what is chosen and can move on', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpListeningDesk(tester, rows: _rows);
    final chart = find.semantics.byLabel('Listening time');
    expect(chart, findsOne);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Listening time')).value,
      startsWith('Last 7 days, '),
    );
    tester.semantics.increase(chart);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.bySemanticsLabel('Listening time')).value,
      startsWith('Saturday, December 19, '),
    );
    semantics.dispose();
  });

  for (final size in const [
    Size(1280, 800),
    Size(1600, 1000),
    Size(900, 640),
    Size(420, 720),
    Size(1000, 420),
  ]) {
    for (final (locale, text, rtl) in const [
      ('en', 1.0, false),
      ('de', 1.5, false),
      ('en', 1.5, true),
    ]) {
      testWidgets('fits ${size.width.round()}x${size.height.round()} in $locale'
          ' at $text${rtl ? ', right to left' : ''}', (tester) async {
        await pumpListeningDesk(
          tester,
          rows: _rows,
          size: size,
          locale: Locale(locale),
          text: text,
          rtl: rtl,
          theme: rtl ? AppTheme.dark() : AppTheme.light(),
        );
        for (final key in [
          LogicalKeyboardKey.arrowLeft,
          LogicalKeyboardKey.digit2,
          LogicalKeyboardKey.digit3,
          LogicalKeyboardKey.arrowLeft,
          LogicalKeyboardKey.enter,
        ]) {
          await _press(tester, key);
          expect(tester.takeException(), isNull);
        }
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -1200),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('the window can change its size in the middle of a motion', (
    tester,
  ) async {
    await pumpListeningDesk(tester, rows: _rows);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    for (final size in const [
      Size(700, 500),
      Size(420, 720),
      Size(1500, 900),
      Size(1000, 420),
    ]) {
      await tester.pump(const Duration(milliseconds: 90));
      tester.view.physicalSize = size;
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.pumpAndSettle();
    expect(find.text('This year'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with reduced motion everything is there at once', (
    tester,
  ) async {
    await pumpListeningDesk(tester, rows: _rows, still: true);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.pump();
    await tester.pump();
    expect(find.text('This year'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    // The buttons' own colours may still fade, but nothing moves any more.
    List<Rect> places() => [
      for (final type in [DeskArtists, DeskSongs, DeskKeptActions])
        for (final text
            in find
                .descendant(of: find.byType(type), matching: find.byType(Text))
                .evaluate())
          tester.getRect(find.byElementPredicate((it) => it == text)),
    ];
    expect(find.text('See December'), findsOneWidget);
    final atOnce = places();
    expect(atOnce, isNotEmpty);
    await tester.pumpAndSettle();
    expect(places(), atOnce);
  });

  testWidgets('nothing ticks at rest and pointing repaints little', (
    tester,
  ) async {
    await pumpListeningDesk(tester, rows: _rows);
    final mouse = await _mouse(tester);
    await mouse.moveTo(_bar(tester, 2, 7));
    await _settle(tester);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(SchedulerBinding.instance.transientCallbackCount, 0);

    // Along the same bar nothing is worked out or drawn again.
    final still = await builtWidgets(() async {
      await mouse.moveBy(const Offset(6, 4));
      await tester.pump();
    });
    expect(still, isEmpty);
    expect(tester.binding.hasScheduledFrame, isFalse);

    // On the next bar the lists wait and the page itself is not rebuilt.
    final built = await builtWidgets(() async {
      await mouse.moveTo(_bar(tester, 3, 7));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
    });
    for (final type in [ListeningDeskPage, DeskSongs, DeskArtists, DeskBars]) {
      expect(built, isNot(contains(type)));
    }
    await _settle(tester);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
