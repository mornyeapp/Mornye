import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/arrival_day.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/home_stage/home_stage.dart';
import 'package:mornye/widgets/home_stage/shared_run.dart';
import 'package:mornye/widgets/home_stage/stage_layout.dart';
import 'package:mornye/widgets/home_stage/stage_songs.dart';
import 'package:mornye/widgets/progress_wave.dart';

import 'support/pump_frames.dart';
import 'support/tooltip_finder.dart';

Widget _app(Widget child, {bool still = false, TextDirection? direction}) =>
    ProviderScope(
      child: MaterialApp(
        theme: AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, page) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: Directionality(
            textDirection: direction ?? Directionality.of(context),
            child: page!,
          ),
        ),
        home: Scaffold(
          body: Align(alignment: Alignment.topCenter, child: child),
        ),
      ),
    );

/// What a stage of `Pick 0` to `Pick [count]` was asked for.
class _Asked {
  final opened = <String>[];
  final played = <String>[];
  final fronts = <String>[];
  final menus = <String>[];
  final songs = <String>[];
}

Future<_Asked> _open(
  WidgetTester tester, {
  int count = 5,
  double width = 400,
  bool still = false,
  bool desktop = false,
  TextDirection? direction,
  StageNow? now,
  int frames = 20,
  double textScale = 1,
  StageSongs Function(_Asked asked, int pick)? songs,
}) async {
  tester.view.physicalSize = Size(width, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  debugDesktopPlatformOverride = desktop;
  addTearDown(() => debugDesktopPlatformOverride = null);
  final asked = _Asked();
  await tester.pumpWidget(
    _app(
      still: still,
      direction: direction,
      HomeStage(
        onFront: (pick) => asked.fronts.add(pick.id),
        picks: [
          for (var i = 0; i < count; i++)
            StagePick(
              id: '$i',
              title: 'Pick $i',
              details: 'About $i',
              covers: [(context, side) => const ColoredBox(color: Colors.teal)],
              now: i == 0 ? now : null,
              songs: songs?.call(asked, i),
              onOpen: () => asked.opened.add('$i'),
              onPlay: (_) => asked.played.add('$i'),
              onMenu: (_, _) => asked.menus.add('$i'),
            ),
        ],
      ),
    ),
  );
  await pumpFrames(tester, frames);
  return asked;
}

/// `Song [pick].1` to `Song [pick].3`, with a name too long for its row.
StageSongs _songsOf(_Asked asked, int pick) =>
    (_, most) => [
      for (var i = 1; i <= most; i++)
        StageSong(
          title: 'Song $pick.$i',
          artist: 'An artist of song $i and everyone who sang along with them',
          piece: i - 1,
          onPlay: (_) => asked.songs.add('$pick.$i'),
        ),
    ];

/// The picture of pick [index], or nothing where it is out of sight.
Finder _picture(int index) => find.byKey(ValueKey('$index'));

Future<void> _swipe(WidgetTester tester, double by) async {
  await tester.drag(find.byType(HomeStage), Offset(by, 0));
  await pumpFrames(tester);
}

void main() {
  group('the stage divides its width', () {
    // A small phone, a phone, a tablet upright and lying, a computer.
    for (final width in [270.0, 368.0, 700.0, 1040.0, 1500.0]) {
      test('${width.round()} wide without a gap or an overlap', () {
        final form = StageForm.of(width);
        for (final count in [1, 2, 3, 7, 12]) {
          for (var along = 0.0; along <= count - 1; along += 0.25) {
            final places = form.places(along, count, width);
            expect(places, hasLength(count));
            final seen = [
              for (final place in places)
                if (place.width > 0.01) place,
            ];
            final taken = seen.fold(0.0, (sum, place) => sum + place.width);
            expect(taken, lessThanOrEqualTo(width + 0.01));
            if (along != along.roundToDouble()) continue;
            expect(
              taken + StageForm.gap * (seen.length - 1),
              moreOrLessEquals(width, epsilon: 0.01),
            );
            expect(places[along.toInt()].front, 1);
            expect(
              places[along.toInt()].width,
              moreOrLessEquals(form.frontWidth(width, count), epsilon: 0.01),
            );
          }
        }
      });
    }

    test('a strip under the pointer takes room from its neighbours only', () {
      const width = 1500.0;
      final form = StageForm.of(width);
      final rest = form.places(2, 9, width);
      final hovered = form.places(2, 9, width, hovered: 4);
      expect(hovered[4].width, rest[4].width + StageForm.reach);
      expect(hovered[2].start, rest[2].start);
      expect(hovered[2].width, moreOrLessEquals(rest[2].width));
      expect(form.frontEnd(2, 9, width), rest[2].start + rest[2].width);
    });
  });

  group('the stage', () {
    testWidgets('plays what is in front, and a tap on it opens it', (
      tester,
    ) async {
      final asked = await _open(tester);
      expect(asked.fronts, ['0']);
      await tester.tap(findByTooltip('Play'));
      await tester.tapAt(tester.getTopLeft(_picture(0)) + const Offset(60, 60));
      await pumpFrames(tester);
      expect(asked.played, ['0']);
      expect(asked.opened, ['0']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a swipe and a tap on a strip turn it, one Play for all', (
      tester,
    ) async {
      final asked = await _open(tester);
      final play = tester.getCenter(findByTooltip('Play'));
      await _swipe(tester, -240);
      expect(asked.fronts, ['0', '1']);
      await tester.tap(findByTooltip('Play'));

      // The strip at the trailing edge is the next picture.
      final stage = tester.getRect(find.byType(HomeStage));
      await tester.tapAt(Offset(stage.right - 20, stage.top + 80));
      await pumpFrames(tester);
      expect(asked.fronts, ['0', '1', '2']);
      expect(asked.opened, isEmpty);
      await tester.tap(findByTooltip('Play'));
      expect(asked.played, ['1', '2']);
      // Play has not moved.
      expect(
        (tester.getCenter(findByTooltip('Play')) - play).distance,
        lessThan(1),
      );
      await _swipe(tester, 240);
      expect(asked.fronts.last, '1');
      expect(tester.takeException(), isNull);
    });

    testWidgets('it comes back with the picture it was turned to', (
      tester,
    ) async {
      await _open(tester);
      await _swipe(tester, -240);
      await tester.pumpWidget(_app(const SizedBox()));
      expect(find.byType(HomeStage), findsNothing);
      final asked = await _open(tester);
      expect(asked.fronts, ['1']);

      // Playing the first one keeps it in front as well.
      await _swipe(tester, 240);
      await tester.tap(findByTooltip('Play'));
      await tester.pumpWidget(_app(const SizedBox()));
      expect((await _open(tester)).fronts, ['0']);
      await _swipe(tester, -240);

      // Unless that one is gone.
      await _swipe(tester, -240);
      await tester.pumpWidget(_app(const SizedBox()));
      expect((await _open(tester, count: 2)).fronts, ['0']);
    });

    testWidgets('a picture that joins opens beside the others, not over them', (
      tester,
    ) async {
      await _open(tester, count: 1);
      await _open(tester, count: 3, frames: 0);
      var seen = 0;
      for (var frame = 0; frame < 40; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (_picture(1).evaluate().isEmpty) continue;
        final joins = tester.getRect(_picture(1));
        if (joins.width < 1) continue;
        seen++;
        expect(joins.left, greaterThan(tester.getRect(_picture(0)).center.dx));
      }
      expect(seen, greaterThan(10));
    });

    testWidgets('one swipe turns one picture, however fast', (tester) async {
      final asked = await _open(tester);
      await tester.fling(find.byType(HomeStage), const Offset(-300, 0), 6000);
      await pumpFrames(tester);
      expect(asked.fronts, ['0', '1']);
    });

    testWidgets('turns the other way where reading runs right to left', (
      tester,
    ) async {
      final asked = await _open(tester, direction: TextDirection.rtl);
      final stage = tester.getRect(find.byType(HomeStage));
      expect(
        tester.getCenter(findByTooltip('Play')).dx,
        lessThan(stage.center.dx),
      );
      await _swipe(tester, 240);
      expect(asked.fronts, ['0', '1']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('turns at once without animations', (tester) async {
      final asked = await _open(tester, still: true);
      final stage = tester.getRect(find.byType(HomeStage));
      await tester.tapAt(Offset(stage.right - 20, stage.top + 80));
      await tester.pump();
      await tester.pump();
      await tester.tap(findByTooltip('Play'));
      expect(asked.played, ['1']);
      expect(asked.fronts.last, '1');
    });

    testWidgets('a computer turns it by click and arrow key, not by a mouse '
        'drag', (tester) async {
      final asked = await _open(tester, width: 1280, desktop: true);
      await tester.drag(
        find.byType(HomeStage),
        const Offset(-300, 0),
        kind: PointerDeviceKind.mouse,
      );
      await pumpFrames(tester);
      expect(asked.fronts, ['0']);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await pumpFrames(tester);
      expect(asked.fronts, ['0', '1']);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(asked.opened, ['1']);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await pumpFrames(tester);
      expect(asked.fronts.last, '0');
      expect(tester.takeException(), isNull);
    });

    testWidgets('holding a picture opens its menu', (tester) async {
      final asked = await _open(tester);
      await tester.longPressAt(
        tester.getTopLeft(_picture(0)) + const Offset(60, 60),
      );
      await pumpFrames(tester);
      expect(asked.menus, ['0']);
      expect(asked.opened, isEmpty);
    });

    testWidgets('says and draws the song on air, and offers Pause', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _open(
        tester,
        still: true,
        now: const StageNow(
          song: 'Song on air',
          artist: 'Its artist',
          duration: Duration(minutes: 3),
          playing: true,
        ),
      );
      expect(find.text('Song on air, Its artist'), findsOneWidget);
      expect(find.byType(ProgressWave), findsOneWidget);
      expect(findByTooltip('Pause'), findsOneWidget);
      expect(find.bySemanticsLabel('Pause, Pick 0'), findsOneWidget);
      semantics.dispose();
    });

    for (final direction in TextDirection.values) {
      testWidgets('names the first songs beside the covers, clear of Play '
          '(${direction.name})', (tester) async {
        final semantics = tester.ensureSemantics();
        final asked = await _open(
          tester,
          width: 1140,
          desktop: true,
          direction: direction,
          songs: _songsOf,
        );
        final play = tester.getRect(findByTooltip('Play'));
        for (var i = 1; i <= 3; i++) {
          final row = tester.getRect(
            find.ancestor(
              of: find.text('Song 0.$i'),
              matching: find.byType(InkWell),
            ),
          );
          final near = Offset(
            play.center.dx.clamp(row.left, row.right),
            play.center.dy.clamp(row.top, row.bottom),
          );
          expect(
            (near - play.center).distance,
            greaterThan(play.width / 2 + 8),
            reason: 'row $i',
          );
        }
        // Only the picture in front names its songs.
        expect(find.text('Song 1.1'), findsNothing);
        await tester.tap(find.text('Song 0.2'));
        await pumpFrames(tester);
        expect(asked.songs, ['0.2']);
        expect(asked.opened, isEmpty);
        expect(
          find.semantics.byLabel(RegExp('^Song 0.3, An artist')),
          findsOne,
        );
        expect(tester.takeException(), isNull);
        semantics.dispose();
      });
    }

    testWidgets('a phone keeps the songs to their page', (tester) async {
      await _open(tester, songs: _songsOf);
      expect(find.text('Song 0.1'), findsNothing);
    });

    testWidgets('names only the songs that fit under large text', (
      tester,
    ) async {
      await _open(tester, width: 900, textScale: 1.6, songs: _songsOf);
      expect(find.text('Song 0.1'), findsOneWidget);
      expect(find.text('Song 0.3'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the arrows go on from a song with the focus', (tester) async {
      final asked = await _open(
        tester,
        width: 1140,
        desktop: true,
        songs: _songsOf,
      );
      for (var i = 0; i < 2; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await pumpFrames(tester);
      expect(asked.songs, ['0.1']);
      for (final front in ['1', '2']) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await pumpFrames(tester);
        expect(asked.fronts.last, front);
      }
    });

    testWidgets('one pick fills it alone', (tester) async {
      final asked = await _open(tester, count: 1);
      expect(tester.getSize(_picture(0)).width, 400);
      await _swipe(tester, -240);
      expect(asked.fronts, ['0']);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('the tile that grows takes its room from the others alike', (
    tester,
  ) async {
    Widget run(int? grown) => _app(
      SizedBox(
        width: 320,
        child: SharedRun(
          axis: Axis.horizontal,
          height: 56,
          gap: 10,
          grown: grown,
          extra: (_) => 40,
          children: [
            for (var i = 0; i < 3; i++) SizedBox.expand(key: ValueKey('t$i')),
          ],
        ),
      ),
    );
    double width(int index) =>
        tester.getSize(find.byKey(ValueKey('t$index'))).width;
    await tester.pumpWidget(run(null));
    expect([for (var i = 0; i < 3; i++) width(i)], [100, 100, 100]);

    await tester.pumpWidget(run(1));
    for (var frame = 0; frame < 40; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(width(0) + width(1) + width(2), moreOrLessEquals(300));
      expect(width(0), moreOrLessEquals(width(2)));
    }
    await pumpFrames(tester);
    expect(width(1), moreOrLessEquals(140, epsilon: 0.5));
    expect(width(0), moreOrLessEquals(80, epsilon: 0.5));
  });

  test('the words of a mix read on its shapes\' ground, whatever its '
      'cover', () {
    for (final brightness in Brightness.values) {
      for (final (seed, variant) in [
        (Colors.grey, DynamicSchemeVariant.monochrome),
        (Colors.teal, DynamicSchemeVariant.tonalSpot),
        (Colors.amber, DynamicSchemeVariant.tonalSpot),
        (Colors.deepPurple, DynamicSchemeVariant.tonalSpot),
      ]) {
        final scheme = ColorScheme.fromSeed(
          seedColor: seed,
          brightness: brightness,
          dynamicSchemeVariant: variant,
        );
        final lights = [
          stageField(scheme).computeLuminance() + 0.05,
          scheme.onSecondaryContainer.computeLuminance() + 0.05,
        ]..sort();
        expect(
          lights.last / lights.first,
          greaterThan(4.5),
          reason: '$seed $brightness',
        );
      }
    }
  });

  testWidgets('a song says the day it arrived', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (inner) {
            context = inner;
            return const SizedBox();
          },
        ),
      ),
    );
    // A Saturday.
    final now = DateTime(2026, 12, 26, 0, 30);
    String day(DateTime at) => arrivalDay(context, at, now: now);
    expect(day(DateTime(2026, 12, 26, 0, 10)), 'Today');
    expect(day(DateTime(2026, 12, 25, 23, 50)), 'Yesterday');
    expect(day(DateTime(2026, 12, 24)), 'Thursday');
    expect(day(DateTime(2026, 12, 20)), 'Sunday');
    expect(day(DateTime(2026, 12, 19)), 'December');
    expect(day(DateTime(2025, 12, 19)), 'December 2025');
    // A clock set back does not name a day to come.
    expect(day(DateTime(2026, 12, 28)), 'Today');
  });
}
