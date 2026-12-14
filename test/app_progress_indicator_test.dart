import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/decorative_phase.dart';

class _Progress extends ValueNotifier<double> {
  _Progress(super.value);

  bool get observed => hasListeners;
}

Future<List<int>> _pixels(WidgetTester tester, Key key) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  return (await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 3);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      return bytes!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }))!;
}

void main() {
  testWidgets('the animated ring repaints between spoken percentages', (
    tester,
  ) async {
    final progress = _Progress(0.5);
    final next = _Progress(0.95);
    addTearDown(progress.dispose);
    addTearDown(next.dispose);
    addTearDown(DecorativePhase.debugResetClock);
    const key = ValueKey('ring');
    Widget app(ValueNotifier<double> source, {bool visible = true}) =>
        MaterialApp(
          theme: AppTheme.light(),
          home: TickerMode(
            enabled: visible,
            child: Center(
              child: RepaintBoundary(
                key: key,
                child: SizedBox.square(
                  dimension: 48,
                  child: AppProgressIndicator.circular(
                    valueListenable: source,
                    semanticsLabel: 'Download',
                  ),
                ),
              ),
            ),
          ),
        );
    final paint = find.descendant(
      of: find.byType(AppProgressIndicator),
      matching: find.byType(CustomPaint),
    );
    String spoken() => tester
        .getSemantics(find.bySemanticsLabel('Download'))
        .getSemanticsData()
        .value;

    await tester.pumpWidget(app(progress));
    final before = tester.widget(paint);
    final pixels = await _pixels(tester, key);
    expect(DecorativePhase.debugClockRunning, isTrue);
    progress.value = 0.504;
    await tester.pump(const Duration(milliseconds: 8));
    expect(tester.widget(paint), same(before));
    expect(await _pixels(tester, key), isNot(orderedEquals(pixels)));
    expect(spoken(), '50%');
    progress.value = 0.51;
    await tester.pump();
    expect(spoken(), '51%');
    await tester.pumpWidget(app(progress, visible: false));
    expect(DecorativePhase.debugClockRunning, isFalse);
    await tester.pumpWidget(app(next));
    expect(progress.observed, isFalse);
    expect(spoken(), '95%');
    expect(DecorativePhase.debugClockRunning, isFalse);
    next.value = 0.949;
    await tester.pump();
    expect(spoken(), '95%');
    expect(DecorativePhase.debugClockRunning, isTrue);
    next.value = 0;
    await tester.pump();
    expect(DecorativePhase.debugClockRunning, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(next.observed, isFalse);
  });

  for (final mornye in [false, true]) {
    testWidgets('animated progress keeps the flat fallback '
        '(Mornye: $mornye, reduced motion: ${!mornye})', (tester) async {
      final progress = ValueNotifier<double>(0.2);
      addTearDown(progress.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: !mornye),
            child: Center(
              child: AppProgressIndicator.circular(valueListenable: progress),
            ),
          ),
        ),
      );
      progress.value = 0.7;
      await tester.pump();
      final flat = tester.widget<CircularProgressIndicator>(
        find.byType(CircularProgressIndicator),
      );
      expect(flat.value, 0.7);
      expect(DecorativePhase.debugClockRunning, isFalse);
    });
  }

  testWidgets('the animated ring matches the expressive wave and gap', (
    tester,
  ) async {
    const actual = ValueKey('actual');
    const reference = ValueKey('reference');
    const track = Color(0x4044aaff);
    final progress = ValueNotifier<double>(0);
    addTearDown(progress.dispose);
    addTearDown(DecorativePhase.debugResetClock);
    for (final (value, size) in [
      (0.0, 34.0),
      (0.05, 34.0),
      (0.11, 20.0),
      (0.5, 34.0),
      (0.9, 48.0),
      (1.0, 34.0),
    ]) {
      progress.value = value;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: TickerMode(
            enabled: value == 0.5,
            child: Row(
              children: [
                RepaintBoundary(
                  key: actual,
                  child: SizedBox.square(
                    dimension: size,
                    child: AppProgressIndicator.circular(
                      valueListenable: progress,
                      strokeWidth: 3,
                      color: Colors.white,
                      trackColor: track,
                      semanticsLabel: 'Download',
                    ),
                  ),
                ),
                RepaintBoundary(
                  key: reference,
                  child: MaterialExpressiveScope(
                    child: M3EProgressIndicator.circularWavy(
                      size: size,
                      value: value,
                      strokeWidth: 3,
                      trackStrokeWidth: 3,
                      color: Colors.white,
                      trackColor: track,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      if (value == 0.5) {
        await tester.pump();
        final initial = await _pixels(tester, actual);
        await tester.pump(DecorativePhase.interval * 7);
        expect(await _pixels(tester, actual), isNot(orderedEquals(initial)));
      }
      final a = await _pixels(tester, actual);
      final b = await _pixels(tester, reference);
      expect(a, orderedEquals(b), reason: 'value $value');
      final semantics = tester
          .getSemantics(find.bySemanticsLabel('Download'))
          .getSemanticsData();
      expect(semantics.role, SemanticsRole.progressBar);
      expect(semantics.value, '${(value * 100).round()}%');
    }
  });

  for (final circular in [false, true]) {
    testWidgets('${circular ? 'circular' : 'linear'} wave only ticks while '
        'it is drawn wavy', (tester) async {
      final progress = ValueNotifier<double?>(null);
      addTearDown(progress.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 200,
                height: 48,
                child: ValueListenableBuilder(
                  valueListenable: progress,
                  builder: (context, value, _) => circular
                      ? AppProgressIndicator.circular(value: value)
                      : AppProgressIndicator.linear(value: value),
                ),
              ),
            ),
          ),
        ),
      );

      Future<bool> ticks(double? value) async {
        progress.value = value;
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 16));
        return tester.binding.hasScheduledFrame;
      }

      for (final value in [0.0, 0.05, 0.1, 0.95, 0.99, 1.0]) {
        expect(await ticks(value), isFalse, reason: 'value $value');
      }
      for (final value in [null, 0.11, 0.5, 0.94]) {
        expect(await ticks(value), isTrue, reason: 'value $value');
      }
      expect(await ticks(0.05), isFalse);
    });
  }
}
