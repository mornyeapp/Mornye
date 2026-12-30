import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/artist_picture_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/listening_rewind_screen.dart';
import 'package:mornye/screens/listening_statistics/mornye/all_songs_page.dart';
import 'package:mornye/screens/listening_statistics/mornye/chart_painter.dart';
import 'package:mornye/screens/listening_statistics/mornye/chart_stage.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_chart_view.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_head.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_lists.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_shares.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_states.dart';
import 'package:mornye/screens/listening_statistics/mornye/mornye_listening_page.dart';
import 'package:mornye/screens/listening_statistics/mornye/period_switch.dart';
import 'package:mornye/screens/listening_statistics/mornye/rolling_figure.dart';
import 'package:mornye/screens/listening_statistics_screen.dart';
import 'package:mornye/services/listening_chart.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/animation_utils.dart' show SkeletonBox;
import 'package:mornye/widgets/mornye_page_sheet.dart';

import 'support/listening_desk.dart';
import 'support/listening_year.dart';
import 'support/painted_objects.dart';
import 'support/tooltip_finder.dart';

const _phone = Size(411, 923);
const _tablet = Size(1067, 667);
const _computer = Size(1400, 850);

final _rows = listeningDeskYear();
final _weekWindow = ListeningWindow.week(listeningToday);

ListeningShares _sharesOf(ListeningWindow window) =>
    ListeningShares.of(listeningSpansOf(_rows, window));

final _week = _sharesOf(_weekWindow);

Future<void> _open(
  WidgetTester tester, {
  Size size = _phone,
  List<Map<String, Object?>>? rows,
  bool desktop = false,
  bool still = false,
  bool rtl = false,
  bool recording = true,
  bool settle = true,
  double text = 1,
  Locale locale = const Locale('en'),
  Duration wait = Duration.zero,
  bool Function()? fails,
  Widget home = const ListeningStatisticsScreen(),
}) {
  debugDesktopPlatformOverride = desktop;
  return pumpListeningDesk(
    tester,
    rows: rows ?? _rows,
    size: size,
    theme: MornyeTheme.build(Brightness.dark),
    desktop: desktop,
    still: still,
    rtl: rtl,
    recording: recording,
    settle: settle,
    text: text,
    locale: locale,
    wait: wait,
    fails: fails,
    home: home,
    overrides: [
      libraryArtistPictureProvider.overrideWith((ref, artist) async => null),
    ],
  );
}

final _chart = find.byType(ListeningChartView);

ChartStage _stage(WidgetTester tester) =>
    (tester
                .widget<CustomPaint>(
                  find.descendant(
                    of: _chart,
                    matching: find.byWidgetPredicate(
                      (widget) =>
                          widget is CustomPaint &&
                          widget.painter is ChartPainter,
                    ),
                  ),
                )
                .painter!
            as ChartPainter)
        .stage;

/// The middle of [bar] on the screen.
Offset _bar(WidgetTester tester, int bar, {bool rtl = false}) {
  final chart = tester.getRect(_chart);
  final stage = _stage(tester);
  final along = (bar + .5) * stage.slotOf(stage.page!.window);
  return Offset(rtl ? chart.right - along : chart.left + along, chart.top + 90);
}

/// The time in large digits.
String _figure(WidgetTester tester) =>
    tester.widget<RollingFigure>(find.byType(RollingFigure)).text;

String _time(int milliseconds) {
  final minutes = milliseconds ~/ 60000;
  return minutes < 60
      ? '$minutes min'
      : '${minutes ~/ 60} h ${minutes % 60} min';
}

List<String> _songs(WidgetTester tester) => [
  for (final row in tester.widgetList<ListeningSongRow>(
    find.byType(ListeningSongRow),
  ))
    row.total.track.title,
];

/// Opens the end of the page.
Future<void> _toEnd(WidgetTester tester) async {
  await tester.drag(
    find.byType(CustomScrollView),
    const Offset(0, -3000),
    warnIfMissed: false,
  );
  await tester.pumpAndSettle();
}

Future<TestGesture> _mouse(WidgetTester tester) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: const Offset(2, 2));
  addTearDown(mouse.removePointer);
  return mouse;
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('opens on the last seven days and who filled them', (
    tester,
  ) async {
    await _open(tester);
    expect(find.byType(MornyeListeningPage), findsOneWidget);
    expect(find.text('Last 7 days'), findsOneWidget);
    expect(_figure(tester), _time(_week.time()));
    final legend = find.byType(ListeningLegend);
    for (final (share, name) in [..._week.names, 'Others'].indexed) {
      expect(
        find.descendant(of: legend, matching: find.text(name!)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: legend,
          matching: find.text(_time(_week.time(share: share))),
        ),
        findsWidgets,
      );
    }
    expect(_songs(tester).first, _week.songs().first.track.title);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tap picks a day for the whole page, a second lets it go', (
    tester,
  ) async {
    final heights = <double>[];
    await _open(tester);
    double below() => tester.getTopLeft(find.byType(ListeningSongs)).dy;
    heights.add(below());
    await tester.tapAt(_bar(tester, 2));
    await tester.pumpAndSettle();
    heights.add(below());
    expect(find.text('Monday, December 21'), findsOneWidget);
    expect(_figure(tester), _time(_week.time(bar: 2)));
    expect(_songs(tester).first, _week.songs(bar: 2).first.track.title);
    expect(
      find.descendant(
        of: find.byType(ListeningLegend),
        matching: find.text(_time(_week.time(bar: 2, share: 0))),
      ),
      findsWidgets,
    );
    final stage = _stage(tester);
    expect(stage.page!.barAt(2).quiet.value, 0);
    expect(stage.page!.barAt(1).quiet.value, 1);

    await tester.tapAt(_bar(tester, 2));
    await tester.pumpAndSettle();
    expect(find.text('Last 7 days'), findsOneWidget);
    expect(_figure(tester), _time(_week.time()));
    // Nothing moves under the finger.
    expect(heights.toSet(), hasLength(1));
  });

  testWidgets('a day without music says so and keeps its room', (tester) async {
    await _open(tester);
    final artists = find.text('Top artists', skipOffstage: false);
    final before = tester.getTopLeft(artists).dy;
    expect(_week.time(bar: 3), 0);
    await tester.tapAt(_bar(tester, 3));
    await tester.pumpAndSettle();
    expect(_figure(tester), '0 min');
    expect(
      find.descendant(
        of: find.byType(ListeningSongs),
        matching: find.text('No music'),
      ),
      findsOneWidget,
    );
    expect(tester.getTopLeft(artists).dy, before);
  });

  testWidgets('a held finger walks along the days with a tick for each', (
    tester,
  ) async {
    final ticks = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') ticks.add(call.arguments);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await _open(tester);
    final finger = await tester.startGesture(_bar(tester, 0));
    await tester.pump(const Duration(milliseconds: 180));
    expect(_figure(tester), _time(_week.time(bar: 0)));
    for (final bar in [1, 2, 4]) {
      await finger.moveTo(_bar(tester, bar));
      await tester.pump(const Duration(milliseconds: 16));
      expect(_figure(tester), _time(_week.time(bar: bar)));
    }
    // The lists wait until the finger rests.
    expect(_songs(tester).first, _week.songs().first.track.title);
    await finger.up();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    expect(_songs(tester).first, _week.songs(bar: 4).first.track.title);
    expect(ticks, hasLength(4));
    // It walked and did not pull another week in.
    expect(_stage(tester).page!.window, _weekWindow);
  });

  testWidgets('a drag pulls the week before in and back out', (tester) async {
    await _open(tester);
    final before = _sharesOf(_weekWindow.step(-1));
    final finger = await tester.startGesture(_bar(tester, 2));
    await finger.moveBy(const Offset(30, 0));
    await finger.moveBy(const Offset(150, 0));
    await tester.pump(const Duration(milliseconds: 16));
    final stage = _stage(tester);
    expect(stage.view.value, lessThan(-.2));
    expect(stage.pages.keys, unorderedEquals([-1, 0]));
    await finger.up();
    await tester.pumpAndSettle();
    expect(_stage(tester).page!.window, _weekWindow.step(-1));
    expect(_figure(tester), _time(before.time()));

    // An artist of both weeks keeps the color.
    final names = _stage(tester).page!.shares.names;
    for (final (share, name) in _week.names.indexed) {
      if (before.names.contains(name)) expect(names[share], name);
    }

    await tester.tap(findByTooltip('Later'));
    await tester.pumpAndSettle();
    expect(_figure(tester), _time(_week.time()));
  });

  for (final still in [false, true]) {
    testWidgets('a cancelled pull keeps the week, still: $still', (
      tester,
    ) async {
      await _open(tester, still: still);
      final finger = await tester.startGesture(_bar(tester, 2));
      await finger.moveBy(const Offset(30, 0));
      await finger.moveBy(const Offset(150, 0));
      await tester.pump();
      final stage = _stage(tester);
      expect(stage.view.value, lessThan(-.2));
      expect(stage.pages.keys, contains(-1));
      await finger.cancel();
      await tester.pumpAndSettle();
      expect(stage.view.value, 0);
      expect(stage.page!.window, _weekWindow);
      expect(stage.pages.keys, [0]);
      expect(_figure(tester), _time(_week.time()));
    });
  }

  testWidgets('a new drag catches a moving chart where it is', (tester) async {
    await _open(tester);
    await tester.tap(findByTooltip('Earlier'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 48));
    final stage = _stage(tester);
    final caught = stage.view.value;
    expect(caught, inExclusiveRange(-1, 0));
    final finger = await tester.startGesture(_bar(tester, 3));
    await finger.moveBy(const Offset(30, 0));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(microseconds: 8333));
      expect(stage.view.value, caught);
    }
    await finger.moveBy(const Offset(6, 0));
    await tester.pump();
    expect(stage.view.value, closeTo(caught - 6 / stage.width, .0001));
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(stage.view.value, -1);
    expect(stage.page!.window, _weekWindow.step(-1));
  });

  testWidgets('past today the chart only gives a little', (tester) async {
    await _open(tester);
    final finger = await tester.startGesture(_bar(tester, 5));
    await finger.moveBy(const Offset(-30, 0));
    await finger.moveBy(const Offset(-170, 0));
    await tester.pump(const Duration(milliseconds: 16));
    expect(_stage(tester).view.value, inExclusiveRange(0, .2));
    await finger.up();
    await tester.pumpAndSettle();
    expect(_stage(tester).view.value, 0);
    expect(_figure(tester), _time(_week.time()));
  });

  testWidgets('a tap on an artist shows only them, in a scale of their own', (
    tester,
  ) async {
    await _open(tester);
    final name = _week.names[1]!;
    final entry = find.descendant(
      of: find.byType(ListeningLegend),
      matching: find.text(name),
    );
    final whole = _stage(tester).top.value;
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.text('$name · Last 7 days'), findsOneWidget);
    expect(_figure(tester), _time(_week.time(share: 1)));
    expect(_songs(tester), [
      for (final song in _week.songs(share: 1).take(_songs(tester).length))
        song.track.title,
    ]);
    final stage = _stage(tester);
    expect(stage.top.value, lessThan(whole));
    expect(stage.page!.barAt(0).shares[0].value, 0);

    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(_figure(tester), _time(_week.time()));
    expect(_stage(tester).top.value, whole);
  });

  testWidgets('seven days turn into thirty and into the year', (tester) async {
    await _open(tester);
    final friday = _stage(tester).page!.barAt(6);
    await tester.tap(find.text('30 days'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 120));
    final stage = _stage(tester);
    expect(stage.page!.barAt(29), same(friday));
    expect(stage.resting, isFalse);
    await tester.pumpAndSettle();
    expect(
      _figure(tester),
      _time(_sharesOf(ListeningWindow.thirtyDays(listeningToday)).time()),
    );

    await tester.tap(find.text('2026'));
    await tester.pumpAndSettle();
    expect(_stage(tester).page!.window, ListeningWindow.year(2026));
    expect(_stage(tester).averageShown.value, 0);
    expect(find.text('This year'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with reduced motion everything is at its place at once', (
    tester,
  ) async {
    await _open(tester, still: true);
    await tester.tap(find.text('30 days'));
    await tester.pump();
    await tester.pump();
    final stage = _stage(tester);
    expect(stage.page!.window, ListeningWindow.thirtyDays(listeningToday));
    expect(stage.resting, isTrue);
    await tester.tapAt(_bar(tester, 28));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(_stage(tester).page!.barAt(1).quiet.value, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('a day that lights up does not paint the page again', (
    tester,
  ) async {
    await _open(tester, size: _computer, desktop: true);
    final mouse = await _mouse(tester);
    await mouse.moveTo(_bar(tester, 1));
    await tester.pumpAndSettle();
    final painted = await paintedObjects(() async {
      await mouse.moveTo(_bar(tester, 2));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    });
    final songs = tester.renderObject(find.byType(ListeningSongs));
    expect(painted, isNot(contains(songs)));
  });

  testWidgets('all top songs open on a page of their own', (tester) async {
    await _open(tester);
    await tester.tap(find.text('Top songs'));
    await tester.pumpAndSettle();
    final page = tester.widget<ListeningAllSongsPage>(
      find.byType(ListeningAllSongsPage),
    );
    expect(page.songs, hasLength(_week.songs().length));
    expect(page.period, 'Last 7 days');
    expect(tester.takeException(), isNull);
  });

  for (final desktop in [false, true]) {
    testWidgets('the menu of a song asks before it leaves the statistics '
        '(computer: $desktop)', (tester) async {
      await _open(tester, desktop: desktop, size: desktop ? _computer : _phone);
      final song = find.text(_songs(tester).first);
      await (desktop
          ? tester.tap(
              song,
              buttons: kSecondaryButton,
              kind: PointerDeviceKind.mouse,
            )
          : tester.longPress(song));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove from statistics'));
      await tester.pumpAndSettle();
      expect(find.textContaining('(Last 7 days)?'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a screen reader hears the day and steps to the next', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _open(tester);
    final node = find.semantics.byLabel('Listening time');
    expect(node.evaluate().single.value, _time(_week.time()));
    tester.semantics.performAction(node, SemanticsAction.decrease);
    await tester.pumpAndSettle();
    expect(node.evaluate().single.value, 'Today, ${_time(_week.time(bar: 6))}');
    tester.semantics.performAction(node, SemanticsAction.decrease);
    await tester.pumpAndSettle();
    expect(node.evaluate().single.value, startsWith('Thursday, December 24'));
    semantics.dispose();
  });

  group('at the end', () {
    testWidgets('the recording switch turns recording off', (tester) async {
      await _open(tester);
      final container = ProviderScope.containerOf(tester.element(_chart));
      await _toEnd(tester);
      expect(find.byType(ListeningRewindStrip), findsOneWidget);
      await tester.tap(find.text('Record listening'));
      await tester.pump();
      expect(
        container.read(settingsProvider).listeningStatisticsEnabled,
        isFalse,
      );
      await tester.pumpAndSettle();
    });

    testWidgets('clearing asks first', (tester) async {
      await _open(tester);
      await _toEnd(tester);
      await tester.tap(find.text('Clear listening statistics'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Delete all listening statistics on this device?'),
        findsOneWidget,
      );
    });
  });

  group('without music', () {
    testWidgets('the page says what will be here', (tester) async {
      await _open(tester, rows: const []);
      expect(find.text('Nothing played yet'), findsOneWidget);
      expect(find.byType(PeriodSwitch), findsNothing);
      expect(_chart, findsNothing);
      expect(find.text('Record listening'), findsOneWidget);
      expect(find.text('Clear listening statistics'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('recording that is off can be turned on there', (tester) async {
      await _open(tester, rows: const [], recording: false);
      expect(find.text('Recording is off'), findsOneWidget);
      await tester.tap(find.text('Turn on recording'));
      await tester.pumpAndSettle();
      expect(find.text('Nothing played yet'), findsOneWidget);
    });
  });

  testWidgets('a record that cannot be read offers to try again', (
    tester,
  ) async {
    var fails = true;
    await _open(tester, fails: () => fails);
    expect(find.text('Could not load listening statistics'), findsOneWidget);
    expect(_chart, findsNothing);
    fails = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(_figure(tester), _time(_week.time()));
  });

  for (final (name, size, desktop) in [
    ('phone', _phone, false),
    ('tablet', _tablet, false),
    ('computer', _computer, true),
  ]) {
    testWidgets('nothing jumps when the record arrives on a $name', (
      tester,
    ) async {
      await _open(
        tester,
        size: size,
        desktop: desktop,
        // A first day: the test's wide letters would set a comparison in two
        // lines.
        rows: [
          for (final row in _rows)
            if (row['day'] == '2026-12-25') row,
        ],
        wait: const Duration(milliseconds: 400),
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(ListeningChartSkeleton), findsOneWidget);
      final loading = tester.getTopLeft(find.byType(ListeningSongsSkeleton));
      await tester.pumpAndSettle();
      expect(find.byType(SkeletonBox), findsNothing);
      final songs = tester.getTopLeft(find.byType(ListeningSongs));
      expect((songs - loading).distance, lessThan(1.5));
    });

    testWidgets('large text and long words fit on a $name', (tester) async {
      for (final locale in ['en', 'de', 'ru']) {
        await tester.pumpWidget(const SizedBox());
        await _open(
          tester,
          size: size,
          desktop: desktop,
          text: 2,
          locale: Locale(locale),
        );
        await tester.tapAt(_bar(tester, 2));
        await tester.pumpAndSettle();
        await _toEnd(tester);
        expect(tester.takeException(), isNull, reason: locale);
      }
    });

    testWidgets('right to left the days run from the right on a $name', (
      tester,
    ) async {
      await _open(tester, size: size, desktop: desktop, rtl: true);
      await tester.tapAt(_bar(tester, 0, rtl: true));
      await tester.pumpAndSettle();
      expect(_figure(tester), _time(_week.time(bar: 0)));
      final stage = _stage(tester);
      expect(stage.page!.barAt(0).quiet.value, 0);
      expect(stage.page!.barAt(1).quiet.value, 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a tablet has the songs beside the chart', (tester) async {
    await _open(tester, size: _tablet);
    final chart = tester.getRect(_chart);
    final songs = tester.getRect(find.byType(ListeningSongs));
    expect(songs.left, greaterThan(chart.right));
    expect(songs.top, lessThan(chart.top));
    // The switch shares the title's row.
    expect(
      tester.getCenter(find.byType(PeriodSwitch)).dy,
      closeTo(tester.getCenter(find.text('Listening statistics').last).dy, 24),
    );

    await tester.pumpWidget(const SizedBox());
    await _open(tester, size: const Size(667, 1067));
    expect(
      tester.getRect(find.byType(ListeningSongs)).top,
      greaterThan(tester.getRect(_chart).bottom),
    );
  });

  testWidgets('a sheet, as Settings on a tablet, keeps the periods', (
    tester,
  ) async {
    await _open(
      tester,
      size: _tablet,
      home: MornyePageSheetScope(
        close: () {},
        newScrollController: ScrollController.new,
        child: const ListeningStatisticsScreen(),
      ),
    );
    final periods = tester.getRect(find.byType(PeriodSwitch));
    expect(periods.bottom, lessThan(tester.getRect(_chart).top));
    expect(periods.width, lessThanOrEqualTo(420));
    expect(periods.center.dx, closeTo(_tablet.width / 2, 1));
    await tester.tap(find.text('30 days'));
    await tester.pumpAndSettle();
    expect(
      _figure(tester),
      _time(_sharesOf(ListeningWindow.thirtyDays(listeningToday)).time()),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tablet fits the page at either interface scale', (
    tester,
  ) async {
    for (final size in const [
      Size(1194, 834),
      Size(995, 695),
      Size(834, 1194),
      Size(695, 995),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await _open(tester, size: size);
      final songs = tester.getRect(find.byType(ListeningSongs));
      final chart = tester.getRect(_chart);
      if (size.width > size.height) {
        expect(songs.left, greaterThan(chart.right), reason: '$size');
      } else {
        expect(songs.top, greaterThan(chart.bottom), reason: '$size');
      }
      expect(songs.right, lessThanOrEqualTo(size.width), reason: '$size');
      expect(tester.takeException(), isNull, reason: '$size');
    }
  });

  group('on a computer', () {
    testWidgets('pointing at a day tells about it and changes nothing', (
      tester,
    ) async {
      await _open(tester, size: _computer, desktop: true);
      final mouse = await _mouse(tester);
      await mouse.moveTo(_bar(tester, 2));
      await tester.pumpAndSettle();
      expect(find.text('Monday, December 21'), findsOneWidget);
      expect(find.text(_time(_week.time(bar: 2))), findsWidgets);
      expect(_figure(tester), _time(_week.time()));
      expect(_stage(tester).page!.barAt(2).lit.value, 1);
      await mouse.moveTo(const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(find.text('Monday, December 21'), findsNothing);
    });

    testWidgets('a click picks a day and a drag walks along them', (
      tester,
    ) async {
      await _open(tester, size: _computer, desktop: true);
      await tester.tapAt(_bar(tester, 1), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(_figure(tester), _time(_week.time(bar: 1)));
      final mouse = await tester.startGesture(
        _bar(tester, 0),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveTo(_bar(tester, 2));
      await mouse.moveTo(_bar(tester, 4));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(_figure(tester), _time(_week.time(bar: 4)));
      expect(_stage(tester).page!.window, _weekWindow);
    });

    testWidgets('arrow keys walk on into the week before, Escape goes back', (
      tester,
    ) async {
      await _open(tester, size: _computer, desktop: true);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(_figure(tester), _time(_week.time(bar: 0)));
      await _press(tester, LogicalKeyboardKey.arrowLeft);
      expect(_stage(tester).page!.window, _weekWindow.step(-1));
      expect(find.text('Friday, December 18'), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.escape);
      expect(find.text('Friday, December 18'), findsNothing);

      final artist = _stage(tester).page!.shares.names.first!;
      await tester.tap(
        find.descendant(
          of: find.byType(ListeningLegend),
          matching: find.text(artist),
        ),
      );
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.arrowLeft);
      expect(find.text('$artist · Friday, December 18'), findsOneWidget);
      // One step at a time: the day, then the artist.
      await _press(tester, LogicalKeyboardKey.escape);
      expect(_stage(tester).page!.barAt(0).quiet.value, 0);
      expect(find.textContaining('$artist · '), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.escape);
      expect(find.textContaining('$artist · '), findsNothing);
    });

    testWidgets('a narrow window puts the songs under the chart', (
      tester,
    ) async {
      await _open(tester, size: const Size(700, 700), desktop: true);
      expect(
        tester.getRect(find.byType(ListeningSongs)).top,
        greaterThan(tester.getRect(_chart).bottom),
      );
      expect(find.byType(PeriodSwitch), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('the last period stays until the next is read', (tester) async {
    await _open(tester, wait: const Duration(milliseconds: 100));
    await tester.tap(find.text('30 days'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(_figure(tester), _time(_week.time()));
    expect(find.byType(SkeletonBox), findsNothing);
    await tester.pumpAndSettle();
    expect(_stage(tester).page!.window.span, ListeningSpan.thirtyDays);
  });

  testWidgets('the first minutes of a record show as seconds', (tester) async {
    await _open(
      tester,
      rows: [
        {...listeningRow(listeningToday, 1, 0), 'milliseconds': 20000},
      ],
    );
    expect(_figure(tester), '20 seconds');
    expect(find.text('0 min'), findsNothing);
    expect(findByTooltip('Earlier'), findsOneWidget);
    expect(find.byType(ListeningStatisticsScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
