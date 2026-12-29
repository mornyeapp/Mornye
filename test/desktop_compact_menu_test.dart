import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_menu_button.dart';
import 'package:mornye/widgets/desktop/compact_menu.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';

void main() {
  setUp(() => debugDesktopPlatformOverride = true);
  tearDown(() => debugDesktopPlatformOverride = null);

  final menu = find.byType(CompactMenu);

  /// Opens a menu at [position] with a quick action, a group with a
  /// disabled row and a destructive group.
  Future<List<String>> openMenu(
    WidgetTester tester, {
    Offset position = const Offset(100, 100),
    String playLabel = 'Play',
    List<bool>? results,
    VoidCallback? onPlay,
  }) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final chosen = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: MornyeTheme.build(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final picked = await showContextMenu(
                  context,
                  position: position,
                  quickActions: [
                    ContextMenuAction(
                      icon: Icons.download,
                      label: 'Download',
                      onSelected: () => chosen.add('Download'),
                    ),
                  ],
                  groups: [
                    [
                      ContextMenuAction(
                        icon: Icons.play_arrow,
                        label: playLabel,
                        onSelected: () {
                          chosen.add('Play');
                          onPlay?.call();
                        },
                      ),
                      const ContextMenuAction(
                        icon: Icons.shuffle,
                        label: 'Shuffle',
                        onSelected: null,
                      ),
                      ContextMenuAction(
                        icon: Icons.favorite,
                        label: 'Favorite',
                        checked: true,
                        onSelected: () => chosen.add('Favorite'),
                      ),
                    ],
                    [
                      ContextMenuAction(
                        icon: Icons.delete,
                        label: 'Remove',
                        destructive: true,
                        onSelected: () => chosen.add('Remove'),
                      ),
                    ],
                  ],
                );
                results?.add(picked);
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    // One frame: the menu must be complete without settling.
    await tester.pump();
    return chosen;
  }

  Rect rowOf(WidgetTester tester, String label) => tester.getRect(
    find
        .ancestor(of: find.text(label), matching: find.byType(GestureDetector))
        .first,
  );

  Color? colorOf(WidgetTester tester, String label) =>
      tester.widget<Text>(find.text(label)).style?.color;

  bool highlighted(WidgetTester tester, String label) =>
      colorOf(tester, label) == Colors.white;

  testWidgets('opens fully drawn on its first frame, corner at the pointer', (
    tester,
  ) async {
    await openMenu(tester);
    expect(menu, findsOneWidget);
    final panel = tester.getRect(menu);
    expect(panel.topLeft, const Offset(100, 100));
    expect(panel.width, compactMenuMinWidth);
    expect(rowOf(tester, 'Download').top, panel.top + 5);
    expect(rowOf(tester, 'Remove').bottom, panel.bottom - 5);
    for (final label in ['Download', 'Play', 'Shuffle', 'Remove']) {
      expect(rowOf(tester, label).height, compactMenuRowHeight);
    }
  });

  testWidgets('rows place the icon and text at the measured insets', (
    tester,
  ) async {
    await openMenu(tester);
    final panel = tester.getRect(menu);
    final text = tester.getRect(find.text('Play'));
    expect(text.left - panel.left, 39.5);
    final icon = tester.getRect(
      find.descendant(
        of: find.ancestor(of: find.text('Play'), matching: find.byType(Row)),
        matching: find.byType(Icon),
      ),
    );
    expect(icon.left - panel.left, 16.5);
    final style = tester.widget<Text>(find.text('Play')).style!;
    expect(style.fontSize, 13);
    expect(style.fontWeight, FontWeight.w400);
    final family = MornyeTheme.build(
      Brightness.dark,
    ).textTheme.bodyLarge?.fontFamily;
    expect(style.fontFamily, family);
    // Destructive rows keep the normal text color; disabled rows fade.
    expect(colorOf(tester, 'Remove'), colorOf(tester, 'Play'));
    expect(colorOf(tester, 'Shuffle'), Colors.white.withValues(alpha: 0.25));
  });

  testWidgets('only playing and sharing rows keep a symbol, the rest start '
      'at the edge', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: MornyeTheme.build(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showContextMenu(
                context,
                position: const Offset(100, 100),
                groups: [
                  [
                    ContextMenuAction(
                      icon: Icons.play_arrow,
                      label: 'Play',
                      onSelected: () {},
                    ),
                    ContextMenuAction(
                      icon: Icons.download,
                      label: 'Download',
                      onSelected: () {},
                    ),
                  ],
                  [
                    ContextMenuAction(
                      icon: Icons.ios_share,
                      label: 'Share',
                      onSelected: () {},
                    ),
                  ],
                ],
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    final panel = tester.getRect(menu);
    Finder iconsOf(String label) => find.descendant(
      of: find.ancestor(of: find.text(label), matching: find.byType(Row)),
      matching: find.byType(Icon),
    );
    // As in the reference app's song menu: Play and Share keep their
    // symbols, Download is text from the icon's edge.
    expect(iconsOf('Play'), findsOneWidget);
    expect(iconsOf('Share'), findsOneWidget);
    expect(iconsOf('Download'), findsNothing);
    expect(tester.getRect(find.text('Play')).left - panel.left, 39.5);
    expect(tester.getRect(find.text('Download')).left - panel.left, 16.5);
  });

  testWidgets('quick actions are the first group, set apart by a separator', (
    tester,
  ) async {
    await openMenu(tester);
    final download = rowOf(tester, 'Download');
    final play = rowOf(tester, 'Play');
    expect(download.bottom, lessThanOrEqualTo(play.top));
    expect(play.top - download.bottom, compactMenuSeparatorHeight);
    expect(
      rowOf(tester, 'Remove').top - rowOf(tester, 'Favorite').bottom,
      compactMenuSeparatorHeight,
    );
  });

  testWidgets('a checked action shows a checkmark in its icon slot', (
    tester,
  ) async {
    await openMenu(tester);
    final icons = tester.widgetList<Icon>(
      find.descendant(
        of: find.ancestor(
          of: find.text('Favorite'),
          matching: find.byType(Row),
        ),
        matching: find.byType(Icon),
      ),
    );
    expect(icons.map((icon) => icon.icon), [CupertinoIcons.checkmark]);
  });

  testWidgets('a menu of checkable rows with no symbols keeps a narrow '
      'check column', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: MornyeTheme.build(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showContextMenu(
                context,
                position: const Offset(100, 100),
                groups: [
                  [
                    ContextMenuAction(
                      icon: Icons.view_column_outlined,
                      label: 'Album',
                      checked: true,
                      onSelected: () {},
                    ),
                    ContextMenuAction(
                      icon: Icons.view_column_outlined,
                      label: 'Artist',
                      onSelected: () {},
                    ),
                  ],
                  [
                    ContextMenuAction(
                      icon: Icons.tune,
                      label: 'Options',
                      onSelected: () {},
                    ),
                  ],
                ],
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();

    // The check's 14 pt slot at 10 pt puts its ink at 11.5 pt; every row's
    // text and the separator start at 28.5 pt, as measured.
    final panel = tester.getRect(menu);
    expect(tester.getRect(find.byIcon(CupertinoIcons.checkmark)).left, 110);
    for (final label in ['Album', 'Artist', 'Options']) {
      expect(tester.getRect(find.text(label)).left - panel.left, 28.5);
    }
    final separator = find.descendant(
      of: menu,
      matching: find.byWidgetPredicate(
        (widget) => widget is SizedBox && widget.height == 0.5,
      ),
    );
    expect(tester.getRect(separator).left - panel.left, 28.5);
    expect(compactMenuCheckedTextStart, 28.5);
  });

  double menuOpacity(WidgetTester tester) => tester
      .widget<FadeTransition>(
        find.ancestor(of: menu, matching: find.byType(FadeTransition)).first,
      )
      .opacity
      .value;

  testWidgets('Escape fades the menu out as measured', (tester) async {
    final results = <bool>[];
    final chosen = await openMenu(tester, results: results);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump();
    expect(results, [false]);
    expect(chosen, isEmpty);
    // The reference's menu keeps 0.85, 0.53 and 0.20 of itself one, three
    // and six frames in, and is gone after 190 ms.
    await tester.pump(const Duration(milliseconds: 17));
    expect(menuOpacity(tester), closeTo(0.84, 0.03));
    await tester.pump(const Duration(milliseconds: 33));
    expect(menuOpacity(tester), closeTo(0.54, 0.04));
    await tester.pump(const Duration(milliseconds: 50));
    expect(menuOpacity(tester), closeTo(0.22, 0.04));
    // It no longer takes the pointer while it fades.
    expect(
      find
          .ancestor(of: menu, matching: find.byType(IgnorePointer))
          .evaluate()
          .any((element) => (element.widget as IgnorePointer).ignoring),
      isTrue,
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(menu, findsNothing);
  });

  testWidgets('a click outside fades the menu out', (tester) async {
    final results = <bool>[];
    await openMenu(tester, results: results);
    await tester.tapAt(const Offset(700, 500));
    await tester.pump();
    await tester.pump();
    expect(results, [false]);
    await tester.pump(const Duration(milliseconds: 200));
    expect(menu, findsNothing);
  });

  testWidgets('the highlight follows the pointer and the arrow keys', (
    tester,
  ) async {
    await openMenu(tester);
    expect(highlighted(tester, 'Download'), isFalse);
    expect(highlighted(tester, 'Play'), isFalse);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(700, 500));
    await mouse.moveTo(tester.getCenter(find.text('Play')));
    await tester.pump();
    expect(highlighted(tester, 'Play'), isTrue);
    final accent = MornyeTheme.build(Brightness.dark).colorScheme.primary;
    final fill = find.descendant(
      of: menu,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).color == accent,
      ),
    );
    expect(fill, findsOneWidget);
    final highlight = tester.getRect(fill);
    final panel = tester.getRect(menu);
    expect(highlight.left - panel.left, 5);
    expect(panel.right - highlight.right, 5);
    expect(highlight.height, 22);

    // A disabled row takes no highlight.
    await mouse.moveTo(tester.getCenter(find.text('Shuffle')));
    await tester.pump();
    expect(highlighted(tester, 'Shuffle'), isFalse);
    expect(highlighted(tester, 'Play'), isFalse);

    await mouse.moveTo(tester.getCenter(find.text('Play')));
    await tester.pump();
    // Down skips the disabled row.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(highlighted(tester, 'Favorite'), isTrue);
    expect(highlighted(tester, 'Play'), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(highlighted(tester, 'Play'), isTrue);

    await mouse.moveTo(const Offset(700, 500));
    await tester.pump();
    expect(highlighted(tester, 'Play'), isFalse);
  });

  testWidgets('Enter chooses the row the arrow keys reached', (tester) async {
    final chosen = await openMenu(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(highlighted(tester, 'Play'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(highlighted(tester, 'Play'), isFalse);
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump();
    expect(chosen, ['Play']);
    await tester.pump(const Duration(milliseconds: 200));
    expect(menu, findsNothing);
  });

  testWidgets('moving the highlight rebuilds only the affected rows', (
    tester,
  ) async {
    await openMenu(tester);
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(700, 500));
    final labels = find.descendant(of: menu, matching: find.byType(Text));
    final rows = labels.evaluate().toSet();
    expect(rows, hasLength(5));
    final rebuilt = <String>[];
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (rows.contains(element)) {
        rebuilt.add((element.widget as Text).data!);
      }
    };
    try {
      await mouse.moveTo(tester.getCenter(find.text('Play')));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(highlighted(tester, 'Favorite'), isTrue);
      await mouse.moveTo(const Offset(700, 500));
      await tester.pump();
      expect(highlighted(tester, 'Favorite'), isFalse);
    } finally {
      debugOnRebuildDirtyWidget = previous;
    }
    expect(rebuilt, unorderedEquals(['Play', 'Play', 'Favorite', 'Favorite']));
  });

  testWidgets('a chosen row blinks, then the menu fades as its action runs', (
    tester,
  ) async {
    final results = <bool>[];
    final chosen = await openMenu(tester, results: results);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(find.text('Play')));
    await tester.pump();
    expect(highlighted(tester, 'Play'), isTrue);
    await mouse.down(tester.getCenter(find.text('Play')));
    await mouse.up();
    await tester.pump();
    // The reference's row goes dark for four frames and lights for three.
    expect(highlighted(tester, 'Play'), isFalse);
    await mouse.moveTo(tester.getCenter(find.text('Favorite')));
    await tester.pump(const Duration(milliseconds: 60));
    expect(highlighted(tester, 'Favorite'), isFalse);
    await tester.pump(const Duration(milliseconds: 10));
    expect(highlighted(tester, 'Play'), isTrue);
    expect(chosen, isEmpty);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(chosen, ['Play']);
    expect(results, [true]);
    // Then it fades as a dismissed menu does.
    await tester.pump(const Duration(milliseconds: 50));
    expect(menuOpacity(tester), closeTo(0.54, 0.06));
    await tester.pump(const Duration(milliseconds: 150));
    expect(menu, findsNothing);
  });

  testWidgets('Escape during the blink keeps the action from running', (
    tester,
  ) async {
    final results = <bool>[];
    final chosen = await openMenu(tester, results: results);
    await tester.tap(find.text('Play'));
    await tester.pump(const Duration(milliseconds: 20));
    await tester.tapAt(const Offset(700, 500));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(chosen, isEmpty);
    expect(results, [false]);
    expect(menu, findsNothing);
  });

  testWidgets('a disabled row does not close the menu', (tester) async {
    final chosen = await openMenu(tester);
    await tester.tap(find.text('Shuffle'));
    await tester.pump();
    expect(menu, findsOneWidget);
    expect(chosen, isEmpty);
  });

  testWidgets('the menu widens to its longest label up to its cap', (
    tester,
  ) async {
    await openMenu(tester, playLabel: 'Play this album from the first song');
    final width = tester.getSize(menu).width;
    expect(width, greaterThan(compactMenuMinWidth));
    expect(width, lessThanOrEqualTo(compactMenuMaxWidth));
    final text = tester.getRect(
      find.text('Play this album from the first song'),
    );
    expect(tester.getRect(menu).right - text.right, greaterThanOrEqualTo(16));

    await tester.tapAt(const Offset(700, 500));
    await tester.pump();
    // Let the dismissed menu fade out.
    await tester.pump(const Duration(milliseconds: 200));
    await openMenu(tester, playLabel: 'Play ${'and keep playing ' * 8}');
    expect(tester.getSize(menu).width, compactMenuMaxWidth);
  });

  testWidgets('near the window edges the menu flips to stay inside', (
    tester,
  ) async {
    await openMenu(tester, position: const Offset(780, 590));
    final panel = tester.getRect(menu);
    expect(panel.right, 780);
    expect(panel.bottom, 590);
    expect(panel.left, greaterThanOrEqualTo(4));
    expect(panel.top, greaterThanOrEqualTo(4));
  });

  testWidgets('a More button opens the compact menu under itself', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final picked = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: MornyeTheme.build(Brightness.light),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: const EdgeInsets.all(40),
              child: AppMenuButton<String>(
                icon: const Icon(Icons.more_horiz),
                items: const [
                  AppMenuItem(value: 'a', label: 'Sort by title'),
                  AppMenuItem(value: 'b', label: 'Sort by artist'),
                ],
                onSelected: picked.add,
              ),
            ),
          ),
        ),
      ),
    );
    final button = tester.getRect(find.byType(AppMenuButton<String>));
    await tester.tap(find.byType(AppMenuButton<String>));
    await tester.pump();
    final panel = tester.getRect(menu);
    expect(panel.left, button.left);
    expect(panel.top, greaterThanOrEqualTo(button.bottom));
    expect(panel.top - button.bottom, lessThanOrEqualTo(4));
    expect(
      colorOf(tester, 'Sort by title'),
      Colors.black.withValues(alpha: 0.85),
    );
    await tester.tap(find.text('Sort by artist'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump();
    expect(picked, ['b']);
    await tester.pump(const Duration(milliseconds: 200));
    expect(menu, findsNothing);
  });

  Future<List<String>> pumpSortButton(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final picked = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: MornyeTheme.build(Brightness.dark),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: const EdgeInsets.all(40),
              child: AppMenuButton<String>(
                icon: const Icon(Icons.more_horiz),
                items: const [
                  AppMenuItem(value: 'a', label: 'Sort by title'),
                  AppMenuItem(value: 'b', label: 'Sort by artist'),
                ],
                onSelected: picked.add,
              ),
            ),
          ),
        ),
      ),
    );
    return picked;
  }

  testWidgets('a press opens the menu and chooses the row it ends on', (
    tester,
  ) async {
    final picked = await pumpSortButton(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(
      location: tester.getCenter(find.byType(AppMenuButton<String>)),
    );
    await mouse.down(tester.getCenter(find.byType(AppMenuButton<String>)));
    await tester.pump();
    expect(menu, findsOneWidget);
    await mouse.moveTo(tester.getCenter(find.text('Sort by artist')));
    await tester.pump();
    expect(highlighted(tester, 'Sort by artist'), isTrue);
    await mouse.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump();
    expect(picked, ['b']);
    await tester.pump(const Duration(milliseconds: 200));
    expect(menu, findsNothing);
  });

  testWidgets('a click leaves the menu open; a held press closes it', (
    tester,
  ) async {
    final picked = await pumpSortButton(tester);
    final button = tester.getCenter(find.byType(AppMenuButton<String>));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: button);
    await mouse.down(button);
    await tester.pump(const Duration(milliseconds: 100));
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 300));
    // One menu, still open: the click that ends the press opens no other.
    expect(menu, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(menu, findsNothing);

    await mouse.down(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(menu, findsOneWidget);
    await mouse.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(menu, findsNothing);
    expect(picked, isEmpty);
  });

  Future<List<int>> pumpRightClickTarget(
    WidgetTester tester, {
    int rows = 1,
  }) async {
    final picked = <int>[];
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: MornyeTheme.build(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => DesktopContextMenuRegion(
              onContextMenu: (position) => showContextMenu(
                context,
                position: position,
                groups: [
                  [
                    for (var i = 0; i < rows; i++)
                      ContextMenuAction(
                        icon: Icons.play_arrow,
                        label: 'Action $i',
                        onSelected: () => picked.add(i),
                      ),
                  ],
                ],
              ),
              child: const ColoredBox(
                color: Colors.transparent,
                child: SizedBox.expand(),
              ),
            ),
          ),
        ),
      ),
    );
    return picked;
  }

  for (final movement in [0.0, 5.0]) {
    testWidgets(
      'right click keeps a tall menu open with $movement px of movement',
      (tester) async {
        final picked = await pumpRightClickTarget(tester, rows: 20);
        // The menu has to shift up to fit, putting its second row under the mouse.
        const point = Offset(200, 147);
        final mouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryButton,
        );
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: point);
        await mouse.down(point);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 40));
        expect(rowOf(tester, 'Action 1').contains(point), isTrue);
        expect(highlighted(tester, 'Action 1'), isTrue);
        if (movement > 0) await mouse.moveBy(Offset(movement, 0));
        await mouse.up();
        await tester.pumpAndSettle();
        expect(picked, isEmpty);
        expect(menu, findsOneWidget);

        await tester.tap(find.text('Action 2'), kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        expect(picked, [2]);
        expect(menu, findsNothing);
      },
      variant: TargetPlatformVariant.desktop(),
    );
  }

  testWidgets('a right drag still chooses the row it ends on', (tester) async {
    final picked = await pumpRightClickTarget(tester, rows: 20);
    final mouse = await tester.startGesture(
      const Offset(200, 147),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    addTearDown(mouse.removePointer);
    await tester.pump();
    await mouse.moveTo(tester.getCenter(find.text('Action 4')));
    await tester.pump();
    await mouse.up();
    await tester.pumpAndSettle();
    expect(picked, [4]);
    expect(menu, findsNothing);
  }, variant: TargetPlatformVariant.desktop());

  testWidgets('a right press opens the menu; held, its release closes it', (
    tester,
  ) async {
    final picked = await pumpRightClickTarget(tester);
    final press = await tester.startGesture(
      const Offset(200, 200),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await tester.pump();
    expect(menu, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    await press.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(menu, findsNothing);
    expect(picked, isEmpty);
  });

  testWidgets('the arrow keys scroll a menu taller than the window', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: MornyeTheme.build(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showContextMenu(
                context,
                position: const Offset(100, 20),
                groups: [
                  [
                    for (var i = 0; i < 20; i++)
                      ContextMenuAction(
                        icon: Icons.album,
                        label: 'Row $i',
                        onSelected: () {},
                      ),
                  ],
                ],
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    // The pointer rests on the menu, where the rows pass under it.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(find.text('Row 0')));
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    expect(highlighted(tester, 'Row 12'), isTrue);
    final panel = tester.getRect(menu);
    expect(rowOf(tester, 'Row 12').bottom, lessThanOrEqualTo(panel.bottom));
    for (var i = 0; i < 12; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
    }
    expect(highlighted(tester, 'Row 0'), isTrue);
    expect(rowOf(tester, 'Row 0').top, greaterThanOrEqualTo(panel.top));
  });

  testWidgets('Escape fades the menu out with its highlight', (tester) async {
    await openMenu(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(find.text('Play')));
    await tester.pump();
    expect(highlighted(tester, 'Play'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(highlighted(tester, 'Play'), isTrue);
  });
}
