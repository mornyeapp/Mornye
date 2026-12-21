import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/app.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/computer_scrollbar.dart';

Widget _app({ThemeData? theme, bool reduceMotion = false}) => MaterialApp(
  theme: theme ?? AppTheme.light(),
  home: MediaQuery(
    data: MediaQueryData(
      size: const Size(800, 600),
      disableAnimations: reduceMotion,
    ),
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

  testWidgets('a Material computer\'s thumb grows under the pointer, frame by '
      'frame, and while dragged, then rests thin again', (tester) async {
    await tester.pumpWidget(_app());
    expect(find.byType(ComputerScrollbar), findsOneWidget);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(400, 300));
    addTearDown(mouse.removePointer);
    // A wheel shows the thumb at rest.
    await _wheel(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final rest = _thumb(tester)!;
    expect(rest.width, 8);
    final restColor = _thumbColor(tester);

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

    // Away from it, it rests thin again before it fades.
    await mouse.moveTo(const Offset(400, 300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(_thumb(tester)!.width, 8);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('reduced motion grows the thumb at once', (tester) async {
    await tester.pumpWidget(_app(reduceMotion: true));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(400, 300));
    addTearDown(mouse.removePointer);
    await _wheel(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final rest = _thumb(tester)!;
    await mouse.moveTo(Offset(796, rest.center.dy));
    await tester.pump();
    expect(_thumb(tester)!.width, 12);
    await mouse.moveTo(const Offset(400, 300));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('Mornye on a computer and a tablet keep their scrollbars', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    await tester.pumpWidget(_app(theme: MornyeTheme.build(Brightness.light)));
    expect(find.byType(ComputerScrollbar), findsNothing);
    expect(find.byType(Scrollbar), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;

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
