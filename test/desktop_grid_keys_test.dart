import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/selection_mode_mixin.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_grid_keys.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/selection_bar_room.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';

/// A cover grid with two cells that do not select ahead of [count] that do,
/// four columns wide at 800 dp, as the Library leads its songs with others.
class _GridHost extends StatefulWidget {
  const _GridHost({
    this.count = 10,
    this.playing,
    this.selectionBar = false,
    this.controls = false,
  });

  final int count;
  final String? playing;

  /// Each cell is a button with a play button, as the Library's tiles are,
  /// between a button before the grid and one after it.
  final bool controls;

  /// A selection bar floats over the grid while cells are selected, letting
  /// clicks through as the real bar does where it draws nothing.
  final bool selectionBar;

  @override
  State<_GridHost> createState() => _GridHostState();
}

class _GridHostState extends State<_GridHost>
    with SelectionModeMixin<_GridHost> {
  final _bar = SelectionOverlayController();

  List<String> get ids => [for (var i = 0; i < widget.count; i++) 'g$i'];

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
        _bar.show(
          context,
          (_) => const IgnorePointer(
            child: ColoredBox(
              key: Key('selection-bar'),
              color: Colors.blueGrey,
              child: SizedBox(height: 140, width: double.infinity),
            ),
          ),
        );
      });
    }
    return _grid();
  }

  Widget _grid() => DesktopListScope(
    onClearSelection: isSelectionMode ? exitSelectionMode : null,
    child: CustomScrollView(
      slivers: [
        if (widget.controls) _button('Before'),
        DesktopGridKeys(
          orderedIds: () => ids,
          selectedIds: selectedIds,
          onSelect: applyDesktopClick,
          isCurrent: (id) => id == widget.playing,
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 200,
              mainAxisExtent: 180,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) => index < 2
                  ? _control('Lead $index', play: false)
                  : DesktopGridCell(
                      id: 'g${index - 2}',
                      child: _control('Cell ${index - 2}'),
                    ),
              childCount: widget.count + 2,
            ),
          ),
        ),
        if (widget.controls) _button('After'),
        // The room the Library leaves under its grid.
        if (widget.selectionBar)
          SliverToBoxAdapter(
            child: SelectionBarRoom(
              selecting: isSelectionMode,
              base: 16,
              builder: (_, room) => SizedBox(height: room),
            ),
          ),
      ],
    ),
  );

  Widget _control(String label, {bool play = true}) => widget.controls
      ? Column(
          children: [
            TextButton(onPressed: () {}, child: Text(label)),
            if (play)
              IconButton(
                tooltip: 'Play $label',
                onPressed: () {},
                icon: const Icon(Icons.play_arrow),
              ),
          ],
        )
      : Text(label);

  Widget _button(String label) => SliverToBoxAdapter(
    child: Align(
      alignment: Alignment.centerLeft,
      child: TextButton(onPressed: () {}, child: Text(label)),
    ),
  );
}

Widget _app(Widget child, {bool mornye = false}) => MaterialApp(
  theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 800, height: 600, child: child),
    ),
  ),
);

Future<void> _key(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pumpAndSettle();
}

void _parkFocus(WidgetTester tester) =>
    FocusScope.of(tester.element(find.text('Cell 0'))).requestScopeFocus();

/// The label of the button that has focus, its play button's tooltip for a
/// play button.
String? _focusedLabel(WidgetTester tester) {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return null;
  String? label;
  context.visitAncestorElements((element) {
    final widget = element.widget;
    if (widget is IconButton) label = widget.tooltip;
    if (widget is TextButton && widget.child is Text) {
      label = (widget.child! as Text).data;
    }
    return label == null;
  });
  return label;
}

void main() {
  setUp(() => debugDesktopPlatformOverride = true);
  tearDown(() => debugDesktopPlatformOverride = null);

  testWidgets('the arrow keys move a cover grid selection by cells and rows '
      'of cells, Home and End go to the ends, Shift grows it', (tester) async {
    await tester.pumpWidget(_app(const _GridHost()));
    final state = tester.state<_GridHostState>(find.byType(_GridHost));
    _parkFocus(tester);
    await tester.pump();

    // Four columns; the two leading cells fill the first row's start:
    // row 0: Lead 0, Lead 1, g0, g1
    // row 1: g2, g3, g4, g5
    // row 2: g6, g7, g8, g9
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(state.selectedIds, {'g0'}, reason: 'the first cell starts');
    await _key(tester, LogicalKeyboardKey.arrowUp);
    expect(state.selectedIds, {'g0'}, reason: 'nothing of its own above');
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(state.selectedIds, {'g4'});
    await _key(tester, LogicalKeyboardKey.arrowLeft);
    await _key(tester, LogicalKeyboardKey.arrowLeft);
    await _key(tester, LogicalKeyboardKey.arrowLeft);
    expect(state.selectedIds, {'g1'}, reason: 'on to the row above');
    await _key(tester, LogicalKeyboardKey.arrowRight);
    expect(state.selectedIds, {'g2'}, reason: 'on to the row below');
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(state.selectedIds, {'g6'}, reason: 'the last row stays');

    await _key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    expect(state.selectedIds, {'g6', 'g7'});
    await _key(tester, LogicalKeyboardKey.arrowUp, shift: true);
    expect(state.selectedIds, {'g3', 'g4', 'g5', 'g6'});

    await _key(tester, LogicalKeyboardKey.end);
    expect(state.selectedIds, {'g9'});
    await _key(tester, LogicalKeyboardKey.home);
    expect(state.selectedIds, {'g0'});
    // Focus never left the grid for another control.
    expect(FocusManager.instance.primaryFocus, isA<FocusScopeNode>());
  });

  testWidgets('the columns follow the grid at its width', (tester) async {
    tester.view.physicalSize = const Size(1400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 1200, height: 600, child: _GridHost()),
          ),
        ),
      ),
    );
    final state = tester.state<_GridHostState>(find.byType(_GridHost));
    _parkFocus(tester);
    await tester.pump();
    // Six columns: g0 to g3 share the first row with the lead cells.
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(state.selectedIds, {'g6'});
  });

  testWidgets('Down starts at the playing cell when it shows, and the cell '
      'the keys reach scrolls into view', (tester) async {
    await tester.pumpWidget(_app(const _GridHost(count: 60, playing: 'g5')));
    final state = tester.state<_GridHostState>(find.byType(_GridHost));
    _parkFocus(tester);
    await tester.pump();
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(state.selectedIds, {'g5'});

    await _key(tester, LogicalKeyboardKey.end);
    expect(state.selectedIds, {'g59'});
    final cell = tester.getRect(find.text('Cell 59'));
    final grid = tester.getRect(find.byType(CustomScrollView));
    expect(cell.bottom, lessThanOrEqualTo(grid.bottom));
    expect(cell.top, greaterThanOrEqualTo(grid.top));
  });

  testWidgets('a cell the keys reach comes out from under the selection '
      'bar, the last one too', (tester) async {
    await tester.pumpWidget(
      _app(
        const SelectionOverlayHost(
          child: _GridHost(count: 60, selectionBar: true),
        ),
      ),
    );
    final state = tester.state<_GridHostState>(find.byType(_GridHost));
    _parkFocus(tester);
    await tester.pump();
    await _key(tester, LogicalKeyboardKey.arrowDown);
    for (var row = 1; row < 6; row++) {
      await _key(tester, LogicalKeyboardKey.arrowDown);
      final id = state.selectedIds.single;
      final cell = tester.getRect(find.text('Cell ${id.substring(1)}'));
      final bar = tester.getRect(find.byKey(const Key('selection-bar')));
      expect(cell.bottom, lessThanOrEqualTo(bar.top), reason: id);
    }

    await _key(tester, LogicalKeyboardKey.end);
    await tester.pump();
    expect(state.selectedIds, {'g59'});
    final last = tester.getRect(find.text('Cell 59'));
    final bar = tester.getRect(find.byKey(const Key('selection-bar')));
    expect(last.bottom, lessThanOrEqualTo(bar.top));
  });

  testWidgets('the cells are one Tab stop: Tab enters on the selected cell, '
      'else the first that shows, and leaves for what follows the grid', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const _GridHost(count: 8, controls: true)));
    await tester.pumpAndSettle();
    final state = tester.state<_GridHostState>(find.byType(_GridHost));
    final stops = <String?>[];
    for (var i = 0; i < 12 && stops.lastOrNull != 'After'; i++) {
      await _key(tester, LogicalKeyboardKey.tab);
      stops.add(_focusedLabel(tester));
    }
    // One cell's own controls, then on past the grid.
    expect(stops, [
      'Before',
      'Lead 0',
      'Lead 1',
      'Cell 0',
      'Play Cell 0',
      'After',
    ]);

    state.applyDesktopClick('g5', DesktopClick.replace, state.ids);
    await tester.pumpAndSettle();
    await _key(tester, LogicalKeyboardKey.tab, shift: true);
    expect(_focusedLabel(tester), 'Play Cell 5');
    await _key(tester, LogicalKeyboardKey.tab, shift: true);
    expect(_focusedLabel(tester), 'Cell 5');
    // The arrows move inside; Tab still leaves.
    await _key(tester, LogicalKeyboardKey.arrowRight);
    expect(state.selectedIds, {'g6'});
    await _key(tester, LogicalKeyboardKey.tab);
    expect(_focusedLabel(tester), 'After');
  });

  for (final look in ['Mornye', 'a tablet']) {
    testWidgets('$look keeps a cover grid without arrow keys', (tester) async {
      if (look == 'a tablet') debugDesktopPlatformOverride = false;
      await tester.pumpWidget(
        _app(const _GridHost(), mornye: look == 'Mornye'),
      );
      final state = tester.state<_GridHostState>(find.byType(_GridHost));
      if (look == 'Mornye') _parkFocus(tester);
      await tester.pump();
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.end);
      expect(state.selectedIds, isEmpty);
    });
  }
}
