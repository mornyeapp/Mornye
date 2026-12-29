import 'package:flutter/rendering.dart' show debugOnProfilePaint;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/routes/card_entrance.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/collection_scaffold.dart';

void main() {
  Future<void> pumpRows(
    WidgetTester tester, {
    Size view = const Size(400, 900),
    Duration? staggerDelay,
    int count = 14,
    MaterialMotionTier tier = MaterialMotionTier.flagship,
  }) async {
    tester.view.physicalSize = view;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (_, child) => MaterialMotionScope(tier: tier, child: child!),
        home: Scaffold(
          body: ListView(
            children: [
              for (var i = 0; i < count; i++)
                StaggeredListItem(
                  index: i,
                  staggerDelay: staggerDelay,
                  child: SizedBox(height: 60, child: Text('row $i')),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// The opacity row [index] is drawn with; null when it does not animate.
  double? opacity(WidgetTester tester, int index) {
    final fade = find.descendant(
      skipOffstage: false,
      of: find.ancestor(
        of: find.text('row $index', skipOffstage: false),
        matching: find.byType(StaggeredListItem, skipOffstage: false),
      ),
      matching: find.byType(FadeTransition, skipOffstage: false),
    );
    if (fade.evaluate().isEmpty) return null;
    return tester.widget<FadeTransition>(fade).opacity.value;
  }

  double rise(WidgetTester tester, int index) =>
      tester.getTopLeft(find.text('row $index')).dy - index * 60;

  // Advance at the display cadence. One long pump models a missed frame.
  Future<void> advance(WidgetTester tester, int milliseconds) async {
    final frame = SteadyStartTicks.frameForRate(
      tester.view.display.refreshRate,
    );
    var remaining = Duration(milliseconds: milliseconds);
    while (remaining > frame) {
      await tester.pump(frame);
      remaining -= frame;
    }
    await tester.pump(remaining);
  }

  for (final lateRows in [false, true]) {
    testWidgets('refilling the card cache leaves hidden rows still '
        '(late rows: $lateRows)', (tester) async {
      tester.view.physicalSize = const Size(400, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final theme = AppTheme.light();
      final songs = SliverList.builder(
        itemCount: 30,
        itemBuilder: (_, i) => StaggeredListItem(
          index: i,
          child: SizedBox(height: 60, child: Text('row $i')),
        ),
      );
      Future<void> show({required bool opening, required bool loaded}) =>
          tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: CardEntrance(
                opening: opening,
                child: CollectionScaffold(
                  scrollController: scroll,
                  isSelectionMode: false,
                  onExitSelectionMode: () {},
                  appBar: const SliverToBoxAdapter(
                    child: SizedBox(height: 250),
                  ),
                  slivers: [if (loaded) songs],
                ),
              ),
            ),
          );

      await show(opening: true, loaded: !lateRows);
      await advance(tester, 550);
      final cached = find.text('row 3', skipOffstage: false);
      expect(cached, findsNothing);
      await show(opening: false, loaded: !lateRows);
      if (lateRows) {
        await tester.pump(const Duration(milliseconds: 16));
        await show(opening: false, loaded: true);
        expect(opacity(tester, 0), inExclusiveRange(0, 1));
        await advance(tester, 90);
        // Row 2 starts at 370, so even the partial row must still rise.
        expect(opacity(tester, 2), inExclusiveRange(0, 1));
      } else {
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.binding.transientCallbackCount, 0);
        expect(tester.binding.hasScheduledFrame, isFalse);
      }
      expect(cached, findsOneWidget);
      expect(opacity(tester, 3), 1);
      scroll.jumpTo(200);
      await tester.pump();
      expect(find.text('row 3').hitTestable(), findsOneWidget);
      expect(opacity(tester, 3), anyOf(isNull, 1));
      await tester.pumpAndSettle();
    });
  }

  for (final count in [12, 24]) {
    testWidgets('$count rows rise without rebuilding or repainting text', (
      tester,
    ) async {
      tester.view.display.refreshRate = 120;
      addTearDown(tester.view.display.resetRefreshRate);
      await pumpRows(
        tester,
        view: count == 12 ? const Size(400, 900) : const Size(800, 1500),
        count: count,
      );
      final rows = tester.renderObjectList(find.byType(Text)).toSet();
      expect(rows, hasLength(count));
      final start = rise(tester, count - 1);
      final originals = find
          .descendant(
            of: find.byType(StaggeredListItem),
            matching: find.byWidgetPredicate((_) => true),
          )
          .evaluate()
          .toSet();
      var builds = 0;
      var paints = 0;
      final oldBuild = debugOnRebuildDirtyWidget;
      final oldPaint = debugOnProfilePaint;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        oldBuild?.call(element, builtOnce);
        if (originals.contains(element)) builds++;
      };
      debugOnProfilePaint = (object) {
        oldPaint?.call(object);
        if (rows.contains(object)) paints++;
      };
      addTearDown(() {
        debugOnRebuildDirtyWidget = oldBuild;
        debugOnProfilePaint = oldPaint;
      });
      for (var i = 0; i < 24; i++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
      expect(rise(tester, count - 1), lessThan(start));
      expect(builds, 0);
      // The first row painted on mount, the others once each as they appeared.
      expect(paints, count - 1);
      await tester.pumpAndSettle();
    });
  }

  for (final (rate, lead) in [(60.0, 16000), (90.0, 11111), (120.0, 8333)]) {
    testWidgets('the first row follows $rate Hz without changing the stagger', (
      tester,
    ) async {
      tester.view.display.refreshRate = rate;
      addTearDown(tester.view.display.resetRefreshRate);
      await pumpRows(tester);
      final fade = AppMotion.effectsFast(
        tester.element(find.byType(StaggeredListItem).first),
        const AppMotionSpec(Duration(milliseconds: 250), Curves.easeOutCubic),
      );
      final slide = AppMotion.materialPage;
      final first = fade.curve.transform(lead / fade.duration.inMicroseconds);
      final moved = slide.curve.transform(lead / slide.duration.inMicroseconds);
      expect(opacity(tester, 0), closeTo(first, 1e-6));
      expect(rise(tester, 0), closeTo(16 * (1 - moved), 1e-6));
      expect(opacity(tester, 1), 0);
      await advance(tester, 30);
      expect(opacity(tester, 1), closeTo(first, 1e-6));
      expect(rise(tester, 1), closeTo(16 * (1 - moved), 1e-6));
      await tester.pumpAndSettle();
    });
  }

  for (final rate in [60.0, 90.0, 120.0]) {
    testWidgets('a late layout preserves the row stagger at $rate Hz', (
      tester,
    ) async {
      tester.view.display.refreshRate = rate;
      addTearDown(tester.view.display.resetRefreshRate);
      final frame = SteadyStartTicks.frameForRate(rate);
      await pumpRows(tester);
      await tester.pump(frame);
      final first = opacity(tester, 0)!;
      final offset = rise(tester, 0);
      final next = opacity(tester, 1)!;
      await tester.pumpWidget(const SizedBox());

      await pumpRows(tester);
      await tester.pump(const Duration(milliseconds: 85));
      expect(opacity(tester, 0), closeTo(first, 1e-6));
      expect(rise(tester, 0), closeTo(offset, 1e-6));
      expect(opacity(tester, 1), closeTo(next, 1e-6));
      expect(opacity(tester, 2), 0);
      await tester.pump(frame);
      expect(opacity(tester, 0), greaterThan(first));
      expect(rise(tester, 0), lessThan(offset));
      await tester.pumpAndSettle();
      expect(opacity(tester, 11), 1);
    });
  }

  testWidgets('a low tier needs no per-row animation on first opening', (
    tester,
  ) async {
    await pumpRows(tester, tier: MaterialMotionTier.low);
    expect(opacity(tester, 0), isNull);
    expect(opacity(tester, 11), isNull);
    expect(rise(tester, 11), 0);
    expect(find.text('row 0').hitTestable(), findsOneWidget);
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('a mid tier keeps a short stagger with half the travel', (
    tester,
  ) async {
    await pumpRows(tester, tier: MaterialMotionTier.mid);
    expect(opacity(tester, 0), greaterThan(0));
    expect(opacity(tester, 11), 0);
    expect(rise(tester, 11), closeTo(8, .01));
    await advance(tester, 130);
    expect(opacity(tester, 11), opacity(tester, 3));
    expect(opacity(tester, 11), inExclusiveRange(0, 1));
    await advance(tester, 195);
    expect(rise(tester, 11), 0);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('a phone reveals a screenful within half a second', (
    tester,
  ) async {
    await pumpRows(tester);
    // The whole first screen takes part, the last rows starting together.
    expect(opacity(tester, 11), isNotNull);
    expect(opacity(tester, 12), isNull);
    await advance(tester, 160);
    expect(opacity(tester, 5), closeTo(opacity(tester, 11)!, 1e-6));
    await tester.pump(const Duration(milliseconds: 300));
    for (var i = 0; i < 12; i++) {
      expect(opacity(tester, i), 1, reason: 'row $i');
      // Standard spatial spring: no overshoot worth a pixel.
      expect(rise(tester, i), closeTo(0, 0.5), reason: 'row $i');
    }
    await tester.pumpAndSettle();
  });

  testWidgets('the rows rise without passing their place', (tester) async {
    await pumpRows(tester);
    for (var frame = 0; frame < 40; frame++) {
      await tester.pump(const Duration(milliseconds: 12));
      expect(rise(tester, 0), greaterThan(-0.5));
    }
  });

  testWidgets('a retained row keeps moving and takes taps where it is drawn', (
    tester,
  ) async {
    var taps = 0;
    const target = ValueKey('target');
    Widget row(int index) => MaterialApp(
      home: Scaffold(
        body: StaggeredListItem(
          index: index,
          child: GestureDetector(
            onTap: () => taps++,
            behavior: HitTestBehavior.opaque,
            child: const SizedBox(key: target, width: 100, height: 60),
          ),
        ),
      ),
    );
    double top() => tester.getTopLeft(find.byKey(target)).dy;

    tester.view.display.refreshRate = 120;
    addTearDown(tester.view.display.resetRefreshRate);
    await tester.pumpWidget(row(0));
    await advance(tester, 50);
    final before = top();
    double alpha() => tester
        .widget<FadeTransition>(
          find.descendant(
            of: find.byType(StaggeredListItem),
            matching: find.byType(FadeTransition),
          ),
        )
        .opacity
        .value;
    final shown = alpha();
    expect(shown, inExclusiveRange(0, 1));
    await tester.pumpWidget(row(3));
    expect(top(), closeTo(before, 1e-6));
    expect(alpha(), closeTo(shown, 1e-6));
    await tester.pump(const Duration(milliseconds: 16));
    final moved = top();
    expect(moved, inExclusiveRange(0, before));
    expect(alpha(), greaterThan(shown));
    await tester.pumpWidget(row(0));
    expect(top(), closeTo(moved, 1e-6));
    await tester.tapAt(Offset(10, moved - 1));
    expect(taps, 0);
    await tester.tapAt(Offset(10, moved + 1));
    expect(taps, 1);
    await tester.pump(const Duration(milliseconds: 16));
    expect(top(), lessThan(moved));
    // Moving the row does not give it another full animation to finish.
    await tester.pump(
      AppMotion.materialPage.duration - const Duration(milliseconds: 82),
    );
    expect(top(), closeTo(0, 1e-6));
    expect(alpha(), 1);
    await tester.pumpAndSettle();
    expect(top(), 0);
  });

  testWidgets('the reveal follows the animation speed', (tester) async {
    addTearDown(() => MotionPace.speed = 1);
    MotionPace.speed = 0.5;
    await pumpRows(tester);
    await advance(tester, 460);
    expect(opacity(tester, 11), lessThan(1));
    await tester.pumpAndSettle();
    expect(opacity(tester, 11), 1);
  });

  testWidgets('a list with its own stagger keeps it', (tester) async {
    await pumpRows(tester, staggerDelay: const Duration(milliseconds: 100));
    expect(opacity(tester, 10), isNull);
    await advance(tester, 460);
    expect(opacity(tester, 9), lessThan(1));
    await tester.pumpAndSettle();
  });

  testWidgets('a Material tablet reveals its taller screenful the same way', (
    tester,
  ) async {
    await pumpRows(tester, view: const Size(800, 1200));
    // Rows past the phone's twelve rise too, with the last steps together.
    expect(opacity(tester, 13), isNotNull);
    await advance(tester, 200);
    expect(opacity(tester, 13), opacity(tester, 5));
    await tester.pumpAndSettle();
    expect(opacity(tester, 13), 1);
  });
}
