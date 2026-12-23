import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/app.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/computer_scrollbar.dart';

Widget _app({ThemeData? theme, bool reduceMotion = false, bool rtl = false}) =>
    MaterialApp(
      theme: theme ?? AppTheme.light(),
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(800, 600),
          disableAnimations: reduceMotion,
        ),
        child: Directionality(
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          child: ScrollConfiguration(
            behavior: appScrollBehavior(disableOverscrollEffects: false),
            child: ListView(
              children: [
                for (var i = 0; i < 100; i++)
                  SizedBox(height: 40, child: Text('Row $i')),
              ],
            ),
          ),
        ),
      ),
    );

/// The thumb as painted: its rounded rectangle, or null when none is drawn.
Rect? _thumb(WidgetTester tester) {
  Rect? thumb;
  final layer = tester.renderObject(find.byType(ComputerScrollbar));
  expect(
    layer,
    paints..something((method, arguments) {
      if (method != #drawRRect) return false;
      thumb = (arguments.first as RRect).outerRect;
      return true;
    }),
  );
  return thumb;
}

Future<void> _wheel(WidgetTester tester) => tester.sendEventToBinding(
  const PointerScrollEvent(
    position: Offset(400, 300),
    scrollDelta: Offset(0, 40),
  ),
);

Color _thumbColor(WidgetTester tester) {
  Color? color;
  expect(
    tester.renderObject(find.byType(ComputerScrollbar)),
    paints..something((method, arguments) {
      if (method != #drawRRect) return false;
      color = (arguments[1] as Paint).color;
      return true;
    }),
  );
  return color!;
}

void main() {
  setUp(() => debugDesktopPlatformOverride = true);
  tearDown(() => debugDesktopPlatformOverride = null);

  testWidgets('the thumb hides while the page scrolls, comes out for a pointer '
      'at the edge, grows under it and while dragged, then goes', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    expect(find.byType(ComputerScrollbar), findsOneWidget);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(400, 300));
    addTearDown(mouse.removePointer);
    await _wheel(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(_thumbColor(tester).a, 0);

    // Near the edge, over the end of a row, it is thin.
    await mouse.moveTo(const Offset(780, 500));
    await tester.pumpAndSettle();
    final rest = _thumb(tester)!;
    expect(rest.width, 8);
    final restColor = _thumbColor(tester);
    expect(restColor.a, greaterThan(0));

    await mouse.moveTo(Offset(796, rest.center.dy));
    final widths = <double>[];
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      widths.add(_thumb(tester)!.width);
    }
    await tester.pumpAndSettle();
    expect(_thumb(tester)!.width, 12);
    expect(
      widths.where((width) => width > 8 && width < 12),
      isNotEmpty,
      reason: 'it grows, not jumps: $widths',
    );
    for (var i = 1; i < widths.length; i++) {
      expect(widths[i], greaterThanOrEqualTo(widths[i - 1]));
    }
    expect(_thumbColor(tester).a, greaterThan(restColor.a));
    // It stays on the window's edge as it grows.
    expect(_thumb(tester)!.right, rest.right);

    // Held and dragged it stays wide and darkens further.
    final hovered = _thumbColor(tester);
    await mouse.down(Offset(796, rest.center.dy));
    await mouse.moveBy(const Offset(0, 40));
    await tester.pumpAndSettle();
    expect(_thumb(tester)!.width, 12);
    expect(_thumbColor(tester).a, greaterThan(hovered.a));
    await mouse.up();
    await tester.pumpAndSettle();

    // Away from it, it goes before the base class would fade it.
    await mouse.moveTo(const Offset(400, 300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(_thumbColor(tester).a, 0);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('reduced motion grows the thumb at once', (tester) async {
    await tester.pumpWidget(_app(reduceMotion: true));
    await tester.pump();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(400, 300));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(const Offset(796, 300));
    await tester.pumpAndSettle();
    expect(_thumb(tester)!.width, 12);
    await mouse.moveTo(const Offset(780, 300));
    await tester.pump();
    expect(_thumb(tester)!.width, 8);
    await mouse.moveTo(const Offset(400, 300));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('a pointer in the page of a right-to-left list brings nothing '
      'out, one at its left edge does', (tester) async {
    await tester.pumpWidget(_app(rtl: true));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(400, 300));
    addTearDown(mouse.removePointer);
    await _wheel(tester);
    await mouse.moveTo(const Offset(790, 300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(_thumbColor(tester).a, 0);
    await mouse.moveTo(const Offset(20, 300));
    await tester.pumpAndSettle();
    expect(_thumbColor(tester).a, greaterThan(0));
    expect(_thumb(tester)!.left, 2);
  });

  testWidgets('a cut-off menu or dialog keeps its bar in view', (tester) async {
    final theme = AppTheme.light();
    await tester.pumpWidget(
      _app(
        theme: theme.copyWith(
          scrollbarTheme: theme.scrollbarTheme.copyWith(
            thumbVisibility: const WidgetStatePropertyAll(true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_thumbColor(tester).a, greaterThan(0));
  });

  testWidgets('Mornye on a computer follows, a tablet has none', (
    tester,
  ) async {
    await tester.pumpWidget(_app(theme: MornyeTheme.build(Brightness.light)));
    await _wheel(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(_thumbColor(tester).a, 0);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(400, 300));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(const Offset(780, 300));
    await tester.pumpAndSettle();
    expect(_thumb(tester)!.width, 6);
    expect(_thumbColor(tester).a, greaterThan(0));

    await tester.pumpWidget(const SizedBox());
    debugDesktopPlatformOverride = false;
    await tester.pumpWidget(_app());
    expect(find.byType(ComputerScrollbar), findsNothing);
    expect(
      Theme.of(tester.element(find.byType(ListView))).scrollbarTheme,
      const ScrollbarThemeData(),
    );
  });
}
