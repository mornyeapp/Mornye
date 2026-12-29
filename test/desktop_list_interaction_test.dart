import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RendererBinding;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/controllers/selection_mode_mixin.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/music_player_provider.dart'
    show MediaPlaybackUi;
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/hover_play_button.dart';
import 'package:mornye/widgets/desktop/library_drop_target.dart';
import 'package:mornye/widgets/desktop/selection_bar_room.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';
import 'package:mornye/widgets/track_card.dart';

import 'support/counting_list.dart';
import 'support/tooltip_finder.dart';

Widget _app(Widget child, {bool mornye = false}) => ProviderScope(
  child: MaterialApp(
    theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  ),
);

Future<void> _rightClick(WidgetTester tester, Finder finder) async {
  final gesture = await tester.startGesture(
    tester.getCenter(finder),
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryMouseButton,
  );
  await gesture.up();
  await tester.pumpAndSettle();
}

Future<void> _click(WidgetTester tester, Finder finder) async {
  final gesture = await tester.startGesture(
    tester.getCenter(finder),
    kind: PointerDeviceKind.mouse,
  );
  await gesture.up();
  await tester.pump();
}

/// A song table over [SelectionModeMixin], the way the detail screens use it.
class _TableHost extends StatefulWidget {
  const _TableHost({
    super.key,
    required this.rows,
    this.onActivate,
    this.onDelete,
    this.pinnedBar = false,
    this.toolsAbove = false,
    this.selectionBar = false,
    this.barHeight,
    this.buttons = false,
    this.onBefore,
  });

  final List<TrackTableRow> rows;
  final ValueChanged<String>? onActivate;
  final ValueChanged<Set<String>>? onDelete;

  /// A 64 dp bar pinned over the page before the table, as a page header.
  final bool pinnedBar;

  /// A 200 dp row of tools above the table that scrolls away with it.
  final bool toolsAbove;

  /// A selection bar floats over the page while rows are selected, and the
  /// list ends with room for it, as in the Library.
  final bool selectionBar;

  /// The selection bar's height, 140 when null.
  final ValueListenable<double>? barHeight;

  /// A button before the table and one after it.
  final bool buttons;

  /// What the button before the table does.
  final VoidCallback? onBefore;

  @override
  State<_TableHost> createState() => _TableHostState();
}

class _TableHostState extends State<_TableHost>
    with SelectionModeMixin<_TableHost> {
  final _bar = SelectionOverlayController();

  @override
  void dispose() {
    _bar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.selectionBar) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (!isSelectionMode) {
          _bar.hide(animate: false);
          return;
        }
        // Clicks pass through it, as through the real bar where it draws
        // nothing.
        _bar.show(
          context,
          (_) => IgnorePointer(
            child: ColoredBox(
              key: const Key('selection-bar'),
              color: Colors.blueGrey,
              child: ValueListenableBuilder(
                valueListenable:
                    widget.barHeight ?? const AlwaysStoppedAnimation(140.0),
                builder: (_, height, _) =>
                    SizedBox(height: height, width: double.infinity),
              ),
            ),
          ),
        );
      });
    }
    return DesktopListScope(
      onSelectAll: () => selectAll(widget.rows.map((row) => row.id)),
      onClearSelection: isSelectionMode ? exitSelectionMode : null,
      onDelete: widget.onDelete == null
          ? null
          : () => widget.onDelete!({...selectedIds}),
      onActivate: () => widget.onActivate?.call(selectionAnchorId ?? ''),
      child: CustomScrollView(
        slivers: [
          if (widget.pinnedBar)
            const SliverAppBar(
              pinned: true,
              toolbarHeight: 64,
              title: Text('Page'),
            ),
          if (widget.toolsAbove)
            const SliverToBoxAdapter(
              child: SizedBox(height: 200, child: Text('Tools')),
            ),
          if (widget.buttons) _button('Before', widget.onBefore),
          SliverTrackTable(
            rows: widget.rows,
            columns: const [
              TrackTableColumn.number,
              TrackTableColumn.title,
              TrackTableColumn.artist,
              TrackTableColumn.duration,
            ],
            selectedIds: selectedIds,
            onSelect: applyDesktopClick,
            onActivate: (id) => widget.onActivate?.call(id),
          ),
          if (widget.buttons) _button('After'),
          if (widget.selectionBar)
            SliverToBoxAdapter(
              child: SelectionBarRoom(
                selecting: isSelectionMode,
                base: isSelectionMode ? 100 : 16,
                builder: (_, room) => SizedBox(height: room),
              ),
            ),
        ],
      ),
    );
  }

  Widget _button(String label, [VoidCallback? onPressed]) => SliverToBoxAdapter(
    child: Align(
      alignment: Alignment.centerLeft,
      child: TextButton(onPressed: onPressed ?? () {}, child: Text(label)),
    ),
  );
}

const _rows = [
  TrackTableRow(
    id: 'b',
    number: 1,
    title: 'Bravo',
    artist: 'Zed',
    duration: Duration(minutes: 3),
  ),
  TrackTableRow(
    id: 'a',
    number: 2,
    title: 'Alpha',
    artist: 'Mike',
    duration: Duration(minutes: 5),
  ),
  TrackTableRow(
    id: 'c',
    number: 3,
    title: 'Charlie',
    artist: 'Ann',
    duration: Duration(minutes: 1),
  ),
];

List<String> _shownTitles(WidgetTester tester) {
  final titles = ['Alpha', 'Bravo', 'Charlie'];
  final positions = {
    for (final title in titles) title: tester.getTopLeft(find.text(title)).dy,
  };
  return titles..sort((a, b) => positions[a]!.compareTo(positions[b]!));
}

void main() {
  setUp(() {
    debugDesktopPlatformOverride = true;
    DesktopDoubleClick.reset();
  });

  tearDown(() {
    debugDesktopPlatformOverride = null;
    DesktopDoubleClick.reset();
  });

  List<List<ContextMenuAction>> menu(List<String> log) => [
    [
      ContextMenuAction(
        icon: Icons.play_arrow,
        label: 'Play',
        onSelected: () => log.add('play'),
      ),
    ],
    [
      ContextMenuAction(
        icon: Icons.delete_outline,
        label: 'Delete',
        destructive: true,
        onSelected: () => log.add('delete'),
      ),
    ],
  ];

  Widget card(List<String> log) => Builder(
    builder: (context) => TrackCard(
      leading: const SizedBox(width: 40),
      title: 'Song',
      onTap: () => log.add('tap'),
      onLongPress: () => log.add('long-press'),
      onContextMenu: (position) =>
          showContextMenu(context, position: position, groups: menu(log)),
    ),
  );

  group('context menus', () {
    testWidgets('Material right-click opens the long-press actions', (
      tester,
    ) async {
      final log = <String>[];
      await tester.pumpWidget(_app(card(log)));

      await _rightClick(tester, find.text('Song'));
      final menu = find.byType(M3EMenuPopup<int>);
      expect(menu, findsOneWidget);
      expect(find.text('Play'), findsOneWidget);
      // The rows grow from the pointer, Play first.
      final point = tester.getCenter(find.text('Song'));
      final play = tester.getRect(find.text('Play'));
      expect(play.top, greaterThanOrEqualTo(point.dy));
      expect(play.top, lessThan(tester.getRect(find.text('Delete')).top));

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(log, ['delete']);
      expect(menu, findsNothing);
    });

    testWidgets(
      'Control-click on macOS opens the menu and leaves the row alone',
      (tester) async {
        final log = <String>[];
        await tester.pumpWidget(_app(card(log)));

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('Song')),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(const Duration(milliseconds: 80));
        await gesture.up();
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(find.byType(M3EMenuPopup<int>), findsOneWidget);
        expect(log, isEmpty);

        await tester.tap(find.text('Play'));
        await tester.pumpAndSettle();
        expect(log, ['play']);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    testWidgets('Escape closes the Material menu without an action', (
      tester,
    ) async {
      final log = <String>[];
      await tester.pumpWidget(_app(card(log)));

      await _rightClick(tester, find.text('Song'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(M3EMenuPopup<int>), findsNothing);
      expect(log, isEmpty);
    });

    double menuOpacity(WidgetTester tester, String label) => tester
        .widgetList<Opacity>(
          find.ancestor(of: find.text(label), matching: find.byType(Opacity)),
        )
        .fold(1.0, (opacity, fade) => opacity * fade.opacity);

    for (final reducedMotion in [false, true]) {
      testWidgets('Material menu motion (reduced motion: $reducedMotion)', (
        tester,
      ) async {
        final log = <String>[];
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.light(),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(disableAnimations: reducedMotion),
                child: child!,
              ),
              home: Scaffold(
                body: Builder(
                  builder: (context) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextButton(
                        onPressed: () => log.add('behind'),
                        child: const Text('Behind'),
                      ),
                      TextButton(
                        onPressed: () => showContextMenu(
                          context,
                          position: const Offset(300, 300),
                          groups: menu(log),
                        ),
                        child: const Text('Open'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        // Reduced motion keeps the instant menu; expressive motion grows
        // the More menus' popup from the pointer.
        final menuFinder = find.byType(
          reducedMotion ? MenuItemButton : M3EMenuPopup<int>,
        );
        await tester.tap(find.text('Open'));
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 30));
        expect(menuFinder, findsWidgets);
        if (reducedMotion) {
          expect(menuOpacity(tester, 'Delete'), 1);
        } else {
          expect(menuOpacity(tester, 'Delete'), lessThan(1));
          // The rows take clicks while the menu grows.
          await tester.tap(find.text('Play'));
          await tester.pumpAndSettle();
          expect(log, ['play']);
          expect(menuFinder, findsNothing);
          await tester.tap(find.text('Open'));
          await tester.pump();
          await tester.pump();
        }
        await tester.pumpAndSettle();
        expect(menuOpacity(tester, 'Delete'), closeTo(1, 0.001));

        // The first row has focus, so the arrows and Enter choose a row.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(log.last, 'delete');
        expect(menuFinder, findsNothing);

        // Escape closes the menu; a click right after it reaches the page.
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump(const Duration(milliseconds: 16));
        await tester.tap(find.text('Behind'));
        await tester.pumpAndSettle();
        expect(log.last, 'behind');
        expect(menuFinder, findsNothing);
      });
    }

    testWidgets('Mornye right-click opens the Mornye context menu', (
      tester,
    ) async {
      final log = <String>[];
      await tester.pumpWidget(_app(card(log), mornye: true));

      await _rightClick(tester, find.text('Song'));
      expect(find.byType(MornyeContextMenu), findsOneWidget);
      expect(find.text('Play'), findsOneWidget);

      await tester.tap(find.text('Play'));
      await tester.pumpAndSettle();
      expect(log, ['play']);
      expect(find.byType(MornyeContextMenu), findsNothing);
    });

    testWidgets('Shift+F10 opens the menu of the item clicked last', (
      tester,
    ) async {
      final log = <String>[];
      await tester.pumpWidget(_app(DesktopListScope(child: card(log))));

      await _click(tester, find.text('Song'));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f10);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(find.text('Play'), findsOneWidget);
    });

    testWidgets('phones keep the long press and ignore right-clicks', (
      tester,
    ) async {
      debugDesktopPlatformOverride = false;
      final log = <String>[];
      await tester.pumpWidget(_app(card(log)));

      await _rightClick(tester, find.text('Song'));
      expect(find.text('Play'), findsNothing);

      await tester.longPress(find.text('Song'));
      expect(log, ['long-press']);
    });
  });

  group('song table', () {
    testWidgets('header clicks sort ascending, descending, then restore', (
      tester,
    ) async {
      await tester.pumpWidget(_app(const _TableHost(rows: _rows)));
      expect(_shownTitles(tester), ['Bravo', 'Alpha', 'Charlie']);

      await tester.tap(find.text('Title'));
      await tester.pump();
      expect(_shownTitles(tester), ['Alpha', 'Bravo', 'Charlie']);

      await tester.tap(find.text('Title'));
      await tester.pump();
      expect(_shownTitles(tester), ['Charlie', 'Bravo', 'Alpha']);

      await tester.tap(find.text('Title'));
      await tester.pump();
      expect(_shownTitles(tester), ['Bravo', 'Alpha', 'Charlie']);

      await tester.tap(find.text('Duration'));
      await tester.pump();
      expect(_shownTitles(tester), ['Charlie', 'Bravo', 'Alpha']);
    });

    testWidgets('quality sorts by its numbers', (tester) async {
      expect(
        compareTrackTableRows(
          const TrackTableRow(id: 'x', title: 'x', quality: '24-bit/96kHz'),
          const TrackTableRow(id: 'y', title: 'y', quality: '16-bit/44.1kHz'),
          TrackTableColumn.quality,
        ),
        greaterThan(0),
      );
      expect(
        compareTrackTableRows(
          const TrackTableRow(id: 'x', title: 'x'),
          const TrackTableRow(id: 'y', title: 'y', quality: 'MP3'),
          TrackTableColumn.quality,
        ),
        greaterThan(0),
      );
    });

    testWidgets('click activates, modifier clicks toggle and extend', (
      tester,
    ) async {
      final activated = <String>[];
      await tester.pumpWidget(
        _app(_TableHost(rows: _rows, onActivate: activated.add)),
      );
      final state = tester.state<_TableHostState>(find.byType(_TableHost));

      // A plain click acts like a tap on a phone row and selects nothing.
      await _click(tester, find.text('Bravo'));
      expect(activated, ['b']);
      expect(state.selectedIds, isEmpty);
      expect(state.isSelectionMode, isFalse);

      final toggle = defaultTargetPlatform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(toggle);
      await _click(tester, find.text('Alpha'));
      await _click(tester, find.text('Charlie'));
      expect(state.selectedIds, {'a', 'c'});
      expect(state.isSelectionMode, isTrue);
      await _click(tester, find.text('Alpha'));
      await tester.sendKeyUpEvent(toggle);
      expect(state.selectedIds, {'c'});
      expect(activated, ['b']);

      // Shift extends from the anchor (Charlie) to Bravo in shown order.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await _click(tester, find.text('Bravo'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(state.selectedIds, {'c', 'a', 'b'});
    });

    testWidgets('a double click activates once, Enter activates, Escape '
        'clears', (tester) async {
      final activated = <String>[];
      await tester.pumpWidget(
        _app(_TableHost(rows: _rows, onActivate: activated.add)),
      );
      final state = tester.state<_TableHostState>(find.byType(_TableHost));

      await _click(tester, find.text('Alpha'));
      await _click(tester, find.text('Alpha'));
      expect(activated, ['a']);

      final toggle = defaultTargetPlatform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(toggle);
      await _click(tester, find.text('Bravo'));
      await tester.sendKeyUpEvent(toggle);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(activated, ['a', 'b']);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(state.selectedIds, isEmpty);
      expect(state.isSelectionMode, isFalse);
    });

    testWidgets('a source-sorted table asks its source to sort', (
      tester,
    ) async {
      final requests = <TrackTableSort?>[];
      Widget table(TrackTableSort? sort) => _app(
        CustomScrollView(
          slivers: [
            SliverTrackTable(
              rows: _rows,
              columns: const [
                TrackTableColumn.title,
                TrackTableColumn.artist,
                TrackTableColumn.duration,
              ],
              selectedIds: const {},
              onSelect: (_, _, _) {},
              onActivate: (_) {},
              sort: sort,
              onSort: requests.add,
              sortableColumns: const {
                TrackTableColumn.title,
                TrackTableColumn.artist,
              },
            ),
          ],
        ),
      );
      await tester.pumpWidget(table(null));

      await tester.tap(find.text('Title'));
      await tester.pump();
      // The rows keep the source's order until the source re-sorts them.
      expect(_shownTitles(tester), ['Bravo', 'Alpha', 'Charlie']);
      expect(requests, [(column: TrackTableColumn.title, ascending: true)]);

      await tester.pumpWidget(
        table((column: TrackTableColumn.title, ascending: true)),
      );
      await tester.tap(find.text('Title'));
      await tester.tap(find.text('Duration'));
      await tester.pump();
      expect(requests.last, (column: TrackTableColumn.title, ascending: false));
      expect(requests, hasLength(2));
    });

    testWidgets('Up and Down start at the row clicked last, then move the '
        'selection with Home and End, and Shift grows it', (tester) async {
      final activated = <String>[];
      await tester.pumpWidget(
        _app(_TableHost(rows: _rows, onActivate: activated.add)),
      );
      final state = tester.state<_TableHostState>(find.byType(_TableHost));

      // Shown order: Bravo, Alpha, Charlie. The click plays Alpha.
      await _click(tester, find.text('Alpha'));
      expect(activated, ['a']);
      expect(state.selectedIds, isEmpty);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(state.selectedIds, {'a'}, reason: 'the clicked row starts');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(state.selectedIds, {'c'});
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(state.selectedIds, {'c'}, reason: 'the last row stays');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(state.selectedIds, {'a'});

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(state.selectedIds, {'a', 'b'});

      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pump();
      expect(state.selectedIds, {'c'});
      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.pump();
      expect(state.selectedIds, {'b'});

      // Enter still plays the selection, and nothing was played on the way.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(activated, ['a', 'b']);
    });

    testWidgets('Shift click with nothing selected starts at the row '
        'clicked last', (tester) async {
      await tester.pumpWidget(_app(const _TableHost(rows: _rows)));
      final state = tester.state<_TableHostState>(find.byType(_TableHost));

      await _click(tester, find.text('Charlie'));
      expect(state.selectedIds, isEmpty);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await _click(tester, find.text('Bravo'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(state.selectedIds, {'b', 'a', 'c'});
    });

    testWidgets('Down and End scroll the row they reach into view', (
      tester,
    ) async {
      final rows = [
        for (var i = 0; i < 80; i++)
          TrackTableRow(id: 'r$i', number: i + 1, title: 'Song $i'),
      ];
      await tester.pumpWidget(_app(_TableHost(rows: rows)));
      final state = tester.state<_TableHostState>(find.byType(_TableHost));
      final height = tester.getSize(find.byType(CustomScrollView)).height;

      await _click(tester, find.text('Song 0'));
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pumpAndSettle();
      expect(state.selectedIds, {'r79'});
      expect(tester.getRect(find.text('Song 79')).bottom, lessThan(height));

      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.pumpAndSettle();
      expect(state.selectedIds, {'r0'});
      expect(tester.getRect(find.text('Song 0')).top, greaterThan(0));

      for (var i = 0; i < 30; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      }
      await tester.pumpAndSettle();
      expect(state.selectedIds, {'r30'});
      final reached = tester.getRect(find.text('Song 30'));
      expect(reached.top, greaterThan(0));
      expect(reached.bottom, lessThan(height));

      // Going back up stops each row below the pinned column header.
      for (var i = 0; i < 25; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pumpAndSettle();
        final row = tester.getRect(find.text('Song ${29 - i}'));
        expect(row.top, greaterThan(tester.getRect(find.text('Title')).bottom));
      }
      expect(state.selectedIds, {'r5'});
    });

    testWidgets('going up stops a row below a pinned page bar', (tester) async {
      final rows = [
        for (var i = 0; i < 80; i++)
          TrackTableRow(id: 'r$i', number: i + 1, title: 'Song $i'),
      ];
      await tester.pumpWidget(_app(_TableHost(rows: rows, pinnedBar: true)));
      await _click(tester, find.text('Song 0'));
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pumpAndSettle();
      final bar = tester.getRect(find.byType(AppBar));
      for (var i = 0; i < 20; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pumpAndSettle();
        final header = tester.getRect(find.text('Title'));
        expect(header.top, greaterThanOrEqualTo(bar.bottom));
        final row = tester.getRect(find.text('Song ${78 - i}'));
        expect(row.top, greaterThanOrEqualTo(header.bottom));
      }
    });

    testWidgets('a row the keys reach stays clear of a bar over the list', (
      tester,
    ) async {
      final rows = [
        for (var i = 0; i < 80; i++)
          TrackTableRow(id: 'r$i', number: i + 1, title: 'Song $i'),
      ];
      await tester.pumpWidget(
        _app(
          Stack(
            children: [
              _TableHost(rows: rows),
              // As the floating selection bar sits over a page.
              const Positioned(
                left: 0,
                right: 0,
                bottom: 24,
                height: 120,
                child: Material(key: Key('bar'), child: SizedBox.expand()),
              ),
            ],
          ),
        ),
      );
      final bar = tester.getRect(find.byKey(const Key('bar')));
      expect(bar.top, lessThan(500));
      await _click(tester, find.text('Song 0'));
      for (var i = 0; i < 12; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        final row = tester.getRect(find.text('Song $i'));
        expect(row.bottom, lessThanOrEqualTo(bar.top));
      }
    });

    for (final size in [1.0, 1.3]) {
      testWidgets('End brings the last row clear of the selection bar at '
          'Interface size $size', (tester) async {
        final rows = [
          for (var i = 0; i < 60; i++)
            TrackTableRow(id: 'r$i', number: i + 1, title: 'Song $i'),
        ];
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) =>
                  AdaptiveUiScaler(userScale: size, child: child!),
              home: Scaffold(
                body: SelectionOverlayHost(
                  child: _TableHost(rows: rows, selectionBar: true),
                ),
              ),
            ),
          ),
        );
        await _click(tester, find.text('Song 0'));
        await tester.sendKeyEvent(LogicalKeyboardKey.end);
        await tester.pumpAndSettle();
        final bar = tester.getRect(find.byKey(const Key('selection-bar')));
        final row = tester.getRect(find.text('Song 59'));
        expect(row.bottom, lessThanOrEqualTo(bar.top));

        // A wheel to the end leaves the last row clear too.
        final list = Scrollable.of(
          tester.element(find.text('Song 59')),
        ).position;
        list.jumpTo(0);
        await tester.pumpAndSettle();
        list.jumpTo(list.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.text('Song 59')).bottom,
          lessThanOrEqualTo(bar.top),
        );
      });
    }

    testWidgets('the room under the last row stays while the selection bar '
        'slides away under its More sheet and comes back', (tester) async {
      final rows = [
        for (var i = 0; i < 60; i++)
          TrackTableRow(id: 'r$i', number: i + 1, title: 'Song $i'),
      ];
      final barHeight = ValueNotifier(140.0);
      addTearDown(barHeight.dispose);
      await tester.pumpWidget(
        _app(
          SelectionOverlayHost(
            child: _TableHost(
              rows: rows,
              selectionBar: true,
              barHeight: barHeight,
            ),
          ),
        ),
      );
      await _click(tester, find.text('Song 0'));
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pumpAndSettle();
      final list = Scrollable.of(tester.element(find.text('Song 59'))).position;
      final end = list.pixels;

      barHeight.value = 0;
      await tester.pumpAndSettle();
      expect(list.pixels, end, reason: 'the list does not jump');

      barHeight.value = 140;
      await tester.pumpAndSettle();
      final bar = tester.getRect(find.byKey(const Key('selection-bar')));
      expect(
        tester.getRect(find.text('Song 59')).bottom,
        lessThanOrEqualTo(bar.top),
      );
    });

    testWidgets('Home brings the page back to its very top', (tester) async {
      final rows = [
        for (var i = 0; i < 80; i++)
          TrackTableRow(id: 'r$i', number: i + 1, title: 'Song $i'),
      ];
      await tester.pumpWidget(
        _app(_TableHost(rows: rows, pinnedBar: true, toolsAbove: true)),
      );
      await _click(tester, find.text('Song 0'));
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pumpAndSettle();
      final list = Scrollable.of(tester.element(find.text('Song 79'))).position;
      expect(list.pixels, greaterThan(0));

      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.pumpAndSettle();
      expect(list.pixels, 0);
      expect(find.text('Tools'), findsOneWidget);
    });

    testWidgets('Down visits visible rows when starting a selection', (
      tester,
    ) async {
      final rows = CountingList([
        for (var i = 0; i < 4000; i++)
          TrackTableRow(id: 'r$i', title: 'Song $i', number: i + 1),
      ]);
      await tester.pumpWidget(_app(_TableHost(rows: rows)));
      FocusScope.of(tester.element(find.text('Song 0'))).requestScopeFocus();
      await tester.pumpAndSettle();
      final before = rows.reads;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      final state = tester.state<_TableHostState>(find.byType(_TableHost));
      expect(state.selectedIds, {'r0'});
      // The regular table reads IDs and trailing columns, without scanning discs.
      expect(before, lessThan(rows.length * 2 + 100));
      expect(rows.reads - before, lessThan(100));
    });

    testWidgets('with nothing selected, Down starts at the playing row when '
        'it shows, else at the first row that shows', (tester) async {
      final playing = Provider<MediaPlaybackUi>(
        (ref) => (isCurrent: true, isPlaying: true, isLoading: false),
      );
      final idle = Provider<MediaPlaybackUi>(
        (ref) => (isCurrent: false, isPlaying: false, isLoading: false),
      );
      List<TrackTableRow> rows(int playingAt) => [
        for (var i = 0; i < 80; i++)
          TrackTableRow(
            id: 'r$i',
            number: i + 1,
            title: 'Song $i',
            playback: i == playingAt ? playing : idle,
          ),
      ];
      await tester.pumpWidget(_app(_TableHost(rows: rows(4))));
      var state = tester.state<_TableHostState>(find.byType(_TableHost));
      // Focus parks on the list, as a click on its empty part leaves it.
      FocusScope.of(tester.element(find.text('Song 0'))).requestScopeFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(state.selectedIds, {'r4'});

      // Scrolled past the playing row, the first row that shows starts and
      // comes out whole from under the column header.
      await tester.pumpWidget(
        _app(_TableHost(key: UniqueKey(), rows: rows(4))),
      );
      state = tester.state<_TableHostState>(find.byType(_TableHost));
      final list = Scrollable.of(tester.element(find.text('Song 0'))).position;
      list.jumpTo(610);
      await tester.pumpAndSettle();
      final header = tester.getRect(find.text('Title')).bottom;
      var expected = -1;
      for (var i = 0; i < 80 && expected < 0; i++) {
        final text = find.text('Song $i');
        if (text.evaluate().isEmpty) continue;
        if (tester.getCenter(text).dy > header) expected = i;
      }
      expect(expected, greaterThan(4));
      FocusScope.of(
        tester.element(find.text('Song $expected')),
      ).requestScopeFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(state.selectedIds, {'r$expected'});
      expect(
        tester.getRect(find.text('Song $expected')).top,
        greaterThanOrEqualTo(tester.getRect(find.text('Title')).bottom),
      );
    });

    testWidgets('Down from a row button with nothing selected selects its '
        'row and gives the list back its focus', (tester) async {
      final rows = [
        for (var i = 0; i < 6; i++)
          TrackTableRow(
            id: 'r$i',
            number: i + 1,
            title: 'Song $i',
            trailing: IconButton(
              tooltip: 'More $i',
              onPressed: () {},
              icon: const Icon(Icons.more_horiz),
            ),
          ),
      ];
      await tester.pumpWidget(_app(_TableHost(rows: rows)));
      final state = tester.state<_TableHostState>(find.byType(_TableHost));
      Focus.of(
        tester.element(
          find.descendant(
            of: find.byTooltip('More 2'),
            matching: find.byType(Icon),
          ),
        ),
      ).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(state.selectedIds, {'r2'});
      expect(FocusManager.instance.primaryFocus, isA<FocusScopeNode>());
    });

    testWidgets('an arrow key never moves focus from a list into a text '
        'field', (tester) async {
      await tester.pumpWidget(
        _app(
          DesktopListScope(
            child: Column(
              children: [
                const SizedBox(width: 300, child: TextField()),
                TextButton(onPressed: () {}, child: const Text('One')),
                TextButton(onPressed: () {}, child: const Text('Two')),
                const SizedBox(height: 200),
              ],
            ),
          ),
        ),
      );
      FocusScope.of(tester.element(find.text('One'))).requestScopeFocus();
      await tester.pump();
      bool editing() =>
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorStateOfType<EditableTextState>() !=
          null;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(editing(), isFalse);
      expect(
        FocusManager.instance.primaryFocus?.context?.widget,
        isNot(isA<FocusScope>()),
        reason: 'Down still moves to a control',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(editing(), isFalse);
    });

    for (final look in ['Material', 'Mornye']) {
      testWidgets('with focus resting on the page, the first Down acts on '
          'the list ($look)', (tester) async {
        await tester.pumpWidget(
          _app(const _TableHost(rows: _rows), mornye: look == 'Mornye'),
        );
        await tester.pumpAndSettle();
        final state = tester.state<_TableHostState>(find.byType(_TableHost));
        // As after a click on the page's tab: the page's scope has focus.
        final page = FocusScope.of(tester.element(find.byType(Scaffold)));
        page.requestScopeFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        if (look == 'Material') {
          expect(state.selectedIds, {'b'});
        } else {
          expect(state.selectedIds, isEmpty);
          expect(
            FocusManager.instance.primaryFocus,
            isNot(
              isA<FocusScopeNode>().having(
                (node) => node.debugLabel,
                'label',
                'DesktopListScope',
              ),
            ),
          );
        }
      });
    }

    testWidgets('a part of a page that the arrows do not move in leaves the '
        'resting focus alone', (tester) async {
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              TextButton(onPressed: () {}, child: const Text('Top')),
              DesktopListScope(
                onSelectAll: () {},
                child: TextButton(onPressed: () {}, child: const Text('Shelf')),
              ),
            ],
          ),
        ),
      );
      final page = FocusScope.of(tester.element(find.byType(Scaffold)));
      page.requestScopeFocus();
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, page);
    });

    testWidgets('a page opened with a click, and the page back under it, '
        'act on the first Down, also in a window in the background', (
      tester,
    ) async {
      // As a window that is not the frontmost one, which still gets keys
      // sent to it.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      final pushed = GlobalKey<_TableHostState>();
      late BuildContext home;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) {
              home = context;
              return _TableHost(
                rows: _rows,
                buttons: true,
                onBefore: () => Navigator.of(home).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      body: _TableHost(key: pushed, rows: _rows),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final below = tester.state<_TableHostState>(find.byType(_TableHost));
      await _click(tester, find.text('Before'));
      await tester.pumpAndSettle();
      expect(pushed.currentState, isNotNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(pushed.currentState!.selectedIds, {'b'});

      Navigator.of(home).pop();
      await tester.pumpAndSettle();
      expect(pushed.currentState, isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(below.selectedIds, {'b'});
    });

    testWidgets('the rows are one Tab stop: Tab enters on the selected row, '
        'else the first that shows, and leaves for what follows', (
      tester,
    ) async {
      final rows = [
        for (var i = 0; i < 6; i++)
          TrackTableRow(
            id: 'r$i',
            number: i + 1,
            title: 'Song $i',
            trailing: IconButton(
              tooltip: 'More $i',
              onPressed: () {},
              icon: const Icon(Icons.more_horiz),
            ),
          ),
      ];
      await tester.pumpWidget(_app(_TableHost(rows: rows, buttons: true)));
      await tester.pumpAndSettle();
      final state = tester.state<_TableHostState>(find.byType(_TableHost));
      Rect focused() {
        final box =
            FocusManager.instance.primaryFocus!.context!.findRenderObject()!
                as RenderBox;
        return box.localToGlobal(Offset.zero) & box.size;
      }

      // Where focus is: a button by its label, a row by its number, or the
      // table's header.
      String stop() {
        final at = focused().center;
        for (final label in ['Before', 'After']) {
          if (tester
              .getRect(find.widgetWithText(TextButton, label))
              .contains(at)) {
            return label;
          }
        }
        for (var i = 0; i < 6; i++) {
          if ((tester.getCenter(find.text('Song $i')).dy - at.dy).abs() < 20) {
            return 'row $i';
          }
        }
        return 'header';
      }

      Future<void> tab({bool shift = false}) async {
        if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pumpAndSettle();
      }

      final stops = <String>[];
      for (var i = 0; i < 24 && stops.lastOrNull != 'After'; i++) {
        await tab();
        stops.add(stop());
      }
      // One row and its button, then on past the table. The sortable column
      // headers stay stops of their own.
      expect(stops.where((stop) => stop != 'header'), [
        'Before',
        'row 0',
        'row 0',
        'After',
      ]);

      state.applyDesktopClick('r3', DesktopClick.replace, [
        for (final row in rows) row.id,
      ]);
      await tester.pumpAndSettle();
      await tab(shift: true);
      expect(stop(), 'row 3');
      // The arrows move inside; Tab still leaves.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(state.selectedIds, {'r4'});
      await tab();
      expect(stop(), 'After');
    });

    for (final look in ['Mornye', 'a tablet']) {
      testWidgets('$look keeps the arrow keys and Shift click as they were', (
        tester,
      ) async {
        if (look == 'a tablet') debugDesktopPlatformOverride = false;
        await tester.pumpWidget(
          _app(const _TableHost(rows: _rows), mornye: look == 'Mornye'),
        );
        final state = tester.state<_TableHostState>(find.byType(_TableHost));

        await _click(tester, find.text('Alpha'));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyEvent(LogicalKeyboardKey.end);
        await tester.pump();
        expect(state.selectedIds, isEmpty);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await _click(tester, find.text('Charlie'));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        expect(state.selectedIds, {'c'});
      });
    }

    testWidgets('select all and Delete act on the whole selection', (
      tester,
    ) async {
      final deleted = <Set<String>>[];
      await tester.pumpWidget(
        _app(_TableHost(rows: _rows, onDelete: deleted.add)),
      );
      final state = tester.state<_TableHostState>(find.byType(_TableHost));

      await _click(tester, find.text('Alpha'));
      final primary = defaultTargetPlatform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(primary);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(primary);
      await tester.pump();
      expect(state.selectedIds, {'a', 'b', 'c'});

      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      expect(deleted, [
        {'a', 'b', 'c'},
      ]);
    });
  });

  for (final size in [0.8, 1.3]) {
    testWidgets('a press in a focused field keeps it at Interface size $size', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) =>
              AdaptiveUiScaler(userScale: size, child: child!),
          home: Scaffold(
            body: DesktopListScope(
              child: Column(
                children: [
                  const SizedBox(width: 400, child: TextField()),
                  for (var i = 0; i < 3; i++) ListTile(title: Text('Row $i')),
                ],
              ),
            ),
          ),
        ),
      );
      final field = find.byType(TextField);
      await tester.tap(field, kind: PointerDeviceKind.mouse);
      await tester.pump();
      bool editing() =>
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorStateOfType<EditableTextState>() !=
          null;
      expect(editing(), isTrue);

      // A press near the field's far end, as to drag over its text.
      final rect = tester.getRect(field);
      final press = await tester.startGesture(
        Offset(rect.right - 24, rect.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(editing(), isTrue);
      await press.up();
      await tester.pump();
    });
  }

  group('hover play button', () {
    Widget tile(VoidCallback onPlay) => _app(
      Center(
        child: SizedBox.square(
          dimension: 160,
          child: Stack(
            children: [
              const Positioned.fill(child: ColoredBox(color: Colors.grey)),
              DesktopHoverPlayButton(tooltip: 'Play', onPlay: onPlay),
            ],
          ),
        ),
      ),
    );

    for (final mornye in [false, true]) {
      testWidgets('a cover under the pointer shows the arrow on a Material '
          'computer, the hand on Mornye (mornye: $mornye)', (tester) async {
        await tester.pumpWidget(
          _app(
            Center(
              child: SizedBox.square(
                dimension: 160,
                child: Stack(
                  children: [
                    const Positioned.fill(
                      child: ColoredBox(color: Colors.grey),
                    ),
                    DesktopHoverPlayButton(tooltip: 'Play', onPlay: () {}),
                  ],
                ),
              ),
            ),
            mornye: mornye,
          ),
        );
        final mouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          pointer: 1,
        );
        // The cover's top end, away from its Play button.
        final cover = find.byWidgetPredicate(
          (widget) => widget is ColoredBox && widget.color == Colors.grey,
        );
        await mouse.addPointer(
          location: tester.getTopRight(cover) + const Offset(-20, 20),
        );
        addTearDown(mouse.removePointer);
        await tester.pump();
        expect(
          RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
          mornye ? SystemMouseCursors.click : SystemMouseCursors.basic,
        );
      });
    }

    testWidgets('Mornye dims the artwork under a small corner button', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          Center(
            child: SizedBox.square(
              dimension: 160,
              child: Stack(
                children: [
                  const Positioned.fill(child: ColoredBox(color: Colors.grey)),
                  DesktopHoverPlayButton(tooltip: 'Play', onPlay: () {}),
                ],
              ),
            ),
          ),
          mornye: true,
        ),
      );
      final scrim = find.byKey(const ValueKey('desktop-hover-scrim'));
      expect(tester.widget<AnimatedOpacity>(scrim).opacity, 0);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      final tile = tester.getRect(find.byType(ColoredBox).last);
      await mouse.addPointer(location: tile.center);
      await tester.pumpAndSettle();
      expect(tester.widget<AnimatedOpacity>(scrim).opacity, 1);
      expect(tester.getSize(scrim), tile.size);

      final disc = tester.getRect(
        find.descendant(
          of: find.byType(IconButton),
          matching: find.byType(Container),
        ),
      );
      expect(disc.size, const Size.square(30));
      expect(disc.left - tile.left, 10);
      expect(tile.bottom - disc.bottom, 10);
      await mouse.removePointer();
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('appears while the pointer is on the artwork', (tester) async {
      var played = 0;
      await tester.pumpWidget(tile(() => played++));
      final opacity = find.descendant(
        of: find.byType(DesktopHoverPlayButton),
        matching: find.byType(AnimatedOpacity),
      );
      expect(tester.widget<AnimatedOpacity>(opacity).opacity, 0);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(
        location: tester.getCenter(find.byType(ColoredBox).last),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<AnimatedOpacity>(opacity).opacity, 1);

      await tester.tap(findByTooltip('Play'));
      expect(played, 1);
      await mouse.removePointer();
    });

    testWidgets('builds the button on the first hover', (tester) async {
      await tester.pumpWidget(tile(() {}));
      expect(find.byType(IconButton), findsNothing);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(
        location: tester.getCenter(find.byType(ColoredBox).last),
      );
      await tester.pump();
      expect(find.byType(IconButton), findsOneWidget);

      // It stays built so it fades out.
      await mouse.moveTo(Offset.zero);
      await tester.pump();
      expect(find.byType(IconButton), findsOneWidget);
      await tester.pumpAndSettle();
      await mouse.removePointer();
    });

    testWidgets('Tab reaches the button before it is built', (tester) async {
      var played = 0;
      await tester.pumpWidget(tile(() => played++));
      final opacity = find.descendant(
        of: find.byType(DesktopHoverPlayButton),
        matching: find.byType(AnimatedOpacity),
      );
      expect(find.byType(IconButton), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(tester.widget<AnimatedOpacity>(opacity).opacity, 1);
      final button = find.byType(IconButton);
      expect(button, findsOneWidget);
      expect(
        Focus.of(
          tester.element(
            find.descendant(of: button, matching: find.byType(Icon)),
          ),
        ).hasPrimaryFocus,
        isTrue,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(played, 1);

      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pumpAndSettle();
      expect(tester.widget<AnimatedOpacity>(opacity).opacity, 0);
    });

    testWidgets('phones show no hover button', (tester) async {
      debugDesktopPlatformOverride = false;
      await tester.pumpWidget(tile(() {}));
      expect(findByTooltip('Play'), findsNothing);
    });
  });

  group('drop to import', () {
    final sep = Platform.pathSeparator;
    String path(List<String> parts) => '$sep${parts.join(sep)}';

    test('adds dropped folders and the folders of music files', () {
      final music = path(['Users', 'me', 'Music']);
      final album = path(['Users', 'me', 'Music', 'Album']);
      final downloads = path(['Users', 'me', 'Downloads']);
      final folders = libraryFoldersForDrop([
        album,
        music,
        '$downloads${sep}song.flac',
        '$downloads${sep}other.MP3',
        path(['Users', 'me', 'Desktop', 'notes.txt']),
      ], isDirectory: (path) => path == music || path == album);
      // Album sits inside Music, so scanning Music covers it.
      expect(folders, unorderedEquals([music, downloads]));
    });

    test('ignores drops without music', () {
      expect(
        libraryFoldersForDrop([
          path(['tmp', 'cover.jpg']),
        ], isDirectory: (_) => false),
        isEmpty,
      );
    });
  });
}
