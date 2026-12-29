import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/compact_menu.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/song_action_sheet.dart';

import 'support/app_icon_finder.dart';

const _labels = [
  'Play',
  'Play Next',
  'Add to Queue',
  'Add to Playlist',
  'Go to Album',
  'Copy Song and Artist',
  'Show in Folder',
  'Share',
  'Show Details',
  'Sort by Title',
  'Delete Song',
];

/// A song menu as long as the app's: eleven rows in five groups.
List<List<ContextMenuAction>> _songMenu(List<String> log) {
  ContextMenuAction row(
    String label, {
    bool checked = false,
    bool destructive = false,
  }) => ContextMenuAction(
    icon: Icons.music_note,
    label: label,
    checked: checked,
    destructive: destructive,
    onSelected: () => log.add(label),
  );
  return [
    [row('Play'), row('Play Next'), row('Add to Queue')],
    [row('Add to Playlist')],
    [
      row('Go to Album'),
      row('Copy Song and Artist'),
      row('Show in Folder'),
      row('Share'),
    ],
    [row('Show Details'), row('Sort by Title', checked: true)],
    [row('Delete Song', destructive: true)],
  ];
}

Widget _app({
  required ValueChanged<Offset> onOpen,
  ThemeData? theme,
  bool reduceMotion = false,
}) => ProviderScope(
  child: MaterialApp(
    theme: theme ?? AppTheme.dark(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: child!,
    ),
    home: Scaffold(
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTapUp: (details) => onOpen(details.globalPosition),
        child: const SizedBox.expand(key: ValueKey('page')),
      ),
    ),
  ),
);

/// Shows a window of [size] on a computer, or on a touch screen when
/// [desktop] is false.
void _window(WidgetTester tester, Size size, {bool desktop = true}) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  debugDesktopPlatformOverride = desktop;
  addTearDown(() {
    tester.view.reset();
    debugDesktopPlatformOverride = null;
  });
}

Future<void> _open(
  WidgetTester tester,
  Offset at,
  List<String> log, {
  ThemeData? theme,
  bool reduceMotion = false,
  bool settle = true,
}) async {
  late BuildContext page;
  await tester.pumpWidget(
    _app(
      theme: theme,
      reduceMotion: reduceMotion,
      onOpen: (position) =>
          showContextMenu(page, position: position, groups: _songMenu(log)),
    ),
  );
  page = tester.element(find.byKey(const ValueKey('page')));
  final gesture = await tester.startGesture(
    at,
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryMouseButton,
  );
  await gesture.up();
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

M3EMenuTheme _menuTheme(WidgetTester tester) => tester
    .widget<M3EMenuPopup<int>>(find.byType(M3EMenuPopup<int>))
    .themeOverride!;

M3EMenuColors _colors(WidgetTester tester, M3EMenuTheme theme) => theme.colors(
  M3EColorScheme.fromColorScheme(
    Theme.of(tester.element(find.byType(Scaffold))).colorScheme,
  ),
);

double _opacityAbove(WidgetTester tester, String label) => tester
    .widgetList<Opacity>(
      find.ancestor(of: find.text(label), matching: find.byType(Opacity)),
    )
    .fold(1.0, (opacity, fade) => opacity * fade.opacity);

void main() {
  tearDown(() => MotionPace.speed = 1);

  group('a computer', () {
    testWidgets('raises the song menu with an edge, tonal check and rows '
        'that touch', (tester) async {
      _window(tester, const Size(1280, 800));
      await _open(tester, const Offset(200, 120), []);

      final theme = _menuTheme(tester);
      final scheme = Theme.of(
        tester.element(find.byType(Scaffold)),
      ).colorScheme;
      final colors = _colors(tester, theme);
      expect(colors.container, scheme.surfaceContainerHigh);
      expect(colors.selectedContainer, scheme.secondaryContainer);
      expect(colors.selectedContent, scheme.onSecondaryContainer);
      final shape = theme.containerShape as RoundedRectangleBorder;
      expect(shape.side.color, scheme.outlineVariant);
      expect(theme.entryHeight, materialPointerMenuRowHeight);
      expect(theme.itemGap, 0);

      // The checked row also carries its check at the end.
      expect(findAppIcon(Icons.check), findsOneWidget);
      expect(
        tester.getCenter(findAppIcon(Icons.check)).dx,
        greaterThan(tester.getRect(find.text('Sort by Title')).right),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows the whole song menu without scrolling', (tester) async {
      _window(tester, const Size(1280, 800));
      await _open(tester, const Offset(200, 120), []);

      expect(
        find.descendant(
          of: find.byType(M3EMenuPopup<int>),
          matching: find.byType(Scrollbar),
        ),
        findsNothing,
      );
      for (final label in _labels) {
        final rect = tester.getRect(find.text(label));
        expect(rect.bottom, lessThanOrEqualTo(800), reason: label);
      }
    });

    testWidgets('hangs the menu from its trailing corner near the right edge', (
      tester,
    ) async {
      _window(tester, const Size(1280, 800));
      const point = Offset(1260, 120);
      await _open(tester, point, []);

      final popup = tester.widget<M3EMenuPopup<int>>(
        find.byType(M3EMenuPopup<int>),
      );
      expect(popup.position, M3EMenuAnchorPosition.bottomEnd);
      expect(tester.getRect(find.text('Play')).right, lessThan(point.dx));
    });

    testWidgets('opens the menu above the pointer near the window\'s foot', (
      tester,
    ) async {
      _window(tester, const Size(1280, 800));
      const point = Offset(200, 760);
      await _open(tester, point, []);

      final popup = tester.widget<M3EMenuPopup<int>>(
        find.byType(M3EMenuPopup<int>),
      );
      expect(popup.position, M3EMenuAnchorPosition.topStart);
      expect(tester.getRect(find.text('Delete Song')).bottom, lessThan(760));
      expect(tester.getRect(find.text('Play')).top, greaterThan(0));
    });

    // 1000 x 700 and 1280 x 800 windows at an Interface size of 1.3.
    for (final window in const [Size(770, 540), Size(985, 615)]) {
      testWidgets('moves the whole menu up into a $window window', (
        tester,
      ) async {
        _window(tester, window);
        await _open(tester, Offset(200, window.height / 2), []);

        final list = find.descendant(
          of: find.byType(M3EMenuPopup<int>),
          matching: find.byType(Scrollable),
        );
        expect(tester.state<ScrollableState>(list).position.maxScrollExtent, 0);
        // Its foot rests on the window's edge, as the height was foreseen.
        final edge = _menuTheme(tester).screenEdgePadding;
        expect(tester.getRect(list).bottom, closeTo(window.height - edge, 0.5));
        for (final label in _labels) {
          final rect = tester.getRect(find.text(label));
          expect(rect.top, greaterThanOrEqualTo(0), reason: label);
          expect(rect.bottom, lessThanOrEqualTo(window.height), reason: label);
        }
      });
    }

    testWidgets('scrolls a menu taller than the window between its edges', (
      tester,
    ) async {
      // An 800 x 600 window at an Interface size of 1.3.
      const window = Size(615, 461);
      _window(tester, window);
      await _open(tester, const Offset(200, 300), []);

      final list = find.descendant(
        of: find.byType(M3EMenuPopup<int>),
        matching: find.byType(Scrollable),
      );
      final edge = _menuTheme(tester).screenEdgePadding;
      final rect = tester.getRect(list);
      expect(rect.top, closeTo(edge, 0.5));
      expect(rect.bottom, lessThanOrEqualTo(window.height - edge + 0.5));
      expect(
        tester.state<ScrollableState>(list).position.maxScrollExtent,
        greaterThan(0),
      );
    });

    testWidgets('grows the menu evenly from the pointer, at the set pace, '
        'and rests', (tester) async {
      _window(tester, const Size(1280, 800));
      const point = Offset(300, 200);
      await _open(tester, point, []);
      final settled = tester.getRect(find.text('Delete Song'));
      // How long the opening takes at the normal pace.
      final rest = AppMotion.spatialFast(
        tester.element(find.text('Play')),
        const AppMotionSpec(Duration.zero, Curves.linear),
      ).duration;

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      MotionPace.speed = 0.5;
      final gesture = await tester.startGesture(
        point,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      final growing = tester.getRect(find.text('Delete Song'));
      // Text keeps its shape: width and height shrink by the same share.
      expect(
        growing.width / growing.height,
        closeTo(settled.width / settled.height, 0.02),
      );
      expect(growing.height, lessThan(settled.height));
      // It grows out of the pointer, so the row starts closer to it.
      expect(growing.top - point.dy, lessThan(settled.top - point.dy));
      expect(_opacityAbove(tester, 'Delete Song'), lessThan(1));

      // At half speed the menu is still on its way when it would have rested.
      await tester.pump(rest);
      expect(
        tester.getRect(find.text('Delete Song')).height,
        isNot(closeTo(settled.height, 0.01)),
      );

      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('Delete Song')), settled);
      expect(_opacityAbove(tester, 'Delete Song'), 1);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('fades the menu out and lets the page take clicks at once', (
      tester,
    ) async {
      _window(tester, const Size(1280, 800));
      final log = <String>[];
      await _open(tester, const Offset(300, 200), log);

      await tester.tap(find.text('Play Next'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      // The action runs while the menu fades; the fade passes clicks on.
      expect(log, ['Play Next']);
      expect(find.byType(M3EMenuPopup<int>), findsOneWidget);
      expect(_opacityAbove(tester, 'Play'), inExclusiveRange(0, 1));
      expect(
        tester
            .widget<IgnorePointer>(
              find
                  .ancestor(
                    of: find.byType(WideMenuTransition),
                    matching: find.byType(IgnorePointer),
                  )
                  .first,
            )
            .ignoring,
        isTrue,
      );

      await tester.pumpAndSettle();
      expect(find.byType(M3EMenuPopup<int>), findsNothing);
    });

    testWidgets('a menu closed while it opens fades from what shows', (
      tester,
    ) async {
      _window(tester, const Size(1280, 800));
      await _open(tester, const Offset(300, 200), []);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(
        const Offset(300, 200),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 70));
      final shown = _opacityAbove(tester, 'Play');
      expect(shown, inExclusiveRange(0.3, 1));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(_opacityAbove(tester, 'Play'), closeTo(shown, 0.001));
      await tester.pumpAndSettle();
      expect(find.byType(M3EMenuPopup<int>), findsNothing);
    });

    testWidgets('keeps the arrow keys, Enter and Escape', (tester) async {
      _window(tester, const Size(1280, 800));
      final log = <String>[];
      await _open(tester, const Offset(300, 200), log);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(log, ['Play Next']);

      await _open(tester, const Offset(300, 200), log);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(M3EMenuPopup<int>), findsNothing);
      expect(log, ['Play Next']);
    });

    testWidgets('reduced motion wears the same skin on the instant menu', (
      tester,
    ) async {
      // A computer's theme shrink-wraps tap targets, as the real platform does.
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      _window(tester, const Size(1280, 800));
      await _open(tester, const Offset(300, 200), [], reduceMotion: true);

      final scheme = Theme.of(
        tester.element(find.byType(Scaffold)),
      ).colorScheme;
      final checked = tester
          .widgetList<Material>(
            find.ancestor(
              of: find.text('Sort by Title'),
              matching: find.byType(Material),
            ),
          )
          .first;
      expect(checked.color, scheme.secondaryContainer);
      final panel = tester
          .widgetList<Material>(
            find.ancestor(
              of: find.text('Play'),
              matching: find.byType(Material),
            ),
          )
          .firstWhere((m) => m.color == scheme.surfaceContainerHigh);
      expect(
        (panel.shape! as RoundedRectangleBorder).side.color,
        scheme.outlineVariant,
      );
      expect(
        tester
            .getSize(
              find
                  .ancestor(
                    of: find.text('Play'),
                    matching: find.byType(MenuItemButton),
                  )
                  .first,
            )
            .height,
        materialPointerMenuRowHeight,
      );
      debugDefaultTargetPlatformOverride = null;
    });
  });

  testWidgets('a tablet keeps touch rows in the same skin', (tester) async {
    _window(tester, const Size(1280, 800), desktop: false);
    await _open(tester, const Offset(200, 120), []);

    final theme = _menuTheme(tester);
    final scheme = Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
    expect(_colors(tester, theme).selectedContainer, scheme.secondaryContainer);
    expect(theme.entryHeight, M3EMenuTheme.defaults.entryHeight);
    expect(theme.itemGap, M3EMenuTheme.defaults.itemGap);
    expect(find.byType(WideMenuTransition), findsOneWidget);
  });

  testWidgets('a phone opens the rows as a sheet, not a menu', (tester) async {
    _window(tester, const Size(400, 800), desktop: false);
    await _open(tester, const Offset(40, 120), []);

    expect(find.byType(WideMenuTransition), findsNothing);
    expect(find.byType(M3EMenuPopup<int>), findsNothing);
    expect(find.byType(SongActionSheet), findsOneWidget);
  });

  testWidgets('Mornye on a computer keeps its compact menu', (tester) async {
    _window(tester, const Size(1280, 800));
    await _open(
      tester,
      const Offset(300, 200),
      [],
      theme: MornyeTheme.build(Brightness.dark),
    );

    expect(find.byType(CompactMenu), findsOneWidget);
    expect(find.byType(M3EMenuPopup<int>), findsNothing);
    expect(find.byType(WideMenuTransition), findsNothing);
    expect(isDesktopPlatform, isTrue);
  });
}
