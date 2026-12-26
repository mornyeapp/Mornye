import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/played_songs_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/listening_statistics/bar_stage.dart';
import 'package:mornye/screens/listening_statistics/listening_bars.dart';
import 'package:mornye/screens/listening_statistics/listening_touch_page.dart';
import 'package:mornye/screens/listening_statistics/moving_stack.dart';
import 'package:mornye/screens/listening_statistics_screen.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/services/listening_chart.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/player_artwork.dart';

import 'support/fixed_settings.dart';
import 'support/listening_year.dart';
import 'support/painted_objects.dart';
import 'support/sqlite_process_database.dart';
import 'support/tooltip_finder.dart';

class _Library extends LocalLibraryNotifier {
  _Library(this.songs);

  final int songs;

  @override
  LocalLibraryState build() => LocalLibraryState(totalCount: songs);
}

void main() {
  group('a window', () {
    test('of days ends on its last day and steps by its own length', () {
      final week = ListeningWindow.week(DateTime(2026, 3, 3, 23));
      expect(week.start, DateTime(2026, 2, 25));
      expect(week.end, DateTime(2026, 3, 4));
      expect(week.bars, 7);
      expect(week.barOf(DateTime(2026, 3, 3)), 6);
      expect(week.step(-1).end, week.start);
      expect(week.step(-1).later(DateTime(2026, 3, 3)), week);
      // Midnight passed in between.
      expect(week.step(-1).later(DateTime(2026, 3, 4, 0, 5)), week);
      expect(
        week.later(DateTime(2026, 3, 4, 0, 5)),
        ListeningWindow.week(DateTime(2026, 3, 4)),
      );
      expect(ListeningWindow.thirtyDays(DateTime(2026, 3, 3)).days, 30);
    });

    test('of a month or a year steps through the calendar', () {
      final january = ListeningWindow.month(2026, 1);
      expect(january.step(-1), ListeningWindow.month(2025, 12));
      expect(january.step(1).days, 28);
      final year = ListeningWindow.year(2026);
      expect(year.bars, 12);
      expect(year.barOf(DateTime(2026, 7, 31)), 6);
      expect(year.bar(1), (start: DateTime(2026, 2), end: DateTime(2026, 3)));
      expect(year.contains(DateTime(2027)), isFalse);
    });

    test('still going on is compared with as many days of the one before', () {
      final today = DateTime(2026, 3, 31, 12);
      // February has no day 31.
      expect(ListeningWindow.month(2026, 3).before(today), (
        start: DateTime(2026, 2),
        end: DateTime(2026, 3),
      ));
      expect(ListeningWindow.month(2026, 3).before(DateTime(2026, 3, 9)), (
        start: DateTime(2026, 2),
        end: DateTime(2026, 2, 10),
      ));
      expect(ListeningWindow.month(2026, 2).before(today), (
        start: DateTime(2026),
        end: DateTime(2026, 2),
      ));
      expect(ListeningWindow.year(2026).before(today), (
        start: DateTime(2025),
        end: DateTime(2025, 4),
      ));
    });
  });

  test(
    'the reader finds the bars, their songs and a fair comparison',
    () async {
      final database = await SqliteProcessDatabase.open();
      addTearDown(database.close);
      await database.execute('''
      CREATE TABLE listening (
        day TEXT, track_key TEXT, title TEXT, artist TEXT, album TEXT,
        artwork TEXT, milliseconds INTEGER, plays INTEGER
      )
    ''');
      final today = DateTime(2026, 12, 25);
      Future<ListeningChart> read(ListeningWindow window) =>
          readListeningChart(database, window, today);

      final empty = await read(ListeningWindow.week(today));
      expect(empty.firstDay, isNull);
      expect(empty.hasRewind, isFalse);
      expect(empty.longestBar, 0);

      for (final row in [
        listeningRow(DateTime(2026, 11, 30), 9, 40),
        listeningRow(DateTime(2026, 12, 14), 1, 10),
        listeningRow(DateTime(2026, 12, 20), 1, 5),
        listeningRow(DateTime(2026, 12, 20), 2, 8),
        listeningRow(DateTime(2026, 12, 25), 1, 7),
        listeningRow(DateTime(2026, 12, 25), 3, 0),
      ]) {
        await database.insert('listening', row);
      }

      final week = await read(ListeningWindow.week(today));
      expect(week.bars, [0, 13 * 60000, 0, 0, 0, 0, 7 * 60000]);
      expect(week.longestBar, 13 * 60000);
      expect(week.mostPlayed.map((bar, song) => MapEntry(bar, song.title)), {
        1: 'Song 2',
        6: 'Song 1',
      });
      expect(week.beforeMilliseconds, 10 * 60000);
      expect(week.firstDay, DateTime(2026, 11, 30));
      expect(week.hasRewind, isTrue);

      final year = await read(ListeningWindow.year(2026));
      expect(year.bars.sublist(10), [40 * 60000, 30 * 60000]);
      // Song 1 leads December over its three days, no single one of them.
      expect(year.mostPlayed[11]!.title, 'Song 1');
      // Nothing was recorded through 2025, so there is nothing to compare.
      expect(year.beforeMilliseconds, isNull);
      // The first day came after November began.
      expect(
        (await read(ListeningWindow.month(2026, 12))).beforeMilliseconds,
        isNull,
      );
    },
  );

  group('the bars', () {
    final rows = listeningYear();
    ListeningChart chart(ListeningWindow window) =>
        listeningChartOf(rows, window);
    BarStage stage() => BarStage(width: 412, edge: 24, plot: 200);

    test('of a window stack to the height of their month', () {
      final thirty = chart(ListeningWindow.thirtyDays(listeningToday));
      final year = chart(ListeningWindow.year(2026));
      final bars = stage()
        ..show(thirty)
        ..finish()
        ..show(year);
      final december = [
        for (final day in bars.days)
          if (calendarDate(day.day).month == 12) day,
      ];
      expect(december, isNotEmpty);
      // They start where they stood and pile up without a gap.
      for (final day in december) {
        expect(
          day.at(0).x,
          closeTo(
            24 +
                (thirty.window.barOf(calendarDate(day.day)) + .5) *
                    bars.slotOf(thirty.window),
            .01,
          ),
        );
      }
      final landed = [
        for (final day in december)
          if (day.to.height > 0) day.to,
      ]..sort((a, b) => a.lift.compareTo(b.lift));
      expect(landed.first.lift, closeTo(0, .01));
      for (var i = 1; i < landed.length; i++) {
        expect(
          landed[i].lift,
          closeTo(landed[i - 1].lift + landed[i - 1].height, .01),
        );
      }
      expect(
        landed.last.lift + landed.last.height,
        closeTo(bars.heightOf(11), .01),
      );

      for (var i = 0; i < 60; i++) {
        bars.advance(1 / 30);
      }
      expect(bars.days, isEmpty);
      for (var month = 0; month < 12; month++) {
        expect(bars.groundOf(month), closeTo(bars.heightOf(month), .5));
      }
    });

    test('turn round from where they are when a month is opened midway', () {
      final bars = stage()
        ..show(chart(ListeningWindow.thirtyDays(listeningToday)))
        ..finish()
        ..show(chart(ListeningWindow.year(2026)))
        ..advance(.3);
      final before = {
        for (final day in bars.days) day.day: day.at(bars.seconds),
      };
      bars.show(chart(ListeningWindow.month(2026, 12)));
      for (final day in bars.days) {
        if (before[day.day] case final place?) {
          expect(day.at(0).x, closeTo(place.x, .01));
          expect(day.at(0).lift, closeTo(place.lift, .01));
        }
      }
      bars.finish();
      expect(bars.days, hasLength(31));
      expect(bars.days.every((day) => day.at(bars.seconds).lift == 0), isTrue);
    });

    test('of a window beside come from its side', () {
      final week = ListeningWindow.week(listeningToday);
      final bars = stage()
        ..show(chart(week))
        ..finish()
        ..show(chart(week.step(-1)));
      expect(bars.days, hasLength(14));
      for (final day in bars.days) {
        expect(day.from.x, lessThan(day.to.x));
      }
      bars.advance(2);
      expect(bars.days, hasLength(7));
      for (final day in bars.days) {
        expect(day.at(bars.seconds), day.to);
      }
    });
  });

  group('the page', () {
    final rows = listeningYear();

    Future<List<ListeningWindow>> pump(
      WidgetTester tester, {
      List<Map<String, Object?>>? record,
      Size size = const Size(412, 2400),
      bool recording = true,
      bool still = true,
      MaterialMotionTier tier = MaterialMotionTier.flagship,
      double text = 1,
      int librarySongs = 0,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final windows = <ListeningWindow>[];
      final data = record ?? rows;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(
              () => FixedSettingsNotifier(
                AppSettings(listeningStatisticsEnabled: recording),
              ),
            ),
            localLibraryProvider.overrideWith(() => _Library(librarySongs)),
            listeningChartProvider.overrideWith((ref, window) async {
              windows.add(window);
              return listeningChartOf(data, window);
            }),
            listeningBarProvider.overrideWith(
              (ref, bar) async => listeningBarOf(data, bar),
            ),
            shownSongsInLibraryProvider.overrideWith((ref, shown) async => []),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: still,
                textScaler: TextScaler.linear(text),
              ),
              child: MaterialMotionScope(tier: tier, child: child!),
            ),
            home: const ListeningStatisticsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return windows;
    }

    // The page asks the clock for today, so the record has to follow it.
    final now = DateTime.now();
    List<Map<String, Object?>> week() => [
      for (var back = 0; back < 20; back++)
        listeningRow(
          DateTime(now.year, now.month, now.day - back),
          back % 4,
          10 + back,
          plays: 2,
        ),
    ];
    Offset bar(WidgetTester tester, int index, int bars) {
      final chart = tester.getRect(find.byType(ListeningBars));
      return Offset(
        chart.left + 24 + (chart.width - 48) / bars * (index + .5),
        chart.center.dy,
      );
    }

    testWidgets('a sliding finger leaves both lists until their next update', (
      tester,
    ) async {
      await pump(tester, record: week());
      final finger = await tester.startGesture(bar(tester, 0, 7));
      await finger.moveBy(const Offset(24, 0));
      await tester.pump();
      final built = await builtWidgets(() async {
        for (var i = 1; i <= 5; i++) {
          await finger.moveTo(bar(tester, i, 7));
          await tester.pump(const Duration(milliseconds: 16));
        }
      });
      expect(built, isNot(contains(ListeningTouchPage)));
      expect(built, isNot(contains(MovingStack)));
      expect(find.text('Mostly Song 1 by Copper Fields'), findsOneWidget);
      expect(find.textContaining('Top artists · '), findsNothing);
      await tester.pump(const Duration(milliseconds: 180));
      await tester.pumpAndSettle();
      expect(find.textContaining('Top artists · '), findsOneWidget);
      await finger.moveTo(bar(tester, 6, 7));
      await tester.pump();
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Top artists · Today'), findsNothing);
      await finger.up();
      await tester.pumpAndSettle();
      expect(find.text('Top artists · Today'), findsOneWidget);
    });

    testWidgets('a cover can move along the bars without repainting its art', (
      tester,
    ) async {
      final chart = listeningChartOf(week(), ListeningWindow.week(now));
      final selected = ValueNotifier<int?>(0);
      addTearDown(selected.dispose);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Center(
            child: ValueListenableBuilder(
              valueListenable: selected,
              builder: (context, bar, _) => ListeningBars(
                chart: chart,
                today: now,
                selected: bar,
                onSelected: (value) => selected.value = value,
                timeLabel: (time) => '$time',
                barLabel: (bar) => '$bar',
                coverShape: (bar) =>
                    bar == 0 ? SoftShape.cookie9 : SoftShape.flower,
              ),
            ),
          ),
        ),
      );
      // During the entrance the axis fades in a narrow strip.
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      final bars = find
          .descendant(
            of: find.byType(ListeningBars),
            matching: find.byType(CustomPaint),
          )
          .first;
      final canvas = TestRecordingCanvas();
      final size = tester.getSize(bars);
      tester.widget<CustomPaint>(bars).painter!.paint(canvas, size);
      final layer = canvas.invocations.singleWhere(
        (call) => call.invocation.memberName == #saveLayer,
      );
      final strip = layer.invocation.positionalArguments.first as Rect;
      expect(strip.height, lessThan(size.height / 3));
      await tester.pumpAndSettle();
      final cover = find.byType(PlayerArtwork);
      final art = tester.renderObject(cover);
      final from = tester.getCenter(cover).dx;
      expect(from, closeTo(bar(tester, 0, 7).dx, .01));
      selected.value = 6;
      await tester.pump();
      late List<Type> built;
      final painted = await paintedObjects(() async {
        built = await builtWidgets(() async {
          for (var i = 0; i < 8; i++) {
            await tester.pump(const Duration(milliseconds: 16));
          }
        });
      });
      expect(tester.getCenter(cover).dx, greaterThan(from));
      expect(built, isNot(contains(AnimatedBuilder)));
      expect(painted, isNot(contains(art)));
      await tester.pumpAndSettle();
      expect(tester.getCenter(cover).dx, closeTo(bar(tester, 6, 7).dx, .01));
    });

    testWidgets('a time already at its next minute keeps its digits', (
      tester,
    ) async {
      await pump(tester, record: week(), still: false);
      await tester.tapAt(bar(tester, 4, 7));
      await tester.pumpAndSettle();
      await tester.tapAt(bar(tester, 5, 7));
      // Let the bar summary and its playable songs reach the page first.
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final figure = find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            widget.textSpan != null &&
            widget.style?.fontSize == 60,
      );
      final first = tester.widget<Text>(figure);
      var changed = 0;
      for (var frame = 0; frame < 6; frame++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (!identical(first, tester.widget<Text>(figure))) changed++;
      }
      expect(first.textSpan!.toPlainText(), '11 min');
      expect(changed, 0);
    });

    testWidgets('a low tier keeps the final time and rows in place', (
      tester,
    ) async {
      await pump(
        tester,
        record: week(),
        tier: MaterialMotionTier.low,
        still: false,
      );
      await tester.tapAt(bar(tester, 6, 7));
      await tester.pump();
      expect(find.text('10 min', findRichText: true), findsWidgets);
      await tester.pumpAndSettle();
      expect(find.text('Top artists · Today'), findsOneWidget);
      expect(find.text('Copper Fields'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(MovingStack),
          matching: find.byType(AnimatedPositionedDirectional),
        ),
        findsNothing,
      );
      expect(find.byType(MovingStack), findsNWidgets(2));
    });

    testWidgets('a waiting chart can settle early when motion is limited', (
      tester,
    ) async {
      final tier = ValueNotifier(MaterialMotionTier.mid);
      addTearDown(tier.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder(
            valueListenable: tier,
            child: ListeningGhostBars(today: now),
            builder: (context, value, child) =>
                MaterialMotionScope(tier: value, child: child!),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.binding.hasScheduledFrame, isTrue);
      tier.value = MaterialMotionTier.low;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('follows a tapped bar and lets go on the second tap', (
      tester,
    ) async {
      await pump(tester, record: week());
      // 10 to 16 minutes, today first.
      expect(find.bySemanticsLabel(RegExp('1 h 31 min')), findsOneWidget);
      // Two hours and 20 minutes in the seven days before.
      expect(find.text('49 min less than the 7 days before'), findsOneWidget);
      await tester.tapAt(bar(tester, 6, 7));
      await tester.pumpAndSettle();
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Mostly Song 0 by Aurora Lane'), findsOneWidget);
      expect(find.textContaining('Top artists · Today'), findsOneWidget);
      expect(find.text('Copper Fields'), findsNothing);
      await tester.tapAt(bar(tester, 6, 7));
      await tester.pumpAndSettle();
      expect(find.text('Last 7 days'), findsOneWidget);
      expect(find.text('Copper Fields'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('follows a finger that slides, and still scrolls', (
      tester,
    ) async {
      await pump(
        tester,
        record: [
          ...week(),
          {
            ...listeningRow(DateTime(now.year, now.month, now.day - 2), 9, 90),
            'title': 'A title that takes two lines of a phone all by itself',
          },
        ],
        size: const Size(412, 800),
      );
      final top = tester.getTopLeft(find.byType(ListeningBars)).dy;
      final finger = await tester.startGesture(bar(tester, 1, 7));
      await finger.moveBy(const Offset(24, 0));
      for (final index in [3, 4, 5]) {
        await finger.moveTo(bar(tester, index, 7));
        await tester.pump(const Duration(milliseconds: 16));
        // The words above change, the bars stay under the finger.
        expect(tester.getTopLeft(find.byType(ListeningBars)).dy, top);
      }
      expect(find.text('Mostly Song 1 by Copper Fields'), findsOneWidget);
      await finger.up();
      await tester.pumpAndSettle();

      await tester.dragFrom(bar(tester, 3, 7), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byType(ListeningBars)).dy,
        lessThan(top - 100),
      );
      expect(find.textContaining('Top artists · '), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('opens a month from the year and steps between months', (
      tester,
    ) async {
      final windows = await pump(tester, record: week());
      await tester.tap(find.text('${now.year}').first);
      await tester.pumpAndSettle();
      expect(windows.last, ListeningWindow.year(now.year));
      await tester.tapAt(bar(tester, now.month - 1, 12));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('See '));
      await tester.pumpAndSettle();
      expect(windows.last, ListeningWindow.month(now.year, now.month));
      expect(
        tester
            .widget<ListeningBars>(find.byType(ListeningBars))
            .chart
            .window
            .span,
        ListeningSpan.month,
      );
      expect(findByTooltip('Later'), findsOneWidget);
      // Days to come cannot be chosen.
      final last = ListeningWindow.month(now.year, now.month).days;
      await tester.tapAt(bar(tester, last - 1, last));
      await tester.pumpAndSettle();
      expect(find.text('Today'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('steps back to earlier days and forward again', (tester) async {
      final windows = await pump(tester, record: week());
      await tester.tap(findByTooltip('Later'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(windows, hasLength(1));
      await tester.tap(findByTooltip('Earlier'));
      await tester.pumpAndSettle();
      expect(windows.last, windows.first.step(-1));
      expect(find.text('Last 7 days'), findsNothing);
      await tester.tap(findByTooltip('Later'));
      await tester.pumpAndSettle();
      expect(find.text('Last 7 days'), findsOneWidget);
    });

    testWidgets('shows a first day without a comparison or a Rewind', (
      tester,
    ) async {
      await pump(tester, record: [listeningRow(now, 3, 4)]);
      expect(find.text('Your first day'), findsOneWidget);
      expect(find.textContaining('before'), findsNothing);
    });

    testWidgets('invites a first song, or recording while that is off', (
      tester,
    ) async {
      await pump(tester, record: const [], librarySongs: 12);
      expect(find.text('Nothing played yet'), findsOneWidget);
      expect(find.text('Shuffle library'), findsOneWidget);
      expect(find.text('Clear listening statistics'), findsNothing);
      expect(find.byType(ListeningBars), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await pump(tester, record: const []);
      expect(find.text('Shuffle library'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await pump(tester, record: const [], recording: false);
      expect(find.text('Recording is off'), findsOneWidget);
      expect(find.text('Turn on recording'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('is an adjustable chart for a screen reader and a keyboard', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, record: week());
      final chart = find.bySemanticsLabel('Listening time');
      expect(
        tester.getSemantics(chart),
        isSemantics(
          isSlider: true,
          hasIncreaseAction: true,
          hasDecreaseAction: true,
          value: '1 h 31 min',
        ),
      );
      Focus.of(
        tester.element(
          find.descendant(
            of: find.byType(ListeningBars),
            matching: find.byType(GestureDetector),
          ),
        ),
      ).requestFocus();
      await tester.pumpAndSettle();
      for (var i = 0; i < 2; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pumpAndSettle();
      }
      expect(tester.getSemantics(chart).value, endsWith(', 11 min'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(tester.getSemantics(chart).value, '1 h 31 min');
      semantics.dispose();
    });

    testWidgets('puts the chart beside its figures on a tablet', (
      tester,
    ) async {
      await pump(tester, record: week(), size: const Size(1200, 1000));
      final chart = tester.getRect(find.byType(ListeningBars));
      final label = tester.getRect(find.text('Last 7 days'));
      expect(chart.left, greaterThan(label.right));
      expect(chart.top, lessThan(label.top));
      // Turned upright, the chart goes below and keeps the chosen day.
      await tester.tapAt(bar(tester, 6, 7));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(800, 1200);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byType(ListeningBars)).top,
        greaterThan(tester.getRect(find.text('Today').first).bottom),
      );
      expect(tester.takeException(), isNull);
    });

    for (final (name, size, text) in [
      ('a small phone', const Size(320, 568), 1.0),
      ('large text', const Size(360, 780), 2.0),
      ('a phone on its side', const Size(780, 360), 1.3),
    ]) {
      testWidgets('moves and fits on $name', (tester) async {
        await pump(
          tester,
          record: week(),
          size: size,
          text: text,
          still: false,
        );
        for (final label in ['30 days', '${now.year}', '7 days']) {
          await tester.tap(find.text(label).first);
          // Interrupted before the bars have landed.
          await tester.pump(const Duration(milliseconds: 200));
        }
        await tester.pumpAndSettle();
        await tester.drag(
          find.byType(CustomScrollView),
          const Offset(0, -2000),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });
}
