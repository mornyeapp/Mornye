import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/selection_buttons_page.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/selection_quick_actions.dart';
import 'package:mornye/widgets/settings_group.dart' show SettingsItem;
import 'package:shared_preferences/shared_preferences.dart';

typedef _Id = SelectionActionId;

Future<ProviderContainer> _open(
  WidgetTester tester, {
  List<String> order = const [],
  bool player = true,
  bool reduceMotion = false,
  List<SelectionActionButton>? offered,
  bool desktop = false,
  bool mornye = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  debugDesktopPlatformOverride = desktop;
  addTearDown(() => debugDesktopPlatformOverride = null);
  // Tall enough that every row is laid out.
  tester.view.physicalSize = Size(desktop ? 1280 : 412, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        initialSettingsProvider.overrideWithValue(
          AppSettings(
            selectionBarOrder: order,
            playerMode: player ? 'internal' : 'external',
          ),
        ),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
        home: SelectionButtonsPage(offered: offered),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(SelectionButtonsPage)),
  );
}

final _l10n = lookupAppLocalizations(const Locale('en'));

/// A Library songs bar: no Play, no Download.
final _library = [
  for (final id in [
    _Id.playNext,
    _Id.addToQueue,
    _Id.addToPlaylist,
    _Id.saveOffline,
    _Id.hiResCheck,
    _Id.reEnrich,
    _Id.convert,
    _Id.replayGain,
    _Id.delete,
  ])
    SelectionActionButton(
      icon: selectionActionIcon(id),
      label: _name(id),
      onPressed: () {},
      colorScheme: const ColorScheme.light(),
      destructive: id == _Id.delete,
      id: id,
    ),
];

/// The note on a row its bar does not offer.
Finder _notHere(_Id id) => find.descendant(
  of: _row(id),
  matching: find.text(_l10n.selectionButtonsNotHere),
);

String _name(_Id id) => selectionActionName(_l10n, id);

/// The drawing's buttons, left to right, More last.
List<IconData> _drawn(WidgetTester tester) {
  final drawing = find.byType(SelectionBarDrawing);
  final icons = tester
      .widgetList<SizedBox>(
        find.descendant(
          of: drawing,
          matching: find.byWidgetPredicate(
            (widget) => widget is SizedBox && widget.key is ValueKey,
          ),
        ),
      )
      .toList();
  return [
    for (final box in icons)
      if ((box.key! as ValueKey).value case final _Id id)
        selectionActionIcon(id)
      else if ((box.key! as ValueKey).value == null)
        Icons.more_horiz,
  ];
}

List<_Id> _barOf(WidgetTester tester) => tester
    .widget<SelectionBarDrawing>(find.byType(SelectionBarDrawing))
    .buttons;

/// The rows from the top of the list down, by name.
List<String> _rows(WidgetTester tester) {
  final names = {
    for (final id in _Id.values)
      if (id.placed) _name(id),
  };
  final found = [
    for (final name in names)
      if (find.text(name).evaluate().isNotEmpty)
        (
          name,
          tester
              .getTopLeft(
                find
                    .ancestor(
                      of: find.text(name),
                      matching: find.byType(
                        ReorderableDelayedDragStartListener,
                      ),
                    )
                    .first,
              )
              .dy,
        ),
  ]..sort((a, b) => a.$2.compareTo(b.$2));
  return [for (final (name, _) in found) name];
}

/// [id]'s row in the list, not its button in the drawing.
Finder _row(_Id id) => find
    .ancestor(
      of: find.text(_name(id)),
      matching: find.byType(ReorderableDelayedDragStartListener),
    )
    .first;

Finder _handleOf(_Id id) => find.descendant(
  of: _row(id),
  matching: find.byType(ReorderableDragStartListener),
);

double _headingTop(WidgetTester tester) =>
    tester.getTopLeft(find.text(_l10n.selectionButtonsInMore)).dy;

/// Drags [id]'s handle by [dy] in small steps, a frame each, and returns
/// the gesture still held.
Future<TestGesture> _drag(
  WidgetTester tester,
  _Id id,
  double dy, {
  PointerDeviceKind kind = PointerDeviceKind.touch,
}) async {
  final gesture = await tester.startGesture(
    tester.getCenter(_handleOf(id)),
    kind: kind,
  );
  await tester.pump(const Duration(milliseconds: 16));
  final steps = (dy.abs() / 8).ceil();
  for (var step = 0; step < steps; step++) {
    await gesture.moveBy(Offset(0, dy / steps));
    await tester.pump(const Duration(milliseconds: 16));
  }
  // The rows make way, and the drawing follows them.
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 16));
  return gesture;
}

void main() {
  testWidgets('the shipped order: three in the bar, the rest in More', (
    tester,
  ) async {
    await _open(tester);
    final rows = _rows(tester);
    expect(rows.take(4), [
      _name(_Id.play),
      _name(_Id.playNext),
      _name(_Id.addToQueue),
      _name(_Id.addToPlaylist),
    ]);
    expect(rows.length, _Id.values.where((id) => id.placed).length);
    // The heading parts the third row from the fourth.
    final third = tester.getTopLeft(_row(_Id.addToQueue)).dy;
    final fourth = tester.getTopLeft(_row(_Id.addToPlaylist)).dy;
    expect(_headingTop(tester), inExclusiveRange(third, fourth));
    expect(_barOf(tester), [_Id.play, _Id.playNext, _Id.addToQueue]);
    expect(_drawn(tester), [
      Icons.play_arrow,
      Icons.playlist_play,
      Icons.queue_music,
      Icons.more_horiz,
    ]);
    expect(find.text(_l10n.selectionButtonsHint), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a row dragged into the bar sends its last one to More, and '
      'the drawing follows during the drag', (tester) async {
    final container = await _open(tester);
    final from = tester.getCenter(_handleOf(_Id.convert)).dy;
    final to = tester.getCenter(_handleOf(_Id.playNext)).dy;
    final gesture = await _drag(tester, _Id.convert, to - from - 12);
    // Not saved yet, but drawn: Convert takes Play next's place.
    expect(container.read(settingsProvider).selectionBarOrder, isEmpty);
    expect(_barOf(tester), [_Id.play, _Id.convert, _Id.playNext]);
    await gesture.up();
    await tester.pumpAndSettle();

    final order = selectionActionOrder(
      container.read(settingsProvider).selectionBarOrder,
    );
    expect(order.take(4), [
      _Id.play,
      _Id.convert,
      _Id.playNext,
      _Id.addToQueue,
    ]);
    expect(_barOf(tester), [_Id.play, _Id.convert, _Id.playNext]);
    // Add to queue now leads More, under the heading.
    expect(
      tester.getTopLeft(_row(_Id.addToQueue)).dy,
      greaterThan(_headingTop(tester)),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the row a drop sends to More eases across the heading', (
    tester,
  ) async {
    await _open(tester);
    final from = tester.getCenter(_handleOf(_Id.convert)).dy;
    final to = tester.getCenter(_handleOf(_Id.playNext)).dy;
    final gesture = await _drag(tester, _Id.convert, to - from - 12);
    final held = tester.getTopLeft(_row(_Id.addToQueue)).dy;
    await gesture.up();
    // Frame by frame through the drop and the settle: no jump.
    final tops = [held];
    for (var frame = 0; frame < 40; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      tops.add(tester.getTopLeft(_row(_Id.addToQueue)).dy);
    }
    final steps = [
      for (var i = 1; i < tops.length; i++) (tops[i] - tops[i - 1]).abs(),
    ];
    expect(tops.last - held, greaterThan(40));
    expect(steps.reduce((a, b) => a > b ? a : b), lessThan(16));
    expect(tops.last, greaterThan(_headingTop(tester)));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(_row(_Id.addToQueue)).dy, tops.last);
  });

  testWidgets('a row dragged out of the bar brings More\'s first one up', (
    tester,
  ) async {
    final container = await _open(tester);
    final from = tester.getCenter(_handleOf(_Id.play)).dy;
    final to = tester.getCenter(_handleOf(_Id.download)).dy;
    final gesture = await _drag(tester, _Id.play, to - from + 12);
    expect(_barOf(tester), [_Id.playNext, _Id.addToQueue, _Id.addToPlaylist]);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      selectionActionOrder(
        container.read(settingsProvider).selectionBarOrder,
      ).take(5),
      [_Id.playNext, _Id.addToQueue, _Id.addToPlaylist, _Id.download, _Id.play],
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Delete put first is drawn first, in its own colour', (
    tester,
  ) async {
    await _open(
      tester,
      order: [_Id.delete.name, _Id.convert.name, _Id.playNext.name],
    );
    expect(_rows(tester).take(3), [
      _name(_Id.delete),
      _name(_Id.convert),
      _name(_Id.playNext),
    ]);
    expect(_barOf(tester), [_Id.delete, _Id.convert, _Id.playNext]);
    final drawing = find.byType(SelectionBarDrawing);
    final label = tester.widget<Text>(
      find.descendant(of: drawing, matching: find.text(_name(_Id.delete))),
    );
    final colors = AppTheme.light().colorScheme;
    expect(label.style?.color, colors.error);
  });

  testWidgets('a drop where it began saves nothing', (tester) async {
    final container = await _open(tester);
    final played = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') played.add(call.arguments);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    // Out past the next row's middle and back.
    final gesture = await _drag(tester, _Id.convert, 40);
    // One tick as the row comes off the list, as other reorder lists do.
    expect(played, ['HapticFeedbackType.selectionClick']);
    for (var step = 0; step < 5; step++) {
      await gesture.moveBy(const Offset(0, -8));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 300));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).selectionBarOrder, isEmpty);
  });

  testWidgets('Reset asks, then brings back the shipped buttons', (
    tester,
  ) async {
    final container = await _open(
      tester,
      order: [_Id.convert.name, _Id.reEnrich.name, _Id.delete.name],
    );
    final reset = find.byKey(const ValueKey('selection-buttons-reset'));
    // A red action is red in its icon as in its label.
    final row = tester.widget<SettingsItem>(reset);
    expect(row.iconColor, row.titleColor);
    await tester.ensureVisible(reset);
    await tester.pumpAndSettle();
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(find.text(_l10n.selectionButtonsResetMessage), findsOneWidget);
    await tester.tap(find.text(_l10n.dialogCancel));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).selectionBarOrder, isNotEmpty);

    await tester.tap(reset);
    await tester.pumpAndSettle();
    // The confirm names what it does, not a bare "Reset".
    await tester.tap(
      find.widgetWithText(AppDialogAction, _l10n.selectionButtonsReset),
    );
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).selectionBarOrder, isEmpty);
    expect(_barOf(tester), [_Id.play, _Id.playNext, _Id.addToQueue]);
  });

  testWidgets('from a bar, the drawing is that bar and its missing rows say '
      'so', (tester) async {
    final container = await _open(tester, offered: _library);
    // Nothing saved: the bar as it ships, with what it offers.
    expect(_barOf(tester), [_Id.playNext, _Id.addToQueue, _Id.addToPlaylist]);
    expect(find.text(_l10n.selectionButtonsHintHere), findsOneWidget);
    expect(find.text(_l10n.selectionButtonsHint), findsNothing);
    for (final id in [_Id.play, _Id.download, _Id.linkSend]) {
      expect(_notHere(id), findsOneWidget, reason: id.name);
    }
    for (final id in [_Id.playNext, _Id.convert, _Id.delete]) {
      expect(_notHere(id), findsNothing, reason: id.name);
    }

    // Download into the bar draws nothing new here; Convert does.
    final from = tester.getCenter(_handleOf(_Id.download)).dy;
    final to = tester.getCenter(_handleOf(_Id.play)).dy;
    var gesture = await _drag(tester, _Id.download, to - from - 12);
    expect(_barOf(tester), [_Id.playNext, _Id.addToQueue, _Id.addToPlaylist]);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      selectionActionOrder(
        container.read(settingsProvider).selectionBarOrder,
      ).first,
      _Id.download,
    );
    // The row stays where it was put, marked.
    expect(_rows(tester).first, _name(_Id.download));
    expect(_notHere(_Id.download), findsOneWidget);

    final convert = tester.getCenter(_handleOf(_Id.convert)).dy;
    final top = tester.getCenter(_handleOf(_Id.download)).dy;
    gesture = await _drag(tester, _Id.convert, top - convert - 12);
    expect(_barOf(tester), [_Id.convert, _Id.playNext, _Id.addToQueue]);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_barOf(tester), [_Id.convert, _Id.playNext, _Id.addToQueue]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a bar of four or fewer is drawn whole, without More', (
    tester,
  ) async {
    await _open(
      tester,
      offered: [
        for (final action in _library)
          if (const {
            _Id.download,
            _Id.addToPlaylist,
            _Id.delete,
          }.contains(action.id))
            action,
      ],
    );
    expect(_barOf(tester), [_Id.addToPlaylist, _Id.delete]);
    expect(_drawn(tester), [Icons.playlist_add, Icons.delete_outline]);
  });

  testWidgets('without the built-in player the queue actions are not listed '
      'and keep their places', (tester) async {
    final container = await _open(tester, player: false);
    for (final id in [_Id.playNext, _Id.addToQueue]) {
      expect(find.text(_name(id)), findsNothing);
    }
    expect(_barOf(tester), [_Id.play, _Id.addToPlaylist, _Id.download]);
    final from = tester.getCenter(_handleOf(_Id.convert)).dy;
    final to = tester.getCenter(_handleOf(_Id.play)).dy;
    final gesture = await _drag(tester, _Id.convert, to - from - 12);
    await gesture.up();
    await tester.pumpAndSettle();
    final order = selectionActionOrder(
      container.read(settingsProvider).selectionBarOrder,
    );
    expect(order.take(5), [
      _Id.convert,
      _Id.playNext,
      _Id.addToQueue,
      _Id.play,
      _Id.addToPlaylist,
    ]);
  });

  testWidgets('under reduced motion the drawing changes at once', (
    tester,
  ) async {
    await _open(tester, reduceMotion: true);
    final from = tester.getCenter(_handleOf(_Id.convert)).dy;
    final to = tester.getCenter(_handleOf(_Id.play)).dy;
    final gesture = await _drag(tester, _Id.convert, to - from - 12);
    expect(_barOf(tester).first, _Id.convert);
    // No switcher keeps the old button on the way out.
    expect(
      find.descendant(
        of: find.byType(SelectionBarDrawing),
        matching: find.byKey(const ValueKey(_Id.addToQueue)),
      ),
      findsNothing,
    );
    await gesture.up();
    await tester.pumpAndSettle();
  });

  group('on a computer', () {
    List<_Id> lineOf(WidgetTester tester) => tester
        .widget<SelectionLineDrawing>(find.byType(SelectionLineDrawing))
        .buttons;

    for (final (look, desktop, mornye, slots) in [
      ('Material on a computer', true, false, 4),
      ('Material on a wide tablet', false, false, 3),
      ('Mornye on a computer', true, true, 3),
    ]) {
      testWidgets('$look keeps $slots in the bar', (tester) async {
        await _open(tester, desktop: desktop, mornye: mornye);
        if (!desktop) {
          // As wide as a computer's window.
          tester.view.physicalSize = const Size(1280, 1800);
          await tester.pumpAndSettle();
        }
        final rows = _rows(tester);
        final last = tester.getTopLeft(_row(_Id.values[slots - 1])).dy;
        final next = tester.getTopLeft(_row(_Id.values[slots])).dy;
        expect(_headingTop(tester), inExclusiveRange(last, next));
        expect(rows.take(slots), [
          for (final id in _Id.values.take(slots)) _name(id),
        ]);
        final line = slots == 4;
        expect(
          find.byType(SelectionLineDrawing),
          line ? findsOneWidget : findsNothing,
        );
        expect(
          find.byType(SelectionBarDrawing),
          line ? findsNothing : findsOneWidget,
        );
        expect(
          line ? lineOf(tester) : _barOf(tester),
          _Id.values.take(slots).toList(),
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a row dragged into the line with the mouse sends its fourth '
        'to More', (tester) async {
      final container = await _open(tester, desktop: true);
      final from = tester.getCenter(_handleOf(_Id.convert)).dy;
      final to = tester.getCenter(_handleOf(_Id.playNext)).dy;
      final gesture = await _drag(
        tester,
        _Id.convert,
        to - from - 12,
        kind: PointerDeviceKind.mouse,
      );
      expect(lineOf(tester), [
        _Id.play,
        _Id.convert,
        _Id.playNext,
        _Id.addToQueue,
      ]);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        selectionActionOrder(
          container.read(settingsProvider).selectionBarOrder,
        ).take(5),
        [
          _Id.play,
          _Id.convert,
          _Id.playNext,
          _Id.addToQueue,
          _Id.addToPlaylist,
        ],
      );
      // Add to playlist now leads More.
      expect(
        tester.getTopLeft(_row(_Id.addToPlaylist)).dy,
        greaterThan(_headingTop(tester)),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('from the line, the drawing is that line', (tester) async {
      await _open(tester, desktop: true, offered: _library);
      // Nothing saved: the fourth comes in the app's order.
      expect(lineOf(tester), [
        _Id.playNext,
        _Id.addToQueue,
        _Id.addToPlaylist,
        _Id.saveOffline,
      ]);
      expect(_notHere(_Id.play), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
