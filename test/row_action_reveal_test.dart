import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/row_action_reveal.dart';
import 'package:mornye/widgets/desktop/track_table.dart';

final _current = Provider<MediaPlaybackUi>(
  (ref) => (isCurrent: true, isPlaying: false, isLoading: false),
);

Widget _app(Widget child, {bool mornye = false}) => ProviderScope(
  child: MaterialApp(
    theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  ),
);

Widget _action(String id) => RowActionReveal(
  child: IconButton(
    key: ValueKey('action-$id'),
    tooltip: 'Play $id',
    onPressed: () {},
    icon: const Icon(Icons.play_arrow),
  ),
);

/// A table of three rows, each with an action after its title; the second
/// is the current song.
class _Table extends StatefulWidget {
  const _Table();

  @override
  State<_Table> createState() => _TableState();
}

class _TableState extends State<_Table> {
  Set<String> selected = const {};

  @override
  Widget build(BuildContext context) => CustomScrollView(
    slivers: [
      SliverTrackTable(
        rows: [
          for (final id in ['a', 'b', 'c'])
            TrackTableRow(
              id: id,
              title: 'Song $id',
              artist: 'By $id',
              titleTrailing: _action(id),
              playback: id == 'b' ? _current : null,
            ),
        ],
        columns: const [TrackTableColumn.title, TrackTableColumn.artist],
        selectedIds: selected,
        onSelect: (id, kind, orderedIds) => setState(
          () => selected = kind == DesktopClick.toggle && selected.contains(id)
              ? {}
              : {id},
        ),
        onActivate: (_) {},
      ),
    ],
  );
}

/// How much of the action of row [id] shows: 1 or 0 once settled.
double _shown(WidgetTester tester, String id) {
  final opacity = find.ancestor(
    of: find.byKey(ValueKey('action-$id')),
    matching: find.byType(AnimatedOpacity),
  );
  if (opacity.evaluate().isEmpty) return 1;
  return tester.widget<AnimatedOpacity>(opacity.first).opacity;
}

bool _wrapped(WidgetTester tester, String id) => find
    .ancestor(
      of: find.byKey(ValueKey('action-$id')),
      matching: find.byType(AnimatedOpacity),
    )
    .evaluate()
    .isNotEmpty;

void main() {
  setUp(() {
    debugDesktopPlatformOverride = true;
    DesktopDoubleClick.reset();
  });
  tearDown(() {
    debugDesktopPlatformOverride = null;
    DesktopDoubleClick.reset();
  });

  testWidgets('a computer table row shows its action under the pointer, '
      'selected, current or focused, and keeps its room while hidden', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(const _Table()));
    await tester.pumpAndSettle();

    expect(_shown(tester, 'a'), 0);
    expect(_shown(tester, 'b'), 1, reason: 'the current song keeps it');
    expect(_shown(tester, 'c'), 0);
    final hiddenRect = tester.getRect(find.byKey(const ValueKey('action-a')));
    final titleRect = tester.getRect(find.text('Song a'));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('By a')));
    await tester.pumpAndSettle();
    expect(_shown(tester, 'a'), 1);
    expect(_shown(tester, 'c'), 0);
    expect(tester.getRect(find.byKey(const ValueKey('action-a'))), hiddenRect);
    expect(tester.getRect(find.text('Song a')), titleRect);

    await mouse.moveTo(tester.getCenter(find.text('By c')));
    await tester.pumpAndSettle();
    expect(_shown(tester, 'a'), 0);
    expect(_shown(tester, 'c'), 1);

    // A Ctrl click selects the row; its action stays once the pointer
    // leaves.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await mouse.down(
      tester.getCenter(find.text('Song a')) + const Offset(300, 0),
    );
    await mouse.up();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(_shown(tester, 'a'), 1);
    expect(_shown(tester, 'c'), 0);

    // Keyboard focus on a hidden action shows it. Tab enters the rows on the
    // row clicked last, once a second Ctrl click has let it go.
    DesktopDoubleClick.reset();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await mouse.down(
      tester.getCenter(find.text('Song a')) + const Offset(300, 0),
    );
    await mouse.up();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(_shown(tester, 'a'), 0);
    for (var i = 0; i < 20 && !_focusedInside(tester, 'a'); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(_focusedInside(tester, 'a'), isTrue);
    await tester.pumpAndSettle();
    expect(_shown(tester, 'a'), 1);
  });

  testWidgets('a hosted row shows its action under the pointer only', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            for (final id in ['a', 'b'])
              RowActionHost(
                child: SizedBox(
                  height: 56,
                  child: Row(children: [Text('Row $id'), _action(id)]),
                ),
              ),
          ],
        ),
      ),
    );
    expect(_shown(tester, 'a'), 0);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('Row a')));
    await tester.pumpAndSettle();
    expect(_shown(tester, 'a'), 1);
    expect(_shown(tester, 'b'), 0);
  });

  for (final (desktop, mornye) in [(false, false), (true, true)]) {
    testWidgets('a tablet and the Mornye style keep every action showing '
        '(desktop: $desktop, Mornye: $mornye)', (tester) async {
      debugDesktopPlatformOverride = desktop;
      tester.view.physicalSize = const Size(1200, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              RowActionHost(
                child: Row(children: [const Text('Row x'), _action('x')]),
              ),
              const Expanded(child: _Table()),
            ],
          ),
          mornye: mornye,
        ),
      );
      await tester.pumpAndSettle();
      for (final id in ['x', 'a', 'c']) {
        expect(_wrapped(tester, id), isFalse, reason: id);
      }
    });
  }
}

bool _focusedInside(WidgetTester tester, String id) {
  final focused = FocusManager.instance.primaryFocus?.context;
  if (focused == null) return false;
  var inside = false;
  final action = tester.element(find.byKey(ValueKey('action-$id')));
  if (focused == action) return true;
  focused.visitAncestorElements((element) {
    inside = element == action;
    return !inside;
  });
  return inside;
}
