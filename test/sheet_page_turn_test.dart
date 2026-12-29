import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/sheet_pages.dart';

import 'support/tooltip_finder.dart';

Widget _page(String name, double height) => SizedBox(
  key: ValueKey(name),
  width: 300,
  height: height,
  child: ColoredBox(color: name == 'A' ? Colors.red : Colors.blue),
);

Widget _app(
  SheetPagesController controller, {
  TextDirection direction = TextDirection.ltr,
  bool reduceMotion = false,
  MaterialMotionTier tier = MaterialMotionTier.mid,
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(reduceMotion: reduceMotion),
    child: MaterialMotionScope(
      tier: tier,
      child: Directionality(
        textDirection: direction,
        child: Align(
          alignment: Alignment.topCenter,
          child: SheetPages(controller: controller),
        ),
      ),
    ),
  ),
);

Finder _pageNamed(String name) => find.byKey(ValueKey(name));

double _alpha(WidgetTester tester, String name) {
  final opacity = find
      .ancestor(
        of: _pageNamed(name),
        matching: find.byWidgetPredicate(
          (w) => w is Opacity || w is FadeTransition,
        ),
      )
      .first;
  return switch (tester.widget(opacity)) {
    Opacity(:final opacity) => opacity,
    FadeTransition(:final opacity) => opacity.value,
    _ => throw StateError('Missing page opacity'),
  };
}

void main() {
  for (final direction in TextDirection.values) {
    testWidgets(
      'an early Back keeps both page positions and alpha ($direction)',
      (tester) async {
        final pages = SheetPagesController((_) => _page('A', 120));
        addTearDown(pages.dispose);
        await tester.pumpWidget(_app(pages, direction: direction));
        final atRest = tester.getTopLeft(_pageNamed('A'));
        pages.open((_) => _page('B', 260));
        await tester.pump();
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 12));
        }
        final a = tester.getTopLeft(_pageNamed('A'));
        final b = tester.getTopLeft(_pageNamed('B'));
        final alphaA = _alpha(tester, 'A');
        final alphaB = _alpha(tester, 'B');
        expect(
          a.dx,
          direction == TextDirection.ltr
              ? lessThan(atRest.dx)
              : greaterThan(atRest.dx),
        );
        expect(alphaA, inExclusiveRange(0, 1));
        pages.back();
        await tester.pump();
        expect(tester.getTopLeft(_pageNamed('A')), a);
        expect(tester.getTopLeft(_pageNamed('B')), b);
        expect(_alpha(tester, 'A'), closeTo(alphaA, 0.0001));
        expect(_alpha(tester, 'B'), closeTo(alphaB, 0.0001));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(_pageNamed('A')), atRest);
        expect(_alpha(tester, 'A'), 1);
        expect(_pageNamed('B'), findsNothing);
      },
    );
  }

  testWidgets('a third page keeps the part of the first still on screen', (
    tester,
  ) async {
    final pages = SheetPagesController((_) => _page('A', 120));
    addTearDown(pages.dispose);
    await tester.pumpWidget(_app(pages));
    pages.open((_) => _page('B', 240));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final a = tester.getTopLeft(_pageNamed('A'));
    final alpha = _alpha(tester, 'A');
    expect(alpha, inExclusiveRange(0, 1));
    pages.open((_) => _page('C', 160));
    await tester.pump();
    expect(tester.getTopLeft(_pageNamed('A')), a);
    expect(_alpha(tester, 'A'), closeTo(alpha, 0.0001));
    expect(_pageNamed('A').hitTestable(), findsNothing);
    pages.backToFirst();
    await tester.pump();
    expect(tester.getTopLeft(_pageNamed('A')), a);
    expect(_alpha(tester, 'A'), closeTo(alpha, 0.0001));
    await tester.pumpAndSettle();
    expect(_alpha(tester, 'A'), 1);
    expect(find.byKey(const ValueKey('C'), skipOffstage: false), findsNothing);
  });

  testWidgets('the slide and fade paint without rebuilding the page slots', (
    tester,
  ) async {
    final pages = SheetPagesController((_) => _page('A', 120));
    addTearDown(pages.dispose);
    await tester.pumpWidget(_app(pages));
    pages.open((_) => _page('B', 240));
    await tester.pump();
    // Process the single focus handoff without advancing the animation.
    await tester.pump();
    final start = tester.getTopLeft(_pageNamed('B'));
    var builds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.findAncestorWidgetOfExactType<SheetPages>() != null) {
        builds++;
      }
    };
    try {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
    } finally {
      debugOnRebuildDirtyWidget = previous;
    }
    expect(tester.getTopLeft(_pageNamed('B')).dx, lessThan(start.dx));
    expect(_alpha(tester, 'B'), inExclusiveRange(0, 1));
    expect(builds, 0);
    await tester.pumpAndSettle();
  });

  testWidgets('two different pages in adjacent frames keep the last height', (
    tester,
  ) async {
    final pages = SheetPagesController((_) => _page('A', 120));
    addTearDown(pages.dispose);
    await tester.pumpWidget(_app(pages));
    double height() => tester.getSize(find.byType(SheetPages)).height;
    expect(height(), 120);
    pages.open((_) => _page('B', 420));
    await tester.pump();
    expect(height(), 120);
    pages.back();
    await tester.pump();
    expect(height(), 120);
    await tester.pumpAndSettle();
    expect(height(), 120);
    pages.open((_) => _page('B', 420));
    await tester.pump();
    pages.open((_) => _page('C', 160));
    await tester.pump();
    expect(height(), 120);
    await tester.pumpAndSettle();
    expect(height(), 160);
  });

  testWidgets('a page that is hidden is not built for the next turn', (
    tester,
  ) async {
    var builds = 0;
    final pages = SheetPagesController((_) {
      builds++;
      return _page('A', 100);
    });
    addTearDown(pages.dispose);
    await tester.pumpWidget(_app(pages));
    pages.open((_) => _page('B', 200));
    await tester.pumpAndSettle();
    builds = 0;
    pages.open((_) => _page('C', 240));
    await tester.pumpAndSettle();
    pages.back();
    await tester.pumpAndSettle();
    expect(builds, 0);
    expect(_pageNamed('B'), findsOneWidget);
    pages.back();
    await tester.pumpAndSettle();
    expect(_pageNamed('A'), findsOneWidget);
  });

  testWidgets('a page reads new data when it comes back into view', (
    tester,
  ) async {
    var title = 'First';
    final pages = SheetPagesController((_) => Text(title));
    addTearDown(pages.dispose);
    await tester.pumpWidget(_app(pages));
    pages.open((_) => _page('B', 200));
    await tester.pumpAndSettle();
    title = 'Updated';
    pages.back();
    await tester.pumpAndSettle();
    expect(find.text('Updated'), findsOneWidget);
    title = 'From parent';
    await tester.pumpWidget(_app(pages));
    expect(find.text('From parent'), findsOneWidget);
  });

  testWidgets('a transparent incoming page cannot accept an accidental tap', (
    tester,
  ) async {
    final pages = SheetPagesController((_) => _page('A', 180));
    addTearDown(pages.dispose);
    await tester.pumpWidget(_app(pages));
    pages.open((_) => _page('B', 180));
    await tester.pump();
    expect(_alpha(tester, 'B'), 0);
    expect(_pageNamed('B').hitTestable(), findsNothing);
    expect(_pageNamed('A').hitTestable(), findsNothing);
    await tester.pumpAndSettle();
    expect(_pageNamed('B').hitTestable(), findsOneWidget);
  });

  testWidgets('a held Back cannot pop a replacement sheet page', (
    tester,
  ) async {
    final pages = SheetPagesController((_) => _page('A', 120));
    addTearDown(pages.dispose);
    await tester.pumpWidget(_app(pages));
    pages.open((_) => _page('B', 120));
    await tester.pumpAndSettle();
    pages.open((_) => const Material(child: SheetPageHeader(title: 'C')));
    await tester.pumpAndSettle();
    final held = await tester.startGesture(
      tester.getCenter(findByTooltip('Back')),
    );

    // Another way back and a new choice while C is still fading out.
    pages.back();
    pages.open((_) => _page('D', 120));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.text('C'), findsOneWidget);
    expect(pages.depth, 2);
    await held.up();
    await tester.pumpAndSettle();
    expect(pages.depth, 2);
    expect(_pageNamed('D').hitTestable(), findsOneWidget);
  });

  testWidgets('Back belongs to its page even before the next frame', (
    tester,
  ) async {
    final pages = SheetPagesController((_) => _page('A', 120));
    addTearDown(pages.dispose);
    await tester.pumpWidget(_app(pages));
    pages.open((_) => const Material(child: SheetPageHeader(title: 'B')));
    await tester.pumpAndSettle();
    final held = await tester.startGesture(
      tester.getCenter(findByTooltip('Back')),
    );
    pages.back();
    pages.open((_) => const Material(child: SheetPageHeader(title: 'C')));
    await held.up();
    await tester.pumpAndSettle();
    expect(find.text('C'), findsOneWidget);
    await tester.tap(findByTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_pageNamed('A'), findsOneWidget);
  });

  testWidgets('a held action stays cancelled when its page returns', (
    tester,
  ) async {
    var presses = 0;
    final pages = SheetPagesController(
      (_) => Material(
        child: TextButton(
          onPressed: () => presses++,
          child: const Text('Choose'),
        ),
      ),
    );
    addTearDown(pages.dispose);
    await tester.pumpWidget(_app(pages));
    final choose = find.text('Choose');
    final held = await tester.startGesture(tester.getCenter(choose));
    pages.open((_) => _page('B', 120));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    pages.back();
    await tester.pump();
    await held.up();
    await tester.pumpAndSettle();
    expect(presses, 0);
    await tester.tap(choose);
    expect(presses, 1);
  });

  testWidgets('a parked page cannot keep or request keyboard focus', (
    tester,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final pages = SheetPagesController(
      (_) => Focus(focusNode: focus, child: _page('A', 180)),
    );
    addTearDown(pages.dispose);
    await tester.pumpWidget(_app(pages));
    focus.requestFocus();
    await tester.pump();
    expect(focus.hasPrimaryFocus, isTrue);
    pages.open((_) => _page('B', 180));
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isFalse);
    expect(focus.canRequestFocus, isFalse);
    pages.back();
    await tester.pumpAndSettle();
    expect(focus.canRequestFocus, isTrue);
  });

  testWidgets('a replacement controller owns the next turn immediately', (
    tester,
  ) async {
    final first = SheetPagesController((_) => _page('A', 150));
    final second = SheetPagesController((_) => _page('B', 210));
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    await tester.pumpWidget(_app(first));
    first.open((_) => _page('C', 340));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pumpWidget(_app(second));
    expect(_alpha(tester, 'B'), 1);
    expect(first.route, isNull);
    first.dismiss();
    await tester.pump();
    expect(_pageNamed('B'), findsOneWidget);
    expect(tester.getSize(find.byType(SheetPages)).height, 210);
    second.open((_) => _page('D', 299));
    await tester.pumpAndSettle();
    expect(_pageNamed('D'), findsOneWidget);
    first.back();
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    first.open((_) => _page('E', 140));
    expect(tester.takeException(), isNull);
  });

  testWidgets('disabling animations settles a warning on the same frame', (
    tester,
  ) async {
    for (final form in SheetPageForm.values) {
      Future<void> show(String? warning, {bool still = false}) =>
          tester.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(disableAnimations: still),
                child: SheetPageFrame(
                  form: form,
                  child: SheetPageHeader(
                    title: 'Format',
                    subtitle: 'Ready',
                    warning: warning,
                    goesBack: false,
                  ),
                ),
              ),
            ),
          );
      final previous = find.text(
        form == SheetPageForm.panel ? 'Format' : 'Ready',
      );
      await show(null);
      await show('Unavailable');
      await tester.pump(const Duration(milliseconds: 32));
      expect(previous, findsOneWidget);
      await show('Unavailable', still: true);
      expect(previous, findsNothing);
      expect(find.text('Unavailable'), findsOneWidget);
      await show(null, still: true);
      expect(find.text('Unavailable'), findsNothing);
      expect(previous, findsOneWidget);
    }
  });

  testWidgets('reduced motion and low tier leave a single settled page', (
    tester,
  ) async {
    final pages = SheetPagesController((_) => _page('A', 100));
    addTearDown(pages.dispose);
    await tester.pumpWidget(_app(pages));
    pages.open((_) => _page('B', 210));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pumpWidget(_app(pages, reduceMotion: true));
    await tester.pump();
    expect(_pageNamed('A'), findsNothing);
    expect(_alpha(tester, 'B'), 1);
    expect(tester.getSize(find.byType(SheetPages)).height, 210);
    await tester.pumpWidget(_app(pages, tier: MaterialMotionTier.low));
    pages.back();
    await tester.pump();
    expect(_pageNamed('B'), findsNothing);
    expect(_alpha(tester, 'A'), 1);
    expect(tester.getSize(find.byType(SheetPages)).height, 100);
  });
}
