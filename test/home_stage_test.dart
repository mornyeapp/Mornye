import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/utils/arrival_day.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/home_stage/cover_kick.dart';
import 'package:mornye/widgets/home_stage/home_stage.dart';
import 'package:mornye/widgets/home_stage/playing_tile.dart';
import 'package:mornye/widgets/home_stage/shared_run.dart';
import 'package:mornye/widgets/home_stage/stage_layout.dart';
import 'package:mornye/widgets/home_stage/stage_songs.dart';
import 'package:mornye/widgets/progress_wave.dart';

import 'support/painted_objects.dart';
import 'support/pump_frames.dart';
import 'support/tooltip_finder.dart';

/// Answers when the test says so.
class _LatePalette extends PlayerArtworkPalette {
  static final red = ColorScheme.fromSeed(seedColor: Colors.red);
  final scheme = Completer<ColorScheme?>();

  @override
  ColorScheme? peek(String source, Brightness brightness) => null;

  @override
  Future<ColorScheme?> resolve(String source, Brightness brightness) =>
      scheme.future;
}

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
  testWidgets('a held progress wave keeps its phase across a wide row', (
    tester,
  ) async {
    final phase = DecorativePhase(const Duration(seconds: 2))..start();
    final progress = ValueNotifier(.4);
    addTearDown(progress.dispose);
    addTearDown(phase.dispose);
    await tester.pump(DecorativePhase.interval * 7);
    final held = phase.value;
    final painter = ProgressWavePainter(
      progress: progress,
      phase: phase,
      moving: false,
      swell: 1,
      color: Colors.teal,
      textDirection: TextDirection.ltr,
    );
    var repaints = 0;
    void count() => repaints++;
    painter.addListener(count);
    await tester.pump(DecorativePhase.interval * 8);
    phase.stop();
    expect(phase.value, isNot(held));
    expect(repaints, 0);
    progress.value = .9;
    expect(repaints, 1);
    painter.removeListener(count);

    const size = Size(1600, 16);
    final canvas = TestRecordingCanvas();
    painter.paint(canvas, size);
    final draw = canvas.invocations.singleWhere(
      (call) => call.invocation.memberName == #drawPath,
    );
    final path = draw.invocation.positionalArguments.first as Path;
    final wave = path.computeMetrics().single;
    // Compare with the sine at the centre of the stroke and both tapers.
    final end = 2 + (size.width - 4) * progress.value;
    final expected = Path()..moveTo(2, 8);
    for (var x = 2.0; x < end; x += 1.5) {
      final near = math.min(1.0, math.min(x - 2, end - x) / 9);
      final y = 8 + 3.4 * math.sin(((x - 2) / 20 - held) * 2 * math.pi) * near;
      expected.lineTo(x, y);
    }
    expected.lineTo(end, 8);
    final sine = expected.computeMetrics().single;
    expect(wave.length, closeTo(sine.length, .01));
    for (final at in [4.0, wave.length / 2, wave.length - 4]) {
      final point = wave.getTangentForOffset(at)!.position;
      final target = sine.getTangentForOffset(at)!.position;
      expect((point - target).distance, lessThan(.01));
    }
  });

  testWidgets('shuffle turns covers without rebuilding and can stop early', (
    tester,
  ) async {
    const picture = ValueKey('picture');
    Future<void> show(MaterialMotionTier tier, {bool still = false}) =>
        tester.pumpWidget(
          _app(
            still: still,
            MaterialMotionScope(
              tier: tier,
              child: const CoverKickHost(
                child: SizedBox.square(
                  dimension: 120,
                  child: KickedCover(
                    index: 1,
                    swell: 0.45,
                    child: ColoredBox(key: picture, color: Colors.teal),
                  ),
                ),
              ),
            ),
          ),
        );
    final cover = find.byKey(picture);
    Future<void> shuffle() async {
      final context = tester.element(cover);
      CoverKick.maybeOf(context)!.kick(context);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }

    await show(MaterialMotionTier.high);
    await tester.pumpAndSettle();
    final rest = tester.getTopLeft(cover);
    await shuffle();
    final before = tester.getTopLeft(cover);
    expect(before, isNot(rest));
    final built = await builtWidgets(() => pumpFrames(tester, 6));
    expect(tester.getTopLeft(cover), isNot(before));
    expect(built, isNot(contains(AnimatedBuilder)));
    await show(MaterialMotionTier.mid);
    expect(tester.getTopLeft(cover), rest);
    await shuffle();
    expect(tester.getTopLeft(cover), rest);
    await show(MaterialMotionTier.flagship, still: true);
    await shuffle();
    expect(tester.getTopLeft(cover), rest);
    await show(MaterialMotionTier.flagship);
    await shuffle();
    expect(tester.getTopLeft(cover), isNot(rest));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(cover), rest);
  });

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
            final front = places[along.toInt()];
            expect(
              form.frontEnd(along, count, width),
              moreOrLessEquals(front.start + front.width),
            );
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

    test('the next strip wins a tie on either side of the front', () {
      const width = 1500.0;
      final form = StageForm.of(width);
      final rest = form.places(6, 9, width);
      expect([
        for (final i in [7, 5, 8, 4, 3]) rest[i].width,
      ], form.strips);
      final hovered = form.places(6, 9, width, hovered: 4);
      expect(hovered[4].width, rest[4].width + StageForm.reach);
      expect(hovered[6].start, moreOrLessEquals(rest[6].start));
      expect(hovered[7].width, rest[7].width);
      expect(hovered[8].width, rest[8].width);
    });
  });

  group('the stage', () {
    testWidgets('a held Play is cancelled when the front changes', (
      tester,
    ) async {
      final asked = await _open(tester, count: 2);
      final stage = tester.widget<HomeStage>(find.byType(HomeStage));
      final play = findByTooltip('Play');
      final hand = await tester.startGesture(tester.getCenter(play));
      await tester.pumpWidget(
        _app(HomeStage(picks: stage.picks.reversed.toList())),
      );
      await hand.up();
      expect(asked.played, isEmpty);
      await pumpFrames(tester);
      await tester.tap(play);
      expect(asked.played, ['1']);
    });

    for (final gesture in ['Play', 'tap', 'hold', 'swipe']) {
      testWidgets('leaving the stage cancels a $gesture in progress', (
        tester,
      ) async {
        final asked = await _open(tester, count: 2);
        final stage = tester.widget<HomeStage>(find.byType(HomeStage));
        Future<void> show(bool visible) =>
            tester.pumpWidget(_app(TickerMode(enabled: visible, child: stage)));
        await show(true);
        await pumpFrames(tester);
        final hand = await tester.startGesture(
          gesture == 'Play'
              ? tester.getCenter(findByTooltip('Play'))
              : tester.getTopLeft(_picture(0)) + const Offset(60, 60),
        );
        if (gesture == 'swipe') {
          await hand.moveBy(const Offset(-55, 0));
          await hand.moveBy(const Offset(-200, 0));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await show(false);
        if (gesture == 'hold') {
          await tester.pump(const Duration(milliseconds: 600));
        }
        await hand.up();
        await show(true);
        await pumpFrames(tester);
        expect(asked.opened, isEmpty);
        expect(asked.menus, isEmpty);
        expect(asked.played, isEmpty);
        await tester.tap(findByTooltip('Play'));
        expect(asked.played, ['0']);
      });
    }

    testWidgets('a tab that leaves and returns builds the stage only for '
        'what plays', (tester) async {
      tester.view.physicalSize = const Size(400, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var builds = 0;
      final shown = ValueNotifier(true);
      final playing = ValueNotifier(false);
      addTearDown(shown.dispose);
      addTearDown(playing.dispose);
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder(
            valueListenable: shown,
            builder: (context, enabled, child) =>
                TickerMode(enabled: enabled, child: child!),
            child: ValueListenableBuilder(
              valueListenable: playing,
              builder: (context, plays, _) => HomeStage(
                picks: [
                  StagePick(
                    id: '0',
                    title: 'Pick',
                    details: 'Artist',
                    covers: [
                      (context, side) {
                        builds++;
                        return const ColoredBox(color: Colors.teal);
                      },
                    ],
                    onPlay: (_) {},
                    onOpen: () {},
                    now: StageNow(
                      duration: const Duration(minutes: 3),
                      playing: plays,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await pumpFrames(tester);
      final built = builds;
      for (final value in [false, true]) {
        shown.value = value;
        await tester.pump();
        await tester.pump();
      }
      expect(builds, built);

      // A song that starts while the tab is hidden turns on return only.
      shown.value = false;
      await tester.pump();
      playing.value = true;
      await tester.pump();
      expect(PlayingPhase.turn.isRunning, isFalse);
      shown.value = true;
      await tester.pump();
      expect(PlayingPhase.turn.isRunning, isTrue);
      shown.value = false;
      await tester.pump();
      expect(PlayingPhase.turn.isRunning, isFalse);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a stage at rest scrolls away without building again', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final semantics = tester.ensureSemantics();
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      var builds = 0;
      await tester.pumpWidget(
        _app(
          SingleChildScrollView(
            controller: scroll,
            child: Column(
              children: [
                HomeStage(
                  picks: [
                    StagePick(
                      id: '0',
                      title: 'Pick',
                      details: 'Artist',
                      covers: [
                        (context, side) {
                          builds++;
                          return const ColoredBox(color: Colors.teal);
                        },
                      ],
                      onPlay: (_) {},
                      onOpen: () {},
                    ),
                  ],
                ),
                const SizedBox(height: 1600),
              ],
            ),
          ),
        ),
      );
      await pumpFrames(tester);
      final built = builds;
      final play = find.semantics.byLabel(RegExp('Play'));
      expect(play, findsAny);
      scroll.jumpTo(600);
      await tester.pump();
      await tester.pump();
      expect(play, findsNothing);
      scroll.jumpTo(0);
      await tester.pump();
      await tester.pump();
      expect(play, findsAny);
      expect(builds, built);
      semantics.dispose();
    });

    for (final direction in TextDirection.values) {
      testWidgets(
        'a slow swipe follows every change of direction in $direction',
        (tester) async {
          const width = 400.0;
          const count = 5;
          const frame = Duration(microseconds: 8333);
          final asked = await _open(
            tester,
            direction: direction,
            count: count,
            width: width,
          );
          final form = StageForm.of(width);
          final travel = form.frontWidth(width, count) + StageForm.gap;
          final bounds = tester.getRect(find.byType(HomeStage));
          final rtl = direction == TextDirection.rtl;
          final hand = await tester.startGesture(bounds.center);
          var distance = 0.0;
          for (final delta in [40.0, 1.0, 1.0, -1.0, -1.0, -39.8, .1, 4.0]) {
            await hand.moveBy(Offset(rtl ? delta : -delta, 0));
            await tester.pump(frame);
            distance += delta;
            final edge = rtl
                ? bounds.right - tester.getTopRight(_picture(1)).dx
                : tester.getTopLeft(_picture(1)).dx - bounds.left;
            expect(
              edge,
              closeTo(travel - distance, .01),
              reason: 'at $distance',
            );
          }
          await hand.cancel();
          await pumpFrames(tester, 40);
          expect(asked.fronts, ['0']);
        },
      );
    }

    testWidgets('a second swipe can take a settling picture back at once', (
      tester,
    ) async {
      const frame = Duration(microseconds: 8333);
      final asked = await _open(tester);
      final bounds = tester.getRect(find.byType(HomeStage));
      final first = await tester.startGesture(bounds.center);
      await first.moveBy(const Offset(-45, 0));
      await tester.pump(frame);
      await first.moveBy(const Offset(-177, 0));
      await pumpFrames(tester, 4);
      await first.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      final left = tester.getTopLeft(_picture(1)).dx;
      expect(left, inExclusiveRange(32, 155));
      final next = await tester.startGesture(
        bounds.topLeft + const Offset(20, 60),
      );
      await next.moveBy(const Offset(32, 0));
      await tester.pump(frame);
      expect(tester.getTopLeft(_picture(1)).dx, closeTo(left + 32, .05));
      await next.moveBy(const Offset(165, 0));
      await tester.pump(frame);
      await next.up();
      await pumpFrames(tester, 40);
      await tester.tap(findByTooltip('Play'));
      expect(asked.played, ['0']);
    });

    testWidgets('cancelling a second touch preserves the first swipe', (
      tester,
    ) async {
      const frame = Duration(microseconds: 8333);
      final asked = await _open(tester);
      final bounds = tester.getRect(find.byType(HomeStage));
      final first = await tester.startGesture(
        bounds.centerRight - const Offset(90, 0),
      );
      await first.moveBy(const Offset(-39, 0));
      await tester.pump(frame);
      final edge = tester.getTopLeft(_picture(1)).dx;
      final second = await tester.startGesture(
        bounds.centerLeft + const Offset(20, 0),
      );
      await second.cancel();
      await first.moveBy(const Offset(-145, 0));
      await tester.pump(frame);
      expect(tester.getTopLeft(_picture(1)).dx, closeTo(edge - 145, .01));
      await first.up();
      await pumpFrames(tester, 40);
      await tester.tap(findByTooltip('Play'));
      expect(asked.played, ['1']);
    });

    testWidgets('a cancelled swipe restores the picture Play acts on', (
      tester,
    ) async {
      final asked = await _open(tester);
      final hand = await tester.startGesture(
        tester.getCenter(find.byType(HomeStage)),
      );
      await hand.moveBy(const Offset(-55, 0));
      await tester.pump(const Duration(milliseconds: 30));
      await hand.moveBy(const Offset(-200, 0));
      await tester.pump(const Duration(milliseconds: 30));
      await hand.cancel();
      await pumpFrames(tester, 80);
      await tester.tap(findByTooltip('Play'));
      expect(asked.fronts, ['0']);
      expect(asked.played, ['0']);
    });

    testWidgets('a width change keeps the moving pictures in step', (
      tester,
    ) async {
      final asked = await _open(tester);
      final bounds = tester.getRect(find.byType(HomeStage));
      await tester.tapAt(Offset(bounds.right - 20, bounds.top + 80));
      await pumpFrames(tester, 2);
      final before = tester.getTopLeft(_picture(1)).dx;
      expect(before, greaterThan(40));
      tester.view.physicalSize = const Size(401, 700);
      await tester.pump();
      expect(tester.getTopLeft(_picture(1)).dx, closeTo(before, 1));
      await pumpFrames(tester, 2);
      expect(tester.getTopLeft(_picture(1)).dx, lessThan(before));
      await pumpFrames(tester, 40);
      expect(asked.fronts, ['0', '1']);
      expect(tester.getTopLeft(_picture(1)).dx, closeTo(0, .01));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    for (final (from, to) in [(559.0, 560.0), (560.0, 559.0)]) {
      testWidgets('a strip change keeps the tap in place at $to', (
        tester,
      ) async {
        final asked = await _open(tester, width: from);
        // Resize while the front picture is still springing back from a tap.
        await tester.tapAt(const Offset(80, 80));
        await tester.pump();
        expect(asked.opened, ['0']);
        tester.view.physicalSize = Size(to, 700);
        await tester.pump();
        final strip = tester.getTopLeft(_picture(1)).dx;

        // The same point is on the first strip at 560, on the front at 559.
        await tester.tapAt(const Offset(430, 80));
        await pumpFrames(tester);
        expect(asked.fronts.last, to == 560 ? '1' : '0');
        expect(asked.opened, to == 560 ? ['0'] : ['0', '0']);
        final front = StageForm.of(to).frontWidth(to, 5);
        expect(strip, closeTo(front + StageForm.gap, 0.01));
      });
    }

    testWidgets('reduced motion finishes a turn already under way', (
      tester,
    ) async {
      final asked = await _open(tester);
      final stage = tester.widget<HomeStage>(find.byType(HomeStage));
      final bounds = tester.getRect(find.byType(HomeStage));
      await tester.tapAt(Offset(bounds.right - 20, bounds.top + 80));
      await pumpFrames(tester, 4);
      await tester.pumpWidget(_app(stage, still: true));
      final at = tester.getTopLeft(_picture(1));
      expect(asked.fronts, ['0', '1']);
      await pumpFrames(tester, 40);
      expect(tester.getTopLeft(_picture(1)), at);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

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

    testWidgets('the playing wave rests behind another picture', (
      tester,
    ) async {
      await _open(
        tester,
        now: const StageNow(duration: Duration(minutes: 3), playing: true),
      );
      expect(PlayingPhase.wave.isRunning, isTrue);
      await _swipe(tester, -240);
      // The previous picture is kept ready for a swipe back.
      expect(_picture(0), findsOneWidget);
      expect(PlayingPhase.wave.isRunning, isFalse);
      await _swipe(tester, 240);
      expect(PlayingPhase.wave.isRunning, isTrue);
      await tester.pumpWidget(const SizedBox());
      expect(DecorativePhase.debugClockRunning, isFalse);
    });

    testWidgets('only a visible playing stage runs its allowed clocks', (
      tester,
    ) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final stage = HomeStage(
        picks: [
          StagePick(
            id: 'pick',
            title: 'Pick',
            details: 'Artist',
            covers: [
              for (var i = 0; i < 3; i++)
                (context, side) => const ColoredBox(color: Colors.teal),
            ],
            onPlay: (_) {},
            onOpen: () {},
            now: const StageNow(duration: Duration(minutes: 3), playing: true),
          ),
        ],
      );
      Future<void> show(
        MaterialMotionTier tier, {
        bool still = false,
        bool enabled = true,
      }) async {
        await tester.pumpWidget(
          _app(
            still: still,
            MaterialMotionScope(
              tier: tier,
              child: TickerMode(
                enabled: enabled,
                child: SingleChildScrollView(
                  controller: scroll,
                  child: Column(
                    children: [stage, const SizedBox(height: 1600)],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
      }

      await show(MaterialMotionTier.low);
      expect(DecorativePhase.debugClockRunning, isFalse);
      expect(findByTooltip('Pause'), findsOneWidget);
      await show(MaterialMotionTier.mid);
      expect(PlayingPhase.turn.isRunning, isFalse);
      expect(PlayingPhase.wave.isRunning, isTrue);
      await show(MaterialMotionTier.high);
      expect(PlayingPhase.turn.isRunning, isTrue);
      expect(PlayingPhase.wave.isRunning, isTrue);
      scroll.jumpTo(350);
      await tester.pump();
      expect(find.byType(HomeStage), findsOneWidget);
      expect(DecorativePhase.debugClockRunning, isFalse);
      scroll.jumpTo(0);
      await tester.pump();
      expect(PlayingPhase.turn.isRunning, isTrue);
      expect(PlayingPhase.wave.isRunning, isTrue);
      await show(MaterialMotionTier.flagship, enabled: false);
      expect(DecorativePhase.debugClockRunning, isFalse);
      await show(MaterialMotionTier.flagship, still: true);
      expect(DecorativePhase.debugClockRunning, isFalse);
      expect(findByTooltip('Pause'), findsOneWidget);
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

  testWidgets('a playing cover leaves the other Quick play covers at rest', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        Row(
          children: [
            for (var i = 0; i < 6; i++)
              SizedBox.square(
                dimension: 56,
                child: PlayingTileCover(
                  on: i == 0 ? 1 : 0,
                  playing: i == 0,
                  loading: false,
                  side: 48,
                  corner: 14,
                  child: ColoredBox(key: ValueKey(i), color: Colors.teal),
                ),
              ),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    final painted = await paintedObjects(() => pumpFrames(tester, 10));
    int paints(int i) {
      final cover = tester.renderObject(find.byKey(ValueKey(i)));
      return painted.where((object) => object == cover).length;
    }

    expect(paints(0), greaterThan(0));
    expect([for (var i = 1; i < 6; i++) paints(i)], [0, 0, 0, 0, 0]);
    await tester.pumpWidget(const SizedBox());
    expect(DecorativePhase.debugClockRunning, isFalse);
  });

  testWidgets('the disc on a playing cover leaves with what it showed', (
    tester,
  ) async {
    Widget cover({
      required double on,
      required bool current,
      required bool playing,
      bool loading = false,
    }) => _app(
      Center(
        child: SizedBox.square(
          dimension: 56,
          child: PlayingTileCover(
            on: on,
            current: current,
            playing: playing,
            loading: loading,
            side: 48,
            child: const ColoredBox(color: Colors.teal),
          ),
        ),
      ),
    );
    final spinner = find.byType(AppLoadingIndicator);
    await tester.pumpWidget(
      cover(on: 1, current: true, playing: false, loading: true),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(spinner, findsOneWidget);

    // The song starts: no pause sign in place of the spinner.
    await tester.pumpWidget(cover(on: 1, current: true, playing: true));
    await tester.pump(const Duration(milliseconds: 16));
    expect(spinner, findsOneWidget);
    expect(find.byIcon(Icons.pause_rounded), findsNothing);
    await pumpFrames(tester);
    expect(spinner, findsNothing);

    // Another song takes over: no Play on the tile that goes back.
    await tester.pumpWidget(cover(on: .8, current: false, playing: false));
    await tester.pump(const Duration(milliseconds: 32));
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a cover read late brings its colours in on the way', (
    tester,
  ) async {
    final palette = _LatePalette();
    PlayerArtworkTheme.debugPalette = palette;
    addTearDown(() => PlayerArtworkTheme.debugPalette = null);
    late Color shown;
    Widget tile({required bool current}) => _app(
      PlayingTile(
        current: current,
        cover: 'https://example.com/cover.jpg',
        builder: (context, on) {
          shown = Theme.of(context).colorScheme.primaryContainer;
          return const SizedBox.square(dimension: 56);
        },
      ),
    );
    await tester.pumpWidget(tile(current: false));
    final app = shown;
    await tester.pumpWidget(tile(current: true));
    await tester.pump(const Duration(milliseconds: 100));
    expect(shown, app);

    palette.scheme.complete(_LatePalette.red);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    final between = shown;
    await pumpFrames(tester);
    expect(shown, _LatePalette.red.primaryContainer);
    expect(between, isNot(app));
    expect(between, isNot(shown));
  });

  Widget tileRow(
    int? grown, {
    bool still = false,
    bool visible = true,
    VoidCallback? onLayout,
  }) => _app(
    TickerMode(
      enabled: visible,
      child: SizedBox(
        width: 320,
        child: SharedRun(
          axis: Axis.horizontal,
          height: 56,
          gap: 10,
          grown: grown,
          extra: (_) {
            onLayout?.call();
            return 40;
          },
          children: [
            for (var i = 0; i < 3; i++) SizedBox.expand(key: ValueKey('t$i')),
          ],
        ),
      ),
    ),
    still: still,
  );

  testWidgets('the tile that grows takes its room from the others alike', (
    tester,
  ) async {
    double width(int index) =>
        tester.getSize(find.byKey(ValueKey('t$index'))).width;
    await tester.pumpWidget(tileRow(null));
    expect([for (var i = 0; i < 3; i++) width(i)], [100, 100, 100]);

    await tester.pumpWidget(tileRow(1));
    for (var frame = 0; frame < 40; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(width(0) + width(1) + width(2), moreOrLessEquals(300));
      expect(width(0), moreOrLessEquals(width(2)));
    }
    await pumpFrames(tester);
    expect(width(1), moreOrLessEquals(140, epsilon: 0.5));
    expect(width(0), moreOrLessEquals(80, epsilon: 0.5));
  });

  testWidgets('a slow first layout and a second tap keep the tile in place', (
    tester,
  ) async {
    double width() => tester.getSize(find.byKey(const ValueKey('t1'))).width;
    await tester.pumpWidget(tileRow(null));
    await tester.pumpWidget(tileRow(1));
    await tester.pump(const Duration(milliseconds: 140));
    final opening = width();
    expect(opening, inExclusiveRange(100, 110));
    await tester.pump(const Duration(milliseconds: 32));
    final before = width();
    expect(before, greaterThan(opening));
    await tester.pumpWidget(tileRow(2));
    expect(width(), moreOrLessEquals(before));
    await tester.pumpAndSettle();
    expect(width(), moreOrLessEquals(80));
  });

  for (final hidden in [true, false]) {
    testWidgets('a growing tile settles when '
        '${hidden ? 'Home is hidden' : 'motion is reduced'}', (tester) async {
      double width() => tester.getSize(find.byKey(const ValueKey('t1'))).width;
      await tester.pumpWidget(tileRow(null));
      await tester.pumpWidget(tileRow(1));
      await tester.pump(const Duration(milliseconds: 32));
      expect(width(), inExclusiveRange(100, 140));
      await tester.pumpWidget(tileRow(1, still: !hidden, visible: !hidden));
      expect(width(), 140);
      await tester.pumpWidget(tileRow(2, still: !hidden, visible: !hidden));
      expect(width(), 80);
      var layouts = 0;
      await tester.pumpWidget(tileRow(2, onLayout: () => layouts++));
      layouts = 0;
      for (var frame = 0; frame < 8; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(width(), 80);
      expect(layouts, 0);
    });
  }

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
