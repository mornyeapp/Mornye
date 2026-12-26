import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart' show AdaptiveUiScaler;
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/widgets/animation_utils.dart'
    show AnimatedSelectionCheckbox;
import 'package:mornye/widgets/motion/selection_shift.dart';
import 'package:mornye/widgets/track_card.dart';

/// Two rows whose selection mode follows the returned flag.
Future<ValueNotifier<bool>> _pumpRows(
  WidgetTester tester, {
  Size size = const Size(400, 800),
  bool mornye = false,
  bool reducedMotion = false,
  MaterialMotionTier tier = MaterialMotionTier.flagship,
  TextDirection direction = TextDirection.ltr,
  double? interfaceSize,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final selecting = ValueNotifier(false);
  addTearDown(selecting.dispose);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        // With an [interfaceSize] the app is laid out in a scaled window.
        builder: (context, child) => MaterialMotionScope(
          tier: tier,
          child: interfaceSize == null
              ? child!
              : AdaptiveUiScaler(userScale: interfaceSize, child: child!),
        ),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: reducedMotion),
            child: Directionality(
              textDirection: direction,
              child: Scaffold(
                body: ValueListenableBuilder<bool>(
                  valueListenable: selecting,
                  builder: (context, on, _) => Column(
                    children: [
                      for (final index in [0, 1])
                        TrackCard(
                          key: ValueKey(index),
                          leading: const SizedBox.square(dimension: 56),
                          title: 'Song $index',
                          trailing: const SizedBox.square(dimension: 48),
                          isSelectionMode: on,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return selecting;
}

double _titleStart(WidgetTester tester, int index) =>
    tester.getTopLeft(find.text('Song $index')).dx;

double _titleEnd(WidgetTester tester, int index) =>
    tester.getTopRight(find.text('Song $index')).dx;

Future<void> _frames(WidgetTester tester, int count) async {
  for (var frame = 0; frame < count; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  testWidgets('changing mode paints twelve rows without rebuilding each tick', (
    tester,
  ) async {
    final selecting = ValueNotifier(false);
    addTearDown(selecting.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: ValueListenableBuilder(
          valueListenable: selecting,
          builder: (_, on, _) => Column(
            children: [
              for (var index = 0; index < 12; index++)
                SelectionShift(
                  selecting: on,
                  width: 32,
                  child: SizedBox(key: ValueKey(index), width: 200, height: 40),
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    selecting.value = true;
    await tester.pump();
    final first = find.byKey(const ValueKey(0));
    final start = tester.getTopLeft(first).dx;
    var rebuilt = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      if (element.findAncestorWidgetOfExactType<SelectionShift>() != null) {
        rebuilt++;
      }
    };
    try {
      await _frames(tester, 12);
    } finally {
      debugOnRebuildDirtyWidget = previous;
    }
    expect(tester.getTopLeft(first).dx, greaterThan(start + 8));
    expect(rebuilt, 0);
  });

  testWidgets('low uses the checked layout on the first frame', (tester) async {
    final selecting = await _pumpRows(tester, tier: MaterialMotionTier.low);
    final before = _titleStart(tester, 0);
    selecting.value = true;
    await tester.pump();
    expect(_titleStart(tester, 0), greaterThan(before + 20));
    expect(tester.binding.transientCallbackCount, 0);
    selecting.value = false;
    await tester.pump();
    expect(_titleStart(tester, 0), before);
  });

  for (final (label, size) in [
    ('phone', const Size(400, 800)),
    ('tablet', const Size(1000, 800)),
  ]) {
    testWidgets('a Material $label row makes room for its check', (
      tester,
    ) async {
      final selecting = await _pumpRows(tester, size: size);
      final before = _titleStart(tester, 0);
      selecting.value = true;
      await tester.pump();
      // Drawn where it stood on the first frame, then eased aside.
      expect(_titleStart(tester, 0), moreOrLessEquals(before, epsilon: 0.5));
      expect(_titleStart(tester, 1), moreOrLessEquals(before, epsilon: 0.5));
      var last = before;
      var moved = 0;
      for (var frame = 0; frame < 40; frame++) {
        await _frames(tester, 1);
        final now = _titleStart(tester, 0);
        // The standard spring's overshoot stays under a tenth of a dp.
        expect(now, greaterThanOrEqualTo(last - 0.1));
        if (now > last + 0.01) moved++;
        last = now;
      }
      expect(moved, greaterThan(4));
      final selected = _titleStart(tester, 0);
      expect(selected, greaterThan(before + 20));
      expect(tester.binding.hasScheduledFrame, isFalse);

      // Leaving, it eases back over where the check was.
      selecting.value = false;
      await tester.pump();
      expect(_titleStart(tester, 0), moreOrLessEquals(selected, epsilon: 0.5));
      await _frames(tester, 6);
      expect(_titleStart(tester, 0), inExclusiveRange(before, selected));
      await tester.pumpAndSettle();
      expect(_titleStart(tester, 0), moreOrLessEquals(before));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }

  testWidgets('a row makes room by the same dp at every Interface size', (
    tester,
  ) async {
    final shifts = <double>[];
    for (final interfaceSize in [1.0, 0.8, 1.3]) {
      final selecting = await _pumpRows(tester, interfaceSize: interfaceSize);
      // Titles are measured in window pixels; the shift is in the app's dp.
      final scale =
          400 / MediaQuery.sizeOf(tester.element(find.text('Song 0'))).width;
      final before = _titleStart(tester, 0);
      selecting.value = true;
      await tester.pump();
      expect(_titleStart(tester, 0), moreOrLessEquals(before, epsilon: 0.5));
      await _frames(tester, 6);
      expect(_titleStart(tester, 0), greaterThan(before + 1));
      await tester.pumpAndSettle();
      shifts.add((_titleStart(tester, 0) - before) / scale);
      expect(tester.binding.hasScheduledFrame, isFalse);
    }
    expect(shifts.first, greaterThan(20));
    for (final shift in shifts) {
      expect(shift, moreOrLessEquals(shifts.first, epsilon: 0.5));
    }
  });

  testWidgets('what a change takes out of a row fades as it leaves', (
    tester,
  ) async {
    final selecting = await _pumpRows(tester);
    final end = find.byWidgetPredicate(
      (widget) => widget is SizedBox && widget.width == 48,
    );
    final check = find.byType(AnimatedSelectionCheckbox);
    double fade(Finder part) => tester
        .widget<FadeTransition>(
          find
              .ancestor(of: part.first, matching: find.byType(FadeTransition))
              .first,
        )
        .opacity
        .value;
    final placeOfEnd = tester.getCenter(end.first);
    selecting.value = true;
    await tester.pump();
    expect(end, findsNWidgets(2));
    expect(tester.getCenter(end.first).dx, closeTo(placeOfEnd.dx, 1));
    await _frames(tester, 4);
    expect(fade(end), inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(end, findsNothing);

    final placeOfCheck = tester.getCenter(check.first);
    selecting.value = false;
    await tester.pump();
    expect(check, findsNWidgets(2));
    expect(tester.getCenter(check.first).dx, closeTo(placeOfCheck.dx, 1));
    await _frames(tester, 4);
    expect(fade(check), inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(check, findsNothing);
  });

  testWidgets('a right-to-left row makes room from the right', (tester) async {
    final selecting = await _pumpRows(tester, direction: TextDirection.rtl);
    final before = _titleEnd(tester, 0);
    selecting.value = true;
    await tester.pump();
    expect(_titleEnd(tester, 0), moreOrLessEquals(before, epsilon: 0.5));
    await _frames(tester, 6);
    expect(_titleEnd(tester, 0), lessThan(before - 1));
    await tester.pumpAndSettle();
  });

  for (final (label, mornye, tv, reduced) in [
    ('Mornye', true, false, false),
    ('TV', false, true, false),
    ('reduced motion', false, false, true),
  ]) {
    testWidgets('a $label row moves at once', (tester) async {
      debugAndroidTvOverride = tv;
      addTearDown(() => debugAndroidTvOverride = null);
      final selecting = await _pumpRows(
        tester,
        size: tv ? const Size(960, 540) : const Size(400, 800),
        mornye: mornye,
        reducedMotion: reduced,
      );
      final before = _titleStart(tester, 0);
      selecting.value = true;
      await tester.pump();
      expect(_titleStart(tester, 0), greaterThan(before + 20));
      expect(tester.binding.transientCallbackCount, 0);
    });
  }
}
