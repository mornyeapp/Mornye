import 'dart:math' as math;

import 'package:flutter/rendering.dart'
    show RenderAnimatedOpacity, debugOnProfilePaint;
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/screens/recognition/recognition_stage.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_kinds/player_sleep_timer.dart';
import 'package:mornye/widgets/sleep_timer/sleep_flower.dart';
import 'package:mornye/widgets/sleep_timer/sleep_timer_dim.dart';
import 'package:mornye/widgets/sleep_timer/sleep_timer_pill.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A player whose sleep timer the tests set and let run out.
class _Player extends MusicPlayerController {
  final mode = ValueNotifier(SleepTimerMode.off);
  final end = ValueNotifier<DateTime?>(null);
  final paused = ValueNotifier(false);
  final calls = <String>[];

  @override
  bool get canSleepAtItemEnd => true;

  @override
  SleepTimerMode get sleepTimerMode => mode.value;

  @override
  bool get sleepAtEndOfSong => mode.value == SleepTimerMode.endOfItem;

  @override
  DateTime? get sleepTimerEndsAt => end.value;

  /// Half a second less, as a timer a moment old.
  void run(Duration left) {
    paused.value = false;
    end.value = DateTime.now().add(left - const Duration(milliseconds: 500));
    mode.value = SleepTimerMode.timed;
  }

  void _stop(SleepTimerMode next) {
    end.value = null;
    mode.value = next;
  }

  void fallAsleep() {
    _stop(SleepTimerMode.off);
    paused.value = true;
  }

  @override
  void setSleepTimer(Duration duration) {
    calls.add('sleep:${duration.inMinutes}');
    run(duration);
  }

  @override
  void extendSleepTimer(Duration more) {
    calls.add('more:${more.inMinutes}');
    end.value = end.value!.add(more);
  }

  @override
  void setSleepTimerEndOfSong() {
    calls.add('sleepItem');
    _stop(SleepTimerMode.endOfItem);
  }

  @override
  void cancelSleepTimer() {
    calls.add('sleepOff');
    _stop(SleepTimerMode.off);
  }
}

T _value<T>(Ref ref, ValueNotifier<T> value) {
  void changed() => ref.invalidateSelf();
  value.addListener(changed);
  ref.onDispose(() => value.removeListener(changed));
  return value.value;
}

final _pill = find.byKey(const ValueKey('sleep-timer-pill'));
final _more = find.byKey(const ValueKey('sleep-timer-more'));
final _dim = find.byKey(const ValueKey('sleep-timer-dim'));
final _flower = find.byKey(const ValueKey('sleep-flower'));

double _darkness(WidgetTester tester) => _dim.evaluate().isEmpty
    ? 0
    : tester.renderObject<RenderAnimatedOpacity>(_dim).opacity.value;

/// A page with the pill in its bar and the dim over it, as the player.
Future<_Player> _pump(
  WidgetTester tester, {
  bool mornye = false,
  bool still = false,
  MaterialMotionTier tier = MaterialMotionTier.flagship,
  Size size = const Size(393, 852),
  double text = 1,
  ({Duration left, Duration total})? rest,
  Widget? title,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  if (still) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  final player = _Player();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        musicPlayerControllerProvider.overrideWithValue(player),
        playerMediaKindProvider.overrideWithValue(MediaKind.song),
        playerChaptersProvider.overrideWithValue(const []),
        playerSleepModeProvider.overrideWith((ref) => _value(ref, player.mode)),
        playerSleepEndProvider.overrideWith((ref) => _value(ref, player.end)),
        playerPausedBySleepProvider.overrideWith(
          (ref) => _value(ref, player.paused),
        ),
        playerSleepRestProvider.overrideWith((ref) => rest),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        builder: (context, child) =>
            MaterialMotionScope(tier: tier, child: child!),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => SleepTimerDim(
            child: Scaffold(
              appBar: AppBar(
                centerTitle: true,
                excludeHeaderSemantics: true,
                title: SleepTimerPill(
                  colorScheme: Theme.of(context).colorScheme,
                  title: title,
                ),
              ),
              body: Center(
                child: TextButton(
                  onPressed: () => showPlayerSleepTimerSheet(
                    context,
                    player,
                    Theme.of(context).colorScheme,
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  return player;
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

/// Lets the clocks and the timers of the page end.
Future<void> _leave(WidgetTester tester, _Player player) async {
  player._stop(SleepTimerMode.off);
  await tester.pump(const Duration(seconds: 4));
  await tester.pumpAndSettle();
}

/// The place on the flower's petals at [minutes] around its first row.
Offset _at(WidgetTester tester, double minutes) {
  final dial = tester.getRect(_flower);
  final angle = minutes / 60 * 2 * math.pi;
  return dial.center +
      Offset(math.sin(angle), -math.cos(angle)) * dial.width * .36;
}

SleepFlower _dial(WidgetTester tester) => tester.widget<SleepFlower>(_flower);

void main() {
  test('what is left counts up to minutes, then to seconds', () {
    Duration left(Duration of) => sleepTimerLeft(
      DateTime.now().add(of - const Duration(milliseconds: 300)),
    );
    expect(left(const Duration(minutes: 45)), const Duration(minutes: 45));
    expect(
      left(const Duration(minutes: 1, seconds: 20)),
      const Duration(minutes: 2),
    );
    expect(left(const Duration(minutes: 1)), const Duration(minutes: 1));
    expect(left(const Duration(seconds: 24)), const Duration(seconds: 24));
    expect(left(const Duration(seconds: -4)), Duration.zero);
  });

  test('petals and the song page keep their contrast on a gray cover', () {
    double contrast(Color a, Color b) {
      final light = [a.computeLuminance(), b.computeLuminance()]..sort();
      return (light[1] + .05) / (light[0] + .05);
    }

    for (final brightness in Brightness.values) {
      for (final variant in [
        DynamicSchemeVariant.tonalSpot,
        DynamicSchemeVariant.fidelity,
        DynamicSchemeVariant.monochrome,
      ]) {
        final scheme = ColorScheme.fromSeed(
          seedColor: const Color(0xFF6750A4),
          brightness: brightness,
          dynamicSchemeVariant: variant,
        );
        final name = '$brightness $variant';
        final page = scheme.surfaceContainerLow;
        final flower = SleepFlowerColors(scheme, rim: page);
        expect(contrast(flower.open, page), greaterThan(3), reason: name);
        expect(contrast(flower.openOther, page), greaterThan(3), reason: name);
        expect(
          contrast(flower.open, flower.openOther),
          greaterThan(1.2),
          reason: name,
        );
        expect(
          contrast(flower.closed, flower.open),
          greaterThan(1.8),
          reason: name,
        );
        if (brightness == Brightness.light) continue;
        final song = SongColors(scheme);
        expect(contrast(song.ink, song.page), greaterThan(4.5), reason: name);
        expect(contrast(song.quiet, song.page), greaterThan(4.5), reason: name);
        expect(contrast(song.ink, song.tonal), greaterThan(4.5), reason: name);
      }
    }
  });

  test('the end of a song folds a petal at most once a minute', () {
    double of(int left, int total) => sleepFlowerMinutesOf((
      left: Duration(seconds: left),
      total: Duration(seconds: total),
    ));
    expect(sleepFlowerMinutesOf(null), 60);
    expect(of(200, 200), 60);
    expect({
      for (var left = 200; left > 0; left--) of(left, 200),
    }, hasLength(4));
    expect({
      for (var left = 7200; left > 0; left--) of(left, 7200),
    }, hasLength(12));
    expect(of(0, 200), 0);
  });

  testWidgets('a finger turns the flower in steps of five minutes', (
    tester,
  ) async {
    final player = await _pump(tester);
    await _open(tester);
    expect(_dial(tester).number, '0');
    expect(find.text('Turn the flower, or pick a time'), findsOneWidget);
    expect(find.text('Turn off'), findsNothing);

    final finger = await tester.startGesture(_at(tester, 12));
    await tester.pump();
    expect(_dial(tester).number, '15');
    for (var minutes = 14; minutes <= 60; minutes += 2) {
      await finger.moveTo(_at(tester, minutes.toDouble()));
    }
    await tester.pump();
    expect(_dial(tester).number, '60');
    // Nothing is set before the finger leaves.
    expect(player.calls, isEmpty);
    // On past the top the second row opens.
    for (var minutes = 61; minutes <= 74; minutes++) {
      await finger.moveTo(_at(tester, minutes.toDouble()));
    }
    await tester.pump();
    expect(_dial(tester).minutes, 75);
    await finger.up();
    await tester.pump();
    expect(player.calls, ['sleep:75']);
    expect(find.textContaining('Music stops at'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1400));
    await tester.pumpAndSettle();
    expect(_flower, findsNothing);
    expect(find.text('75 min'), findsOneWidget);
    await _leave(tester, player);
  });

  testWidgets('the flower neither passes two hours nor falls to nothing', (
    tester,
  ) async {
    final player = await _pump(tester);
    await _open(tester);
    final finger = await tester.startGesture(_at(tester, 50));
    for (var minutes = 50; minutes <= 200; minutes += 5) {
      await finger.moveTo(_at(tester, minutes.toDouble()));
    }
    await tester.pump();
    expect(_dial(tester).number, '120');
    for (var minutes = 200; minutes >= 0; minutes -= 5) {
      await finger.moveTo(_at(tester, minutes.toDouble()));
    }
    await tester.pump();
    expect(_dial(tester).number, '5');
    await finger.cancel();
    await tester.pump();
    // A turn taken away, as by a system gesture, sets nothing.
    expect(player.calls, isEmpty);
    expect(_dial(tester).number, '0');
    await _leave(tester, player);
  });

  testWidgets('the flower is a slider for a screen reader', (tester) async {
    final player = await _pump(tester);
    await _open(tester);
    final node = tester.getSemantics(_flower);
    expect(
      node,
      isSemantics(
        isSlider: true,
        label: 'Sleep timer',
        value: 'Turn the flower, or pick a time',
        increasedValue: '5 minutes',
        hasIncreaseAction: true,
        hasDecreaseAction: false,
      ),
    );
    void act(SemanticsAction action) => tester.binding.performSemanticsAction(
      SemanticsActionEvent(
        type: action,
        nodeId: tester.getSemantics(_flower).id,
        viewId: tester.view.viewId,
      ),
    );
    act(SemanticsAction.increase);
    await tester.pump();
    act(SemanticsAction.increase);
    await tester.pump();
    act(SemanticsAction.decrease);
    await tester.pump();
    expect(player.calls, ['sleep:5', 'sleep:10', 'sleep:5']);
    expect(tester.getSemantics(_flower), isSemantics(value: '5 minutes'));
    // It waits for the next step.
    await tester.pump(const Duration(seconds: 5));
    expect(_flower, findsOneWidget);
    await _leave(tester, player);
  });

  test('a full flower shares its two petal outlines through a flight', () {
    final motion = SleepFlowerMotion()
      ..aim(120)
      ..settle();
    final scheme = AppTheme.light().colorScheme;
    final colors = SleepFlowerColors(scheme, rim: scheme.surface);
    final canvas = TestRecordingCanvas();
    for (final radius in [148.0, 68.0, 15.0]) {
      paintSleepFlower(canvas, Offset.zero, radius, motion, colors);
    }
    final petals = [
      for (final call in canvas.invocations)
        if (call.invocation.memberName == #drawPath)
          call.invocation.positionalArguments.first as Path,
    ];
    expect(petals, hasLength(72));
    expect(petals.toSet(), hasLength(2));
  });

  testWidgets('the last minute advances a tiny petal without a spring', (
    tester,
  ) async {
    Widget icon(int seconds) => MaterialApp(
      home: Center(
        child: SleepFlower(
          minutes: seconds / 60,
          radius: 15,
          rim: Colors.white,
        ),
      ),
    );
    await tester.pumpWidget(icon(30));
    await tester.pumpAndSettle();
    await tester.pumpWidget(icon(29));
    await tester.pump();
    expect(
      tester.widget<SleepFlower>(find.byType(SleepFlower)).minutes,
      29 / 60,
    );
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('the pill entrance keeps its clock and controls mounted', (
    tester,
  ) async {
    final player = await _pump(tester);
    player.run(const Duration(minutes: 45));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.text('45 min'), findsOneWidget);
    final start = tester.getCenter(_pill);
    var builds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.widget case Text(data: '45 min')) builds++;
    };
    try {
      for (var tick = 0; tick < 12; tick++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
    } finally {
      debugOnRebuildDirtyWidget = previous;
    }
    expect(tester.getCenter(_pill), isNot(start));
    expect(builds, 0);
    await _leave(tester, player);
  });

  testWidgets('the final fade leaves the player and its layout alone', (
    tester,
  ) async {
    final left = ValueNotifier<Duration?>(null);
    addTearDown(left.dispose);
    const page = ValueKey('timer-page');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerPausedBySleepProvider.overrideWithValue(false),
          playerSleepEndProvider.overrideWithValue(null),
          playerSleepLeftProvider.overrideWith((ref) => _value(ref, left)),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const SleepTimerDim(child: SizedBox.expand(key: page)),
        ),
      ),
    );
    final content = tester.renderObject(find.byKey(page));
    left.value = const Duration(seconds: 20);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final start = _darkness(tester);
    var paints = 0;
    var builds = 0;
    final previousPaint = debugOnProfilePaint;
    final previousBuild = debugOnRebuildDirtyWidget;
    debugOnProfilePaint = (object) {
      previousPaint?.call(object);
      if (identical(object, content)) paints++;
    };
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previousBuild?.call(element, builtOnce);
      if (element.findAncestorWidgetOfExactType<SleepTimerDim>() != null) {
        builds++;
      }
    };
    try {
      for (var tick = 0; tick < 12; tick++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
    } finally {
      debugOnProfilePaint = previousPaint;
      debugOnRebuildDirtyWidget = previousBuild;
    }
    expect(_darkness(tester), greaterThan(start));
    expect((builds, paints), (0, 0));
  });

  testWidgets('nothing moves by itself once the flower has opened', (
    tester,
  ) async {
    final player = await _pump(tester);
    player.run(const Duration(minutes: 45));
    await _open(tester);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(find.text('45 min'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await _leave(tester, player);
  });

  testWidgets('the flower flies to the pill', (tester) async {
    final player = await _pump(tester);
    await _open(tester);
    expect(_pill, findsNothing);
    await tester.tap(find.text('45 min'));
    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pump(const Duration(milliseconds: 100));
    // One flower on its way: the sheet's is gone, the pill's not there yet.
    final hidden = tester
        .widgetList<Opacity>(
          find.ancestor(of: find.byType(SleepFlower), matching: _opacities),
        )
        .where((widget) => widget.opacity == 0);
    expect(hidden, hasLength(2));
    await tester.pumpAndSettle();
    expect(_flower, findsNothing);
    expect(
      tester
          .widget<Opacity>(
            find
                .ancestor(of: find.byType(SleepFlower), matching: _opacities)
                .first,
          )
          .opacity,
      1,
    );
    expect(find.byType(SnackBar), findsNothing);
    await _leave(tester, player);
  });

  testWidgets('reducing motion mid-flight returns the flower to the pill', (
    tester,
  ) async {
    final player = await _pump(tester);
    await _open(tester);
    await tester.tap(find.text('45 min'));
    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pump(const Duration(milliseconds: 100));
    final small = find.descendant(
      of: _pill,
      matching: find.byType(SleepFlower),
    );
    final petals = find.ancestor(of: small, matching: _opacities).first;
    expect(tester.widget<Opacity>(petals).opacity, 0);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    await tester.pump();
    expect(tester.widget<Opacity>(petals).opacity, 1);
    await tester.pumpAndSettle();
    expect(player.calls, ['sleep:45']);
    await _leave(tester, player);
  });

  for (final tier in [MaterialMotionTier.low, MaterialMotionTier.mid]) {
    testWidgets('a ${tier.name} tier sets the same timer without a flight', (
      tester,
    ) async {
      final player = await _pump(tester, tier: tier);
      await _open(tester);
      await tester.tap(find.text('45 min'));
      await tester.pump(const Duration(milliseconds: 1300));
      await tester.pump(const Duration(milliseconds: 100));
      final hidden = tester
          .widgetList<Opacity>(
            find.ancestor(of: find.byType(SleepFlower), matching: _opacities),
          )
          .where((widget) => widget.opacity == 0);
      expect(hidden, isEmpty);
      await tester.pumpAndSettle();
      expect(player.calls, ['sleep:45']);
      expect(find.text('45 min'), findsOneWidget);
      expect(_pill, findsOneWidget);
      await _leave(tester, player);
    });
  }

  testWidgets('with reduced motion nothing unfolds or flies', (tester) async {
    final player = await _pump(tester, still: true);
    await _open(tester);
    // A step by a screen reader leaves no ripple, so any frame would be the
    // flower's own.
    tester.semantics.increase(find.semantics.byLabel('Sleep timer').last);
    await tester.pump();
    expect(player.calls, ['sleep:5']);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.tap(find.text('30 min'));
    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pump();
    final hidden = tester
        .widgetList<Opacity>(
          find.ancestor(of: find.byType(SleepFlower), matching: _opacities),
        )
        .where((widget) => widget.opacity == 0);
    expect(hidden, isEmpty);
    await tester.pumpAndSettle();
    expect(_flower, findsNothing);
    expect(find.text('30 min'), findsOneWidget);
    await _leave(tester, player);
  });

  testWidgets('the pill opens the sheet and shows the end of a song', (
    tester,
  ) async {
    final player = await _pump(
      tester,
      rest: (
        left: const Duration(minutes: 2, seconds: 18),
        total: const Duration(minutes: 4),
      ),
    );
    player.setSleepTimerEndOfSong();
    await tester.pumpAndSettle();
    expect(find.text('End of song'), findsOneWidget);
    expect(
      tester.getSemantics(_pill),
      isSemantics(
        isButton: true,
        label: 'Sleep timer',
        value: 'Ends after this song',
      ),
    );
    await tester.tap(_pill);
    await tester.pumpAndSettle();
    expect(_dial(tester).number, '2:18');
    expect(_dial(tester).unit, 'left');
    expect(find.text('Playback pauses when this song ends'), findsOneWidget);
    await tester.tap(find.text('Turn off'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(player.calls, ['sleepItem', 'sleepOff']);
    expect(_flower, findsNothing);
    expect(_pill, findsNothing);
  });

  testWidgets('the last minute counts down, dims and offers more time', (
    tester,
  ) async {
    final player = await _pump(tester);
    player.run(const Duration(minutes: 5));
    await tester.pumpAndSettle();
    expect(_more, findsNothing);
    expect(_darkness(tester), 0);

    player.run(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('0:30'), findsOneWidget);
    expect(_darkness(tester), closeTo(SleepTimerDim.deepest / 2, .02));

    await tester.tap(_more);
    await tester.pumpAndSettle();
    expect(player.calls, ['more:10']);
    expect(find.text('11 min'), findsOneWidget);
    expect(_more, findsNothing);
    expect(_darkness(tester), 0);
    await _leave(tester, player);
  });

  testWidgets('the last minute opens the room of its button', (tester) async {
    final player = await _pump(tester);
    player.run(const Duration(minutes: 5));
    await tester.pumpAndSettle();
    double width() => tester
        .getSize(find.ancestor(of: _pill, matching: find.byType(FittedBox)))
        .width;
    final before = width();
    player.run(const Duration(seconds: 30));
    await tester.pump();
    final widths = <double>[];
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      widths.add(width());
    }
    expect(widths.last, greaterThan(before + 40));
    for (var i = 1; i < widths.length; i++) {
      expect(widths[i] - widths[i - 1], lessThan((widths.last - before) / 2));
    }
    await _leave(tester, player);
  });

  testWidgets('a touch lifts the dim of the last minute', (tester) async {
    final player = await _pump(tester);
    player.run(const Duration(seconds: 20));
    await tester.pumpAndSettle();
    expect(_darkness(tester), greaterThan(.3));
    await tester.tapAt(const Offset(40, 700));
    await tester.pumpAndSettle();
    expect(_darkness(tester), 0);
    // Another timer dims in its own last minute again.
    player.run(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(_darkness(tester), greaterThan(.4));
    await _leave(tester, player);
    expect(_darkness(tester), 0);
  });

  testWidgets('the player wishes a good night and stays dark until a touch', (
    tester,
  ) async {
    final player = await _pump(tester);
    player.run(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    player.fallAsleep();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Good night'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Good night'), findsNothing);
    expect(_darkness(tester), closeTo(SleepTimerDim.deepest, .001));

    await tester.tapAt(const Offset(40, 700));
    await tester.pumpAndSettle();
    expect(_darkness(tester), 0);
  });

  testWidgets('a player opened after the pause is bright and says nothing', (
    tester,
  ) async {
    final player = await _pump(tester);
    player.paused.value = true;
    await tester.pumpWidget(const SizedBox());
    final next = _Player()..paused.value = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerPausedBySleepProvider.overrideWith(
            (ref) => _value(ref, next.paused),
          ),
          playerSleepEndProvider.overrideWithValue(null),
          playerSleepModeProvider.overrideWithValue(SleepTimerMode.off),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: SleepTimerDim(
            child: SleepTimerPill(colorScheme: AppTheme.light().colorScheme),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_darkness(tester), 0);
    expect(find.text('Good night'), findsNothing);
  });

  testWidgets('the title of a tablet gives way to the pill', (tester) async {
    final player = await _pump(
      tester,
      size: const Size(1280, 800),
      title: const Text('Now Playing'),
    );
    expect(find.text('Now Playing'), findsOneWidget);
    player.run(const Duration(minutes: 15));
    await tester.pumpAndSettle();
    expect(find.text('15 min'), findsOneWidget);
    expect(
      tester
          .widget<Opacity>(
            find
                .ancestor(of: find.text('Now Playing'), matching: _opacities)
                .first,
          )
          .opacity,
      0,
    );
    await _leave(tester, player);
    expect(_pill, findsNothing);
    expect(find.text('Now Playing'), findsOneWidget);
  });

  testWidgets('Mornye keeps its list, with no pill and no dim', (tester) async {
    final player = await _pump(tester, mornye: true);
    player.run(const Duration(seconds: 20));
    await tester.pump();
    expect(_pill, findsNothing);
    expect(_darkness(tester), 0);
    await _open(tester);
    expect(_flower, findsNothing);
    expect(find.text('15 minutes'), findsOneWidget);
    await _leave(tester, player);
  });

  for (final (name, size, text) in [
    ('a small phone', const Size(320, 568), 1.0),
    ('a phone with large text', const Size(393, 852), 1.5),
    ('a small phone with the largest text', const Size(320, 568), 2.0),
    ('a phone on its side', const Size(640, 320), 1.0),
    ('a phone on its side with large text', const Size(740, 360), 1.5),
    ('a tablet', const Size(1280, 800), 1.0),
    ('a split screen', const Size(393, 380), 1.0),
  ]) {
    testWidgets('the sheet and the pill fit $name', (tester) async {
      final player = await _pump(tester, size: size, text: text);
      await _open(tester);
      expect(tester.takeException(), isNull);
      player.run(const Duration(minutes: 45));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final key in ['15', '30', '45', '60', 'item-end', 'off']) {
        final choice = find.byKey(ValueKey('sleep-timer-$key'));
        await tester.ensureVisible(choice);
        await tester.pumpAndSettle();
        expect(choice.hitTestable(), findsOneWidget, reason: key);
        expect(tester.getSize(choice).height, greaterThanOrEqualTo(48));
      }
      Navigator.of(tester.element(_flower)).pop();
      await tester.pumpAndSettle();
      player.run(const Duration(seconds: 20));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_more.hitTestable(), findsOneWidget);
      expect(_pill.hitTestable(), findsOneWidget);
      await _leave(tester, player);
    });
  }
}

final _opacities = find.byType(Opacity);
