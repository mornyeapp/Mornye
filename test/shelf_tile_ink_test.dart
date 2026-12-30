import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/shelf_tile_ink.dart';

Future<InkWell> _ink(WidgetTester tester, {required bool desktop}) async {
  debugDesktopPlatformOverride = desktop;
  addTearDown(() => debugDesktopPlatformOverride = null);
  await tester.pumpWidget(
    MaterialApp(
      theme: MornyeTheme.build(Brightness.dark),
      home: Scaffold(
        body: Center(
          child: ShelfTileInk(
            onTap: () {},
            onLongPress: () {},
            borderRadius: BorderRadius.circular(10),
            child: const SizedBox.square(dimension: 100),
          ),
        ),
      ),
    ),
  );
  return tester.widget<InkWell>(find.byType(InkWell));
}

void main() {
  testWidgets('a Mornye computer shows nothing under a hover or a hold', (
    tester,
  ) async {
    final ink = await _ink(tester, desktop: true);
    expect(ink.hoverColor, Colors.transparent);
    expect(ink.highlightColor, Colors.transparent);
    expect(ink.splashFactory, NoSplash.splashFactory);
    // A hold opens on release, as a tap; menus stay on a right click.
    expect(ink.onLongPress, isNull);
    expect(ink.onTap, isNotNull);
  });

  testWidgets('a phone dims the tile and keeps its long press', (tester) async {
    final ink = await _ink(tester, desktop: false);
    expect(ink.hoverColor, isNull);
    expect(ink.splashFactory, NoSplash.splashFactory);
    expect(ink.onLongPress, isNotNull);

    double shown() => tester
        .widget<FadeTransition>(
          find.descendant(
            of: find.byType(ShelfTileInk),
            matching: find.byType(FadeTransition),
          ),
        )
        .opacity
        .value;
    expect(shown(), 1);
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(ShelfTileInk)),
    );
    await tester.pump(const Duration(milliseconds: 110));
    expect(shown(), lessThan(0.6));
    await finger.up();
    await tester.pumpAndSettle();
    expect(shown(), 1);
  });

  testWidgets('a tile that leads nowhere does not stay dim', (tester) async {
    debugDesktopPlatformOverride = false;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await tester.pumpWidget(
      MaterialApp(
        theme: MornyeTheme.build(Brightness.dark),
        home: Scaffold(
          body: Center(
            child: ShelfTileInk(
              onTap: null,
              borderRadius: BorderRadius.circular(10),
              child: const SizedBox.square(dimension: 100),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(ShelfTileInk));
    await tester.pumpAndSettle();
    final fade = tester.widget<FadeTransition>(
      find.descendant(
        of: find.byType(ShelfTileInk),
        matching: find.byType(FadeTransition),
      ),
    );
    expect(fade.opacity.value, 1);
  });
}
