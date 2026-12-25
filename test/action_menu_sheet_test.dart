import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_menu_button.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/song_action_sheet.dart';

import 'support/fixed_settings.dart';

const _phone = Size(411, 860);
const _tablet = Size(900, 1200);

void main() {
  tearDown(() => debugDesktopPlatformOverride = null);

  /// Pumps a More button that opens [groups]; `result` holds what the menu
  /// completed with once it has closed.
  Future<List<bool>> pumpMenu(
    WidgetTester tester, {
    required List<List<ContextMenuAction>> groups,
    List<ContextMenuAction> quickActions = const [],
    Size size = _phone,
    bool mornye = false,
    String? title,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final result = <bool>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingsProvider.overrideWith(FixedSettingsNotifier.new)],
        child: MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topRight,
              child: Builder(
                builder: (button) => TextButton(
                  onPressed: () async => result.add(
                    await showContextMenu(
                      button,
                      position: const Offset(380, 60),
                      quickActions: quickActions,
                      groups: groups,
                      title: title,
                      subtitle: title == null ? null : 'An Artist',
                    ),
                  ),
                  child: const Text('More'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    return result;
  }

  ContextMenuAction action(
    String label, {
    VoidCallback? onSelected,
    bool enabled = true,
    bool destructive = false,
    bool checked = false,
  }) => ContextMenuAction(
    icon: Icons.playlist_play,
    label: label,
    destructive: destructive,
    checked: checked,
    onSelected: enabled ? (onSelected ?? () {}) : null,
  );

  testWidgets('a Material phone opens a menu as a sheet of grouped rows', (
    tester,
  ) async {
    final ran = <String>[];
    final result = await pumpMenu(
      tester,
      groups: [
        [action('Sort Songs')],
        [
          action('Play next', onSelected: () => ran.add('next')),
          action('Add to queue'),
        ],
        const [],
      ],
    );
    // One sheet from the bottom edge, with a group for each kind of row.
    final sheet = find.byType(SongActionSheet);
    expect(sheet, findsOneWidget);
    expect(tester.getBottomLeft(sheet).dy, _phone.height);
    expect(tester.getSize(sheet).width, _phone.width);
    expect(find.byType(SettingsGroup), findsNWidgets(2));
    expect(find.byType(MenuItemButton), findsNothing);
    expect(result, isEmpty);

    await tester.tap(find.text('Play next'));
    await tester.pumpAndSettle();
    expect(find.byType(SongActionSheet), findsNothing);
    expect(ran, ['next']);
    expect(result, [true]);
  });

  testWidgets('closing the sheet runs nothing', (tester) async {
    final ran = <String>[];
    final result = await pumpMenu(
      tester,
      groups: [
        [action('Play next', onSelected: () => ran.add('next'))],
      ],
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SongActionSheet), findsNothing);
    expect(ran, isEmpty);
    expect(result, [false]);
  });

  testWidgets('the sheet dims a row that cannot run, marks the active choice '
      'and colours a destructive row', (tester) async {
    final result = await pumpMenu(
      tester,
      groups: [
        [
          action('Track number', checked: true),
          action('Title'),
          action('Check authenticity', enabled: false),
        ],
        [action('Delete', destructive: true)],
      ],
    );
    expect(find.byType(SettingsChoiceMark), findsOneWidget);
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('Track number'),
          matching: find.byType(SettingsItem),
        ),
        matching: find.byType(SettingsChoiceMark),
      ),
      findsOneWidget,
    );
    final error = AppTheme.dark().colorScheme.error;
    expect(tester.widget<Text>(find.text('Delete')).style?.color, error);

    // A tap on the dimmed row leaves the sheet open.
    await tester.tap(find.text('Check authenticity'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(SongActionSheet), findsOneWidget);
    expect(result, isEmpty);
  });

  testWidgets('quick actions lead the sheet as its first group', (
    tester,
  ) async {
    await pumpMenu(
      tester,
      quickActions: [action('Favorite')],
      groups: [
        [action('Play next')],
      ],
    );
    expect(find.byType(SettingsGroup), findsNWidgets(2));
    expect(
      tester.getTopLeft(find.text('Favorite')).dy,
      lessThan(tester.getTopLeft(find.text('Play next')).dy),
    );
  });

  testWidgets('a held item names itself over the sheet\'s rows', (
    tester,
  ) async {
    await pumpMenu(
      tester,
      title: 'An Album',
      groups: [
        [action('Play next')],
      ],
    );
    expect(
      tester.getTopLeft(find.text('An Album')).dy,
      lessThan(tester.getTopLeft(find.text('An Artist')).dy),
    );
    expect(
      tester.getTopLeft(find.text('An Artist')).dy,
      lessThan(tester.getTopLeft(find.text('Play next')).dy),
    );
  });

  testWidgets('a Material tablet shows a card at the button', (tester) async {
    await pumpMenu(
      tester,
      size: _tablet,
      title: 'An Album',
      groups: [
        [action('Play next')],
      ],
    );
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byKey(const ValueKey('song-menu')), findsOneWidget);
    expect(find.text('An Album'), findsOneWidget);
    expect(find.text('Play next'), findsOneWidget);
    // The card stands near the button, not at the bottom edge.
    expect(
      tester.getCenter(find.text('Play next')).dy,
      lessThan(_tablet.height / 2),
    );
  });

  testWidgets('a Material computer keeps the menu at the pointer', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    await pumpMenu(
      tester,
      groups: [
        [action('Play next')],
      ],
    );
    expect(find.byType(SongActionSheet), findsNothing);
    expect(find.text('Play next'), findsOneWidget);
  });

  testWidgets('a Mornye phone keeps its own menu', (tester) async {
    await pumpMenu(
      tester,
      mornye: true,
      groups: [
        [action('Play next')],
      ],
    );
    expect(find.byType(SongActionSheet), findsNothing);
    expect(find.byType(MornyeContextMenu), findsOneWidget);
  });

  /// Pumps [build]'s control at the top of a Material page of [size].
  Future<void> pumpControl(
    WidgetTester tester,
    Widget Function(BuildContext context) build, {
    Size size = _phone,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingsProvider.overrideWith(FixedSettingsNotifier.new)],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topRight,
              child: Builder(builder: build),
            ),
          ),
        ),
      ),
    );
  }

  const menuItems = [
    AppMenuItem(
      value: 'share',
      label: 'Share logs',
      leading: Icon(Icons.share),
    ),
    AppMenuItem(
      value: 'lock',
      label: 'Lock queue',
      leading: Icon(Icons.lock),
      selected: true,
    ),
  ];

  testWidgets('a menu button opens its rows as a sheet on a phone', (
    tester,
  ) async {
    final picked = <String>[];
    await pumpControl(
      tester,
      (_) => AppMenuButton<String>(
        icon: const Icon(Icons.more_vert),
        items: menuItems,
        onSelected: picked.add,
      ),
    );
    await tester.tap(find.byType(AppMenuButton<String>));
    await tester.pumpAndSettle();
    expect(find.byType(SongActionSheet), findsOneWidget);
    // A switch that is on keeps its check.
    expect(find.byType(SettingsChoiceMark), findsOneWidget);

    await tester.tap(find.text('Share logs'));
    await tester.pumpAndSettle();
    expect(find.byType(SongActionSheet), findsNothing);
    expect(picked, ['share']);
  });

  testWidgets('a menu button keeps its menu on a tablet', (tester) async {
    await pumpControl(
      tester,
      size: _tablet,
      (_) => AppMenuButton<String>(
        icon: const Icon(Icons.more_vert),
        items: menuItems,
        onSelected: (_) {},
      ),
    );
    await tester.tap(find.byType(AppMenuButton<String>));
    await tester.pumpAndSettle();
    expect(find.byType(SongActionSheet), findsNothing);
    expect(find.text('Share logs'), findsOneWidget);
  });

  testWidgets('a picker inside a field keeps its menu on a phone', (
    tester,
  ) async {
    await pumpControl(
      tester,
      (_) => AppMenuButton<String>(
        fieldPicker: true,
        icon: const Icon(Icons.search),
        items: menuItems,
        onSelected: (_) {},
      ),
    );
    await tester.tap(find.byType(AppMenuButton<String>));
    await tester.pumpAndSettle();
    expect(find.byType(SongActionSheet), findsNothing);
    expect(find.text('Share logs'), findsOneWidget);
  });

  testWidgets('a menu opened from code is a sheet on a phone too', (
    tester,
  ) async {
    final picked = <String?>[];
    await pumpControl(
      tester,
      (button) => TextButton(
        onPressed: () async => picked.add(
          await showAppMenuPopup<String>(context: button, items: menuItems),
        ),
        child: const Text('Options'),
      ),
    );
    await tester.tap(find.text('Options'));
    await tester.pumpAndSettle();
    expect(find.byType(SongActionSheet), findsOneWidget);

    await tester.tap(find.text('Lock queue'));
    await tester.pumpAndSettle();
    expect(picked, ['lock']);
  });

  testWidgets('one choice of several is asked with the choice sheet', (
    tester,
  ) async {
    final ran = <String>[];
    await pumpControl(
      tester,
      (button) => TextButton(
        onPressed: () => showHeaderMenu(
          button,
          choiceTitle: 'Sort Songs',
          groups: [
            [
              action('Album order', checked: true),
              action('Most played', onSelected: () => ran.add('played')),
            ],
          ],
        ),
        child: const Text('Sort'),
      ),
    );
    await tester.tap(find.text('Sort'));
    await tester.pumpAndSettle();
    expect(find.text('Sort Songs'), findsOneWidget);
    expect(find.byType(AppSheetOption), findsNWidgets(2));
    expect(find.byType(SongActionSheet), findsNothing);

    await tester.tap(find.text('Most played'));
    await tester.pumpAndSettle();
    expect(find.text('Sort Songs'), findsNothing);
    expect(ran, ['played']);
  });

  testWidgets('a row of an editor keeps its menu on a phone', (tester) async {
    await pumpControl(
      tester,
      (button) => TextButton(
        onPressed: () => showContextMenu(
          button,
          position: const Offset(380, 60),
          keepAnchored: true,
          groups: [
            [action('Insert below')],
          ],
        ),
        child: const Text('Line'),
      ),
    );
    await tester.tap(find.text('Line'));
    await tester.pumpAndSettle();
    expect(find.byType(SongActionSheet), findsNothing);
    expect(find.text('Insert below'), findsOneWidget);
  });
}
