import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart'
    show FontLoader, LogicalKeyboardKey, rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/selection_buttons_page.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart'
    show FloatingChromeSurface;
import 'package:mornye/widgets/desktop/desktop_player_bar.dart';
import 'package:mornye/widgets/desktop/desktop_selection_line.dart';
import 'package:mornye/widgets/destructive_selection_button.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_icon_button.dart';
import 'package:mornye/widgets/library_selection_playback_actions.dart';
import 'package:mornye/widgets/library_track_selection_bar.dart';
import 'package:mornye/widgets/desktop/mornye_selection_line.dart';
import 'package:mornye/widgets/mornye_selection_bar.dart';
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';
import 'package:mornye/widgets/settings_group.dart' show SettingsDimmed;

import 'support/tooltip_finder.dart';

class _Controller extends MusicPlayerController {
  @override
  Future<void> enqueueLibraryItems(
    List<UnifiedLibraryItem> items, {
    bool playNext = false,
  }) async {}
}

List<UnifiedLibraryItem> _items(int count) => [
  for (var i = 0; i < count; i++)
    UnifiedLibraryItem.fromLocalLibrary(
      LocalLibraryItem(
        id: 'song-$i',
        trackName: 'Song $i',
        artistName: 'Artist',
        albumName: 'Album',
        filePath: 'content://library/song-$i.flac',
        scannedAt: DateTime(2026),
      ),
    ),
];

void _phone(WidgetTester tester, {double width = 393}) {
  tester.view.physicalSize = Size(width, 851);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Widget _app(
  Widget bar, {
  bool mornye = false,
  double textScale = 1,
  GlobalKey? chromeKey,
  AppSettings? settings,
  Locale? locale,
  String? fontFamily,
  double interfaceSize = 1,
  double under = 0,
}) => ProviderScope(
  overrides: [
    musicPlayerControllerProvider.overrideWithValue(_Controller()),
    if (settings != null) initialSettingsProvider.overrideWithValue(settings),
  ],
  child: MaterialApp(
    theme: mornye
        ? MornyeTheme.build(Brightness.dark)
        : AppTheme.light(fontFamily: fontFamily),
    locale: locale,
    // The app's own list carries Material's strings in every language.
    localizationsDelegates: locale == null
        ? AppLocalizations.localizationsDelegates
        : appLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (context, child) {
      Widget text(BuildContext context) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      );
      return interfaceSize == 1
          ? text(context)
          : AdaptiveUiScaler(
              userScale: interfaceSize,
              child: Builder(builder: text),
            );
    },
    home: Column(
      children: [
        Expanded(
          child: SelectionOverlayHost(
            bottomBarKey: chromeKey,
            child: Scaffold(
              body: _Shows(bar: bar),
              bottomNavigationBar: chromeKey == null
                  ? null
                  : SizedBox(key: chromeKey, height: 150),
            ),
          ),
        ),
        // A computer's player bar, say, under the pages.
        SizedBox(height: under),
      ],
    ),
  ),
);

/// Puts [bar] in the overlay host, as a screen in selection does.
class _Shows extends StatefulWidget {
  const _Shows({required this.bar});

  final Widget bar;

  @override
  State<_Shows> createState() => _ShowsState();
}

class _ShowsState extends State<_Shows> {
  final _overlay = SelectionOverlayController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _overlay.show(context, (_) => widget.bar);
    });
  }

  @override
  void dispose() {
    _overlay.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

LibraryTrackSelectionBar _libraryBar({
  int count = 3,
  VoidCallback? onConvert,
  VoidCallback? onDelete,
  VoidCallback? onReEnrich,
}) => LibraryTrackSelectionBar(
  selectedCount: count,
  allSelected: false,
  onClose: () {},
  onToggleSelectAll: () {},
  bottomPadding: 0,
  onReEnrich: (_) => onReEnrich?.call(),
  onConvert: onConvert ?? () {},
  onReplayGain: ({required remove}) {},
  onDelete: onDelete ?? () {},
  playbackActions: LibrarySelectionPlaybackActions(
    items: _items(count),
    onClose: () {},
  ),
);

Finder _inBar(String text) => find.descendant(
  of: find.byType(SelectionBottomBar),
  matching: find.text(text),
);

ExpressiveIconButton _barButton(WidgetTester tester, String label) =>
    tester.widget<ExpressiveIconButton>(
      find.ancestor(
        of: findByTooltip(label),
        matching: find.byType(ExpressiveIconButton),
      ),
    );

void main() {
  testWidgets('the phone bar keeps the queue actions and groups the rest '
      'in More, Delete last', (tester) async {
    _phone(tester);
    var converted = 0;
    await tester.pumpWidget(_app(_libraryBar(onConvert: () => converted++)));
    await tester.pumpAndSettle();

    expect(_inBar('3 selected'), findsOneWidget);
    for (final label in ['Play next', 'Add to queue', 'Add to playlist']) {
      expect(_inBar(label), findsOneWidget);
    }
    expect(findByTooltip('More'), findsOneWidget);
    // The actions are one row of equal tonal pills; none outranks the rest.
    final fill = Theme.of(tester.element(findByTooltip('More'))).colorScheme;
    for (final label in [
      'Play next',
      'Add to queue',
      'Add to playlist',
      'More',
    ]) {
      expect(
        _barButton(tester, label).backgroundColor,
        fill.secondaryContainer,
      );
    }
    for (final label in ['Re-enrich', 'Convert Format', 'Delete']) {
      expect(find.text(label), findsNothing);
    }
    // No hint line and no caption: the bar is two rows.
    expect(find.text('Tap songs to select'), findsNothing);
    expect(find.text('Edit Metadata'), findsNothing);

    await tester.tap(findByTooltip('More'));
    await tester.pumpAndSettle();
    // The sheet's title carries the count; its rows do not repeat it. The bar
    // stays where it is under the sheet, out of reach.
    expect(find.text('3 selected'), findsNWidgets(2));
    expect(_inBar('3 selected'), findsOneWidget);
    expect(_inBar('Play next').hitTestable(), findsNothing);
    final order = [
      'Re-enrich',
      'Convert Format',
      'Rescan ReplayGain',
      'Remove ReplayGain',
      'Delete',
    ];
    final tops = [
      for (final label in order) tester.getTopLeft(find.text(label)).dy,
    ];
    expect(tops, orderedEquals([...tops]..sort()));
    // Groups part by a gap wider than the rows of one group.
    expect(tops[2] - tops[1], greaterThan(tops[1] - tops[0]));
    expect(tops[4] - tops[3], greaterThan(tops[3] - tops[2]));
    final delete = tester.widget<Text>(find.text('Delete'));
    expect(
      delete.style?.color,
      Theme.of(tester.element(find.text('Delete'))).colorScheme.error,
    );

    await tester.tap(find.text('Convert Format'));
    await tester.pumpAndSettle();
    expect(converted, 1);
    // It opened nothing of its own, so the menu leaves by itself.
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pumpAndSettle();
    expect(find.text('Convert Format'), findsNothing);
    expect(_inBar('3 selected'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the bar shows the buttons the person put first', (tester) async {
    _phone(tester);
    await tester.pumpWidget(
      _app(
        _libraryBar(),
        settings: AppSettings(
          selectionBarOrder: [
            SelectionActionId.play.name,
            SelectionActionId.delete.name,
            SelectionActionId.convert.name,
            SelectionActionId.reEnrich.name,
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Play is not offered here, so Delete leads, in its own colour.
    final labels = ['Delete', 'Convert Format', 'Re-enrich', 'More'];
    final lefts = [
      for (final label in labels) tester.getCenter(findByTooltip(label)).dx,
    ];
    expect(lefts, orderedEquals([...lefts]..sort()));
    final colors = Theme.of(tester.element(findByTooltip('More'))).colorScheme;
    expect(_barButton(tester, 'Delete').backgroundColor, colors.errorContainer);
    for (final label in ['Play next', 'Add to queue', 'Add to playlist']) {
      expect(findByTooltip(label), findsNothing);
    }

    await tester.tap(findByTooltip('More'));
    await tester.pumpAndSettle();
    final order = [
      'Play next',
      // The menu's buttons say it in one word.
      'Queue',
      'Playlist',
      'Rescan ReplayGain',
      'Remove ReplayGain',
    ];
    final tops = [
      for (final label in order) tester.getTopLeft(find.text(label)).dy,
    ];
    expect(tops, orderedEquals([...tops]..sort()));
    expect(tester.takeException(), isNull);
  });

  testWidgets('More ends with a way to choose the buttons', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app(_libraryBar()));
    await tester.pumpAndSettle();
    await tester.tap(findByTooltip('More'));
    await tester.pumpAndSettle();
    final customize = find.text('Customize buttons');
    expect(customize, findsOneWidget);
    // After the actions; only Delete comes later.
    expect(
      tester.getTopLeft(customize).dy,
      lessThan(tester.getTopLeft(find.text('Delete')).dy),
    );
    await tester.tap(customize);
    await tester.pumpAndSettle();
    expect(find.byType(SelectionButtonsPage), findsOneWidget);
    expect(find.text('Buttons when selecting'), findsWidgets);
    // It draws this bar, from what it offers now.
    final page = tester.widget<SelectionButtonsPage>(
      find.byType(SelectionButtonsPage),
    );
    expect([
      for (final action in page.offered!) action.label,
    ], contains('Delete'));
    expect(find.textContaining('the bar you came from'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a disabled action stays disabled in the bar and the sheet', (
    tester,
  ) async {
    _phone(tester);
    var deleted = 0;
    await tester.pumpWidget(
      _app(_libraryBar(count: 0, onDelete: () => deleted++)),
    );
    await tester.pumpAndSettle();
    expect(_barButton(tester, 'Add to playlist').onPressed, isNull);
    expect(_barButton(tester, 'Play next').onPressed, isNull);
    expect(_barButton(tester, 'More').onPressed, isNotNull);

    await tester.tap(findByTooltip('More'));
    await tester.pumpAndSettle();
    final row = find.ancestor(
      of: find.text('Delete'),
      matching: find.byType(SettingsDimmed),
    );
    expect(tester.widget<SettingsDimmed>(row).enabled, isFalse);
    await tester.tap(find.text('Delete'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(deleted, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('360 dp at text scale 1.3 fits the bar', (tester) async {
    _phone(tester, width: 360);
    await tester.pumpWidget(_app(_libraryBar(), textScale: 1.3));
    await tester.pumpAndSettle();
    expect(findByTooltip('More'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(findByTooltip('More'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the bar covers the shell chrome under it', (tester) async {
    _phone(tester);
    final chrome = GlobalKey();
    await tester.pumpWidget(_app(_libraryBar(), chromeKey: chrome));
    await tester.pumpAndSettle();
    // Rebuilt once the chrome below has its size.
    await tester.pumpWidget(_app(_libraryBar(count: 2), chromeKey: chrome));
    await tester.pumpAndSettle();
    final bar = tester.getRect(find.byType(SelectionBottomBar));
    expect(bar.bottom, 851);
    expect(bar.height, greaterThanOrEqualTo(150));
  });

  testWidgets('four actions or fewer stay in the bar without More', (
    tester,
  ) async {
    _phone(tester);
    final colors = AppTheme.light().colorScheme;
    await tester.pumpWidget(
      _app(
        SelectionBottomBar(
          selectedCount: 2,
          allSelected: false,
          onClose: () {},
          onToggleSelectAll: () {},
          bottomPadding: 0,
          children: [
            SelectionActionButton(
              icon: Icons.download_rounded,
              label: 'Download (2)',
              onPressed: () {},
              colorScheme: colors,
            ),
            const SizedBox(height: 8),
            SelectionActionButton(
              icon: Icons.cloud_upload_outlined,
              label: 'Upload (1)',
              onPressed: () {},
              colorScheme: colors,
            ),
            DestructiveSelectionButton(
              count: 2,
              colorScheme: colors,
              onPressed: () {},
              label: 'Delete files',
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(findByTooltip('More'), findsNothing);
    // A count that repeats the title's goes; another count stays.
    expect(_inBar('Download'), findsOneWidget);
    expect(_inBar('Upload (1)'), findsOneWidget);
    expect(_inBar('Delete files'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a bar the phone layout cannot read keeps its panel', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(
      _app(
        SelectionBottomBar(
          selectedCount: 1,
          allSelected: false,
          onClose: () {},
          onToggleSelectAll: () {},
          bottomPadding: 0,
          children: [
            ExpressiveButton(onPressed: () {}, child: const Text('Custom')),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_inBar('Custom'), findsOneWidget);
    expect(_inBar('Tap songs to select'), findsOneWidget);
    expect(findByTooltip('More'), findsNothing);
  });

  group('on a Material computer', () {
    // Wide enough for the labels in the test font, whose glyphs are each a
    // full em wide.
    void computer(WidgetTester tester, {double width = 1600}) {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    List<double> centresX(WidgetTester tester, List<String> labels) => [
      for (final label in labels) tester.getCenter(_inBar(label)).dx,
    ];

    testWidgets('the bar is one floating line: close, the count, Select All, '
        'four actions and More', (tester) async {
      computer(tester);
      await tester.pumpWidget(_app(_libraryBar()));
      await tester.pumpAndSettle();

      expect(find.byType(FloatingChromeSurface), findsNothing);
      expect(find.byType(SelectionActionGrid), findsNothing);
      // Before an order is saved, the fourth comes in the app's order.
      final labels = [
        '3 selected',
        'Select All',
        'Play next',
        'Add to queue',
        'Add to playlist',
        'Transfer to device',
        'More',
      ];
      final xs = centresX(tester, labels);
      expect(xs, orderedEquals([...xs]..sort()));
      final line = tester.getCenter(_inBar('3 selected')).dy;
      for (final label in labels) {
        expect(tester.getCenter(_inBar(label)).dy, closeTo(line, 1));
      }
      for (final label in ['Re-enrich', 'Convert Format', 'Delete']) {
        expect(find.text(label), findsNothing);
      }
      // Over the pane's foot, in its middle and as wide as what it holds.
      final bar = tester.getRect(
        find.byKey(const ValueKey('desktop-selection-toolbar')),
      );
      expect(bar.bottom, 800 - DesktopPlayerBar.islandMargin);
      expect(bar.center.dx, closeTo(800, 0.5));
      expect(bar.right - tester.getRect(_inBar('More')).right, lessThan(40));
      expect(tester.takeException(), isNull);
    });

    testWidgets('resizing the pane reuses the actions until labels change', (
      tester,
    ) async {
      computer(tester);
      final width = ValueNotifier(1700.0);
      addTearDown(width.dispose);
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder<double>(
            valueListenable: width,
            child: _libraryBar(),
            builder: (context, width, bar) => Align(
              heightFactor: 1,
              child: SizedBox(width: width, child: bar),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final label = tester.widget<Text>(_inBar('Play next'));
      width.value = 1640;
      await tester.pump();
      expect(tester.widget<Text>(_inBar('Play next')), same(label));
      expect(_inBar('More'), findsOneWidget);

      width.value = 800;
      await tester.pump();
      expect(_inBar('More'), findsNothing);
      expect(findByTooltip('More'), findsOneWidget);
      width.value = 1700;
      await tester.pump();
      expect(_inBar('More'), findsOneWidget);
    });

    testWidgets('a click on More opens a menu above it with the rest, then '
        'the way to choose the buttons', (tester) async {
      computer(tester);
      var converted = 0;
      await tester.pumpWidget(_app(_libraryBar(onConvert: () => converted++)));
      await tester.pumpAndSettle();
      await tester.tap(_inBar('More'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();

      final order = [
        'Re-enrich',
        'Convert Format',
        'Rescan ReplayGain',
        'Remove ReplayGain',
        'Customize buttons',
        'Delete',
      ];
      final tops = [
        for (final label in order) tester.getTopLeft(find.text(label)).dy,
      ];
      expect(tops, orderedEquals([...tops]..sort()));
      expect(
        tester.getBottomLeft(find.text('Delete')).dy,
        lessThan(tester.getTopLeft(_inBar('More')).dy),
      );
      await tester.tap(
        find.text('Convert Format'),
        kind: PointerDeviceKind.mouse,
      );
      // This one opens no page, so the menu stops waiting for it.
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pumpAndSettle();
      expect(converted, 1);
      expect(find.text('Rescan ReplayGain'), findsNothing);

      await tester.tap(_inBar('More'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('Customize buttons'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      final page = tester.widget<SelectionButtonsPage>(
        find.byType(SelectionButtonsPage),
      );
      expect([
        for (final action in page.offered!) action.label,
      ], contains('Delete'));
      // The page draws this line.
      expect(find.byType(SelectionLineDrawing), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('keys reach each button, and More opens to the arrows', (
      tester,
    ) async {
      computer(tester);
      var reEnriched = 0;
      var converted = 0;
      await tester.pumpWidget(
        _app(
          _libraryBar(
            onReEnrich: () => reEnriched++,
            onConvert: () => converted++,
          ),
          // Re-enrich in the line, Convert first in More.
          settings: AppSettings(
            selectionBarOrder: [
              for (final id in [
                SelectionActionId.reEnrich,
                SelectionActionId.playNext,
                SelectionActionId.addToQueue,
                SelectionActionId.addToPlaylist,
                SelectionActionId.convert,
              ])
                id.name,
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tabTo(String label) async {
        final node = Focus.of(tester.element(_inBar(label)));
        for (var i = 0; i < 12 && !node.hasFocus; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
        }
        expect(node.hasFocus, isTrue, reason: label);
      }

      await tabTo('Re-enrich');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(reEnriched, 1);

      await tabTo('More');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Convert Format'), findsOneWidget);
      // The menu takes focus on its first row, Transfer to device.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pumpAndSettle();
      expect(converted, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the order the person chose leads the line, Delete too', (
      tester,
    ) async {
      computer(tester);
      await tester.pumpWidget(
        _app(
          _libraryBar(),
          settings: AppSettings(
            selectionBarOrder: [
              SelectionActionId.delete.name,
              SelectionActionId.convert.name,
              SelectionActionId.reEnrich.name,
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final labels = [
        'Delete',
        'Convert Format',
        'Re-enrich',
        'Play next',
        'More',
      ];
      final xs = centresX(tester, labels);
      expect(xs, orderedEquals([...xs]..sort()));
      for (final label in ['Add to queue', 'Add to playlist']) {
        expect(find.text(label), findsNothing);
      }
    });

    // Six actions: four on the line, two and the way to choose in More, the
    // shortest More the line has (five actions all fit on it).
    Widget shortMore() => Builder(
      builder: (context) => SelectionBottomBar(
        selectedCount: 2,
        allSelected: false,
        onClose: () {},
        onToggleSelectAll: () {},
        bottomPadding: 0,
        children: [
          for (final label in ['One', 'Two', 'Three', 'Four', 'Five', 'Six'])
            SelectionActionButton(
              icon: Icons.star_outline,
              label: label,
              onPressed: () {},
              colorScheme: Theme.of(context).colorScheme,
            ),
        ],
      ),
    );

    for (final (window, size) in [
      ('1280 x 800', 1.0),
      ('1280 x 800 at Interface size 0.8', 0.8),
    ]) {
      testWidgets('in a $window window a short More menu opens above it, '
          'from its end', (tester) async {
        computer(tester, width: 1280);
        await tester.pumpWidget(
          _app(shortMore(), interfaceSize: size, under: 200),
        );
        await tester.pumpAndSettle();
        final button = tester.getRect(
          find.ancestor(
            of: _inBar('More'),
            matching: find.byType(ExpressiveButton),
          ),
        );
        final line = tester.getRect(find.byType(DesktopSelectionLine));
        await tester.tap(_inBar('More'), kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();

        expect(find.text('Five'), findsOneWidget);
        expect(find.text('Customize buttons'), findsOneWidget);
        final menu = tester.getRect(find.byKey(const ValueKey('song-menu')));
        // It would fit below too: above is the rule, not the room.
        expect(button.top + menu.height, lessThan(800 - 20));
        expect(menu.bottom, lessThanOrEqualTo(button.top));
        expect(menu.right, closeTo(button.right, 1));
        // Clear of the line, and so of a player bar under it.
        expect(menu.bottom, lessThanOrEqualTo(line.top));
        expect(tester.takeException(), isNull);
      });
    }

    // Short of room, labels go from the end, More's first; every button
    // stays. Measured in the app's own font, loaded under a name of its own
    // so the other cases keep the test font. The panes are a 1280 window's
    // beside the open sidebar, and an 800 window's beside the rail.
    group('in the app font', () {
      const family = 'Selection line font';
      setUpAll(() async {
        await (FontLoader(
          family,
        )..addFont(rootBundle.load('assets/fonts/GoogleSansFlex.ttf'))).load();
      });

      for (final (name, locale, width, count, labels, icons) in [
        (
          'English, 1280',
          'en',
          1060.0,
          3,
          [
            'Play next',
            'Add to queue',
            'Add to playlist',
            'Transfer to device',
            'More',
          ],
          <String>[],
        ),
        (
          'Indonesian, 1280',
          'id',
          1060.0,
          3,
          ['Putar selanjutnya', 'Tambah ke antrean', 'Tambah ke playlist'],
          ['Transfer ke perangkat', 'Lainnya'],
        ),
        (
          'Indonesian, 1280, a three-digit count',
          'id',
          1060.0,
          120,
          ['Putar selanjutnya', 'Tambah ke antrean', 'Tambah ke playlist'],
          ['Transfer ke perangkat', 'Lainnya'],
        ),
        (
          'German, 1280',
          'de',
          1060.0,
          3,
          ['Als Nächstes spielen', 'Zur Warteschlange hinzufügen'],
          ['Zur Playlist hinzufügen', 'Transfer to device', 'Mehr'],
        ),
        (
          'English, 800 x 600',
          'en',
          704.0,
          3,
          ['Play next'],
          ['Add to queue', 'Add to playlist', 'Transfer to device', 'More'],
        ),
      ]) {
        testWidgets('$name: labels on ${labels.length}, icons on '
            '${icons.length}', (tester) async {
          computer(tester, width: width);
          await tester.pumpWidget(
            _app(
              _libraryBar(count: count),
              locale: Locale(locale),
              fontFamily: family,
            ),
          );
          await tester.pumpAndSettle();
          final line = find.byType(DesktopSelectionLine);
          final named = <String, double>{};
          for (final label in labels) {
            expect(_inBar(label), findsOneWidget, reason: label);
            named[label] = tester.getCenter(_inBar(label)).dx;
          }
          for (final label in icons) {
            expect(_inBar(label), findsNothing, reason: label);
            final icon = find.descendant(
              of: line,
              matching: findByTooltip(label),
            );
            expect(icon, findsOneWidget, reason: label);
            named[label] = tester.getCenter(icon).dx;
          }
          // In the line's order: the labelled ones lead.
          final xs = [
            for (final label in [...labels, ...icons]) named[label]!,
          ];
          expect(xs, orderedEquals([...xs]..sort()));
          expect(tester.takeException(), isNull);
        });
      }
    });

    for (final (look, desktop, mornye) in [
      ('a wide tablet', false, false),
      ('the Mornye computer', true, true),
    ]) {
      testWidgets('$look keeps its bar', (tester) async {
        computer(tester);
        debugDesktopPlatformOverride = desktop;
        await tester.pumpWidget(_app(_libraryBar(), mornye: mornye));
        await tester.pumpAndSettle();
        expect(find.byType(DesktopSelectionLine), findsNothing);
        if (mornye) {
          expect(find.byType(MornyeSelectionLine), findsOneWidget);
        } else {
          expect(find.byType(FloatingChromeSurface), findsOneWidget);
          expect(_inBar('Re-enrich'), findsNothing);
        }
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('Mornye has its own bar of actions and a round bin', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(_app(_libraryBar(), mornye: true));
    await tester.pumpAndSettle();
    expect(find.byType(MornyeSelectionBar), findsOneWidget);
    expect(findByTooltip('Delete'), findsOneWidget);
    expect(find.text('Convert Format'), findsNothing);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('Convert Format'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
