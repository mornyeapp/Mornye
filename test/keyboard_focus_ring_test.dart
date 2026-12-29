import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/keyboard_focus_ring.dart';
import 'package:mornye/widgets/skip_autofocus.dart';

Widget _app({bool mornye = false}) => MaterialApp(
  theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
  builder: (context, child) => KeyboardFocusRing(child: child!),
  home: Scaffold(
    body: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FilledButton(onPressed: () {}, child: const Text('First')),
        IconButton(
          tooltip: 'Second',
          onPressed: () {},
          icon: const Icon(Icons.add),
        ),
        const SizedBox(width: 200, child: TextField()),
      ],
    ),
  ),
);

FocusRingTarget? _ring(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((paint) => paint.painter)
    .whereType<FocusRingPainter>()
    .single
    .target;

Future<void> _tab(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('Tab rings the focused control in the secondary color, '
      'around its own shape', (tester) async {
    await tester.pumpWidget(_app());
    expect(_ring(tester), isNull);

    await _tab(tester);
    final first = find.byType(FilledButton);
    var ring = _ring(tester)!;
    // Around the button's visible shape, not its larger tap target.
    expect(
      ring.rect,
      tester.getRect(
        find.descendant(of: first, matching: find.byType(InkWell)),
      ),
    );
    expect(ring.shape, isA<StadiumBorder>());
    final painter = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<FocusRingPainter>()
        .single;
    expect(
      painter.target!.color,
      Theme.of(tester.element(first)).colorScheme.secondary,
    );

    await _tab(tester);
    ring = _ring(tester)!;
    expect(ring.rect.center, tester.getCenter(find.byType(IconButton)));

    // A text field shows its own focus.
    await _tab(tester);
    expect(_ring(tester), isNull);
  });

  testWidgets('a pointer click shows no ring', (tester) async {
    await tester.pumpWidget(_app());
    await _tab(tester);
    expect(_ring(tester), isNotNull);
    final mouse = await tester.startGesture(
      tester.getCenter(find.text('First')),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.up();
    await tester.pump();
    await tester.pump();
    expect(_ring(tester), isNull);
  });

  testWidgets('the Mornye style draws no ring', (tester) async {
    await tester.pumpWidget(_app(mornye: true));
    await tester.pumpAndSettle();
    await _tab(tester);
    expect(_ring(tester), isNull);
  });

  testWidgets('Tab passes over the hidden copies a button group measures, '
      'and no ring marks a hidden control', (tester) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    Widget button(String label) =>
        TextButton(onPressed: () {}, child: Text(label));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) => KeyboardFocusRing(child: child!),
        home: Scaffold(
          body: Column(
            children: [
              SkipAutofocus(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    button('Shown'),
                    Opacity(opacity: 0, child: button('Measured')),
                  ],
                ),
              ),
              button('After'),
              Opacity(opacity: 0, child: button('Hidden')),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    bool focusedOn(String label) {
      final focused = FocusManager.instance.primaryFocus?.context;
      final target = tester.element(
        find.ancestor(of: find.text(label), matching: find.byType(TextButton)),
      );
      var found = false;
      focused?.visitAncestorElements((element) {
        found = element == target;
        return !found;
      });
      return found;
    }

    await _tab(tester);
    expect(focusedOn('Shown'), isTrue);
    await _tab(tester);
    expect(focusedOn('After'), isTrue);
    expect(_ring(tester), isNotNull);
    // Outside a group the hidden control keeps its stop, without a ring.
    await _tab(tester);
    expect(focusedOn('Hidden'), isTrue);
    expect(_ring(tester), isNull);
  });

  group('a bar over a list', () {
    // Ten 64 dp buttons in a 600 dp list, under a 120 dp bar at its bottom
    // that takes clicks, as the player and selection bars do. With [room]
    // the list scrolls past its last button far enough to clear the bar.
    Widget page({bool mornye = false, bool room = true}) => MaterialApp(
      theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
      builder: (context, child) => KeyboardFocusRing(child: child!),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 600,
            child: Stack(
              children: [
                ListView(
                  children: [
                    for (var i = 0; i < 10; i++)
                      SizedBox(
                        height: 64,
                        child: TextButton(
                          onPressed: () {},
                          child: Text('Button $i'),
                        ),
                      ),
                    if (room) const SizedBox(height: 140),
                  ],
                ),
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 120,
                  child: ColoredBox(
                    key: Key('bar'),
                    color: Colors.blueGrey,
                    child: SizedBox.expand(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    Rect button(WidgetTester tester, int i) => tester.getRect(
      find.ancestor(
        of: find.text('Button $i'),
        matching: find.byType(TextButton),
      ),
    );

    testWidgets('Tab scrolls the focused control clear of the bar', (
      tester,
    ) async {
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      final bar = tester.getRect(find.byKey(const Key('bar')));
      for (var i = 0; i < 10; i++) {
        await _tab(tester);
        await tester.pumpAndSettle();
        expect(
          button(tester, i).bottom,
          lessThanOrEqualTo(bar.top - KeyboardFocusRing.gap),
          reason: 'Button $i',
        );
        expect(_ring(tester)?.clip, isNull);
      }
    });

    testWidgets('a ring is cut where the bar covers its control, and not '
        'drawn under it', (tester) async {
      await tester.pumpWidget(page(room: false));
      await tester.pumpAndSettle();
      final bar = tester.getRect(find.byKey(const Key('bar')));
      // The list ends at Button 9, so the last three stay at least partly
      // under the bar.
      for (var i = 0; i < 10; i++) {
        await _tab(tester);
        await tester.pumpAndSettle();
      }
      final last = button(tester, 9);
      expect(last.top, greaterThanOrEqualTo(bar.top));
      expect(_ring(tester), isNull, reason: 'covered whole');

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await _tab(tester);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      final partly = button(tester, 8);
      expect(partly.top, lessThan(bar.top));
      expect(partly.bottom, greaterThan(bar.top));
      final ring = _ring(tester)!;
      expect(ring.clip, isNotNull);
      expect(ring.clip!.bottom, closeTo(bar.top, 1));
    });

    testWidgets('Tab wrapping back to a field brings it out from under a '
        'pinned title', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          builder: (context, child) => KeyboardFocusRing(child: child!),
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 600,
              child: CustomScrollView(
                slivers: [
                  const SliverAppBar(
                    pinned: true,
                    toolbarHeight: 64,
                    title: Text('Page'),
                  ),
                  SliverList.list(
                    children: [
                      const TextField(key: Key('field')),
                      for (var i = 0; i < 10; i++)
                        SizedBox(
                          height: 64,
                          child: TextButton(
                            onPressed: () {},
                            child: Text('Button $i'),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (var i = 0; i < 11; i++) {
        await _tab(tester);
        await tester.pumpAndSettle();
      }
      final title = tester.getRect(find.byType(AppBar));
      expect(button(tester, 9).bottom, lessThanOrEqualTo(600));
      // Past the last button Tab wraps to the field at the page's top.
      await _tab(tester);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byKey(const Key('field'))).top,
        greaterThanOrEqualTo(title.bottom),
      );
    });

    testWidgets('the Mornye style leaves the list where it was', (
      tester,
    ) async {
      await tester.pumpWidget(page(mornye: true));
      await tester.pumpAndSettle();
      final bar = tester.getRect(find.byKey(const Key('bar')));
      for (var i = 0; i < 8; i++) {
        await _tab(tester);
        await tester.pumpAndSettle();
      }
      expect(button(tester, 7).bottom, greaterThan(bar.top));
    });
  });
}
