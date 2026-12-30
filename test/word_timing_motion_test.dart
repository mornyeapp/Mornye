import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/word_timing/word_timing_light.dart';
import 'package:mornye/widgets/word_timing/word_timing_picture.dart';

Widget _host({
  bool mornye = false,
  bool example = false,
  bool visible = true,
  bool reduced = false,
  bool timed = false,
  int song = 1,
  double width = 370,
  Set<MotionArea> off = const {},
}) {
  final theme = mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark();
  return ProviderScope(
    overrides: [
      for (final area in [MotionArea.pictures, MotionArea.lyrics])
        calmAnimationsProvider(area).overrideWithValue(off.contains(area)),
    ],
    child: MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      theme: theme,
      themeAnimationDuration: Duration.zero,
      home: MaterialMotionScope(
        tier: MaterialMotionTier.flagship,
        choice: mornye ? AnimationChoice.automatic : AnimationChoice.custom,
        off: off,
        child: MediaQuery(
          data: MediaQueryData(reduceMotion: reduced),
          child: TickerMode(
            enabled: visible,
            child: Center(
              child: SizedBox(
                width: width,
                height: example ? null : 540,
                child: example
                    ? const WordTimingPicture()
                    : WordTimingLight(
                        song: song,
                        timed: timed,
                        colors: theme.colorScheme,
                      ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

TestRecordingCanvas _paint(WidgetTester tester, Type type) {
  final canvas = TestRecordingCanvas();
  final layers = find.descendant(
    of: find.byType(type, skipOffstage: false),
    matching: find.byType(CustomPaint, skipOffstage: false),
    skipOffstage: false,
  );
  for (final painter in tester.widgetList<CustomPaint>(layers)) {
    painter.painter?.paint(canvas, tester.getSize(layers.first));
  }
  return canvas;
}

bool _shining(WidgetTester tester) =>
    _paint(tester, WordTimingLight).invocations.isNotEmpty;

void main() {
  tearDown(() {
    DecorativePhase.debugResetClock();
    MotionPace.speed = 1;
  });

  for (final mornye in [false, true]) {
    final style = mornye ? 'Cupertino' : 'Material';
    testWidgets('$style respects the moving pictures switch in Word timing', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(example: true, mornye: mornye, off: {MotionArea.pictures}),
      );
      expect(DecorativePhase.debugClockRunning, isFalse);
      expect(_paint(tester, WordTimingPicture).invocations, isNotEmpty);
      await tester.pumpWidget(_host(example: true, mornye: mornye));
      expect(DecorativePhase.debugClockRunning, isTrue);
      await tester.pumpWidget(
        _host(example: true, mornye: mornye, reduced: true),
      );
      expect(DecorativePhase.debugClockRunning, isFalse);
      await tester.pumpWidget(
        _host(example: true, mornye: mornye, visible: false),
      );
      expect(DecorativePhase.debugClockRunning, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final cause in ['motion', 'hidden', 'lyrics']) {
      testWidgets(
        '$style stops the timing light on $cause and never replays it',
        (tester) async {
          await tester.pumpWidget(_host(mornye: mornye));
          await tester.pumpWidget(_host(mornye: mornye, timed: true));
          await tester.pump(const Duration(milliseconds: 300));
          expect(_shining(tester), isTrue);
          await tester.pumpWidget(
            _host(
              mornye: mornye,
              timed: true,
              visible: cause != 'hidden',
              reduced: cause == 'motion',
              off: {if (cause == 'lyrics') MotionArea.lyrics},
            ),
          );
          expect(_shining(tester), isFalse);
          await tester.pumpWidget(_host(mornye: mornye, timed: true));
          await tester.pump(const Duration(milliseconds: 200));
          expect(_shining(tester), isFalse);
          await tester.pumpWidget(_host(mornye: mornye, timed: true, song: 2));
          await tester.pump(const Duration(milliseconds: 200));
          expect(_shining(tester), isFalse);
        },
      );
    }
  }

  testWidgets('a saved song has no light and only a new timing uses the pace', (
    tester,
  ) async {
    MotionPace.speed = 2;
    await tester.pumpWidget(_host(timed: true));
    await tester.pump(const Duration(milliseconds: 200));
    expect(_shining(tester), isFalse);
    await tester.pumpWidget(_host());
    await tester.pumpWidget(_host(timed: true));
    await tester.pump(const Duration(milliseconds: 450));
    expect(_shining(tester), isTrue);
    await tester.pump(const Duration(milliseconds: 350));
    expect(_shining(tester), isFalse);
  });

  testWidgets('a new song never inherits a running light', (tester) async {
    await tester.pumpWidget(_host());
    for (var song = 1; song <= 3; song++) {
      await tester.pumpWidget(_host(song: song));
      await tester.pumpWidget(_host(song: song, timed: true));
      await tester.pump(const Duration(milliseconds: 250));
      expect(_shining(tester), isTrue);
      await tester.pumpWidget(_host(song: song + 1, timed: true));
      expect(_shining(tester), isFalse);
      expect(tester.binding.transientCallbackCount, 0);
    }
  });

  testWidgets('a collapsed Word timing picture takes no space and recovers', (
    tester,
  ) async {
    await tester.pumpWidget(_host(example: true, width: 0));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(WordTimingPicture)), Size.zero);
    expect(DecorativePhase.debugClockRunning, isFalse);
    await tester.pumpWidget(_host(example: true));
    expect(DecorativePhase.debugClockRunning, isTrue);
    expect(_paint(tester, WordTimingPicture).invocations, isNotEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('bars settle over several ticks after each word', (tester) async {
    await tester.pumpWidget(_host(example: true));
    // The first word in the English sample ends just after one second.
    await tester.pump(const Duration(milliseconds: 850));
    final heights = <double>[];
    for (var i = 0; i < 11; i++) {
      final bar = _paint(
        tester,
        WordTimingPicture,
      ).invocations.firstWhere((c) => c.invocation.memberName == #drawLine);
      final points = bar.invocation.positionalArguments;
      heights.add((points[1] as Offset).dy - (points[0] as Offset).dy);
      await tester.pump(DecorativePhase.interval);
    }
    final release = heights.first - heights.last;
    expect(release, greaterThan(0));
    for (var i = 1; i < heights.length; i++) {
      expect(heights[i - 1] - heights[i], inInclusiveRange(0, release * 0.6));
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the words of a row share a single fade', (tester) async {
    await tester.pumpWidget(_host(example: true));
    await tester.pump(const Duration(milliseconds: 5300));
    final calls = _paint(tester, WordTimingPicture).invocations;
    final layers = calls.where((c) => c.invocation.memberName == #saveLayer);
    expect(layers.length, inInclusiveRange(1, 2));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
