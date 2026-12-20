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
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart'
    show FloatingChromeSurface;
import 'package:mornye/widgets/destructive_selection_button.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_icon_button.dart';
import 'package:mornye/widgets/library_selection_playback_actions.dart';
import 'package:mornye/widgets/library_track_selection_bar.dart';
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';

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
}) => ProviderScope(
  overrides: [
    musicPlayerControllerProvider.overrideWithValue(_Controller()),
    if (settings != null) initialSettingsProvider.overrideWithValue(settings),
  ],
  child: MaterialApp(
    theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: SelectionOverlayHost(
      bottomBarKey: chromeKey,
      child: Scaffold(
        body: _Shows(bar: bar),
        bottomNavigationBar: chromeKey == null
            ? null
            : SizedBox(key: chromeKey, height: 150),
      ),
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
}) => LibraryTrackSelectionBar(
  selectedCount: count,
  allSelected: false,
  onClose: () {},
  onToggleSelectAll: () {},
  bottomPadding: 0,
  onReEnrich: () {},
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
    expect(find.text('Tap tracks to select'), findsNothing);
    expect(find.text('Edit Metadata'), findsNothing);

    await tester.tap(findByTooltip('More'));
    await tester.pumpAndSettle();
    // The sheet's title carries the count; its rows do not repeat it.
    expect(find.text('3 selected'), findsOneWidget);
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
    // Play is not offered here; Delete ends the bar in its own colour.
    final labels = ['Convert Format', 'Re-enrich', 'Delete', 'More'];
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
      'Add to queue',
      'Add to playlist',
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
    final customize = find.byKey(const ValueKey('selection-buttons-customize'));
    expect(find.text('Customize buttons'), findsOneWidget);
    // Its own group, after the actions and Delete.
    expect(
      tester.getTopLeft(customize).dy,
      greaterThan(tester.getTopLeft(find.text('Delete')).dy),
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
      matching: find.byType(ListTile),
    );
    expect(tester.widget<ListTile>(row).enabled, isFalse);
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
    expect(_inBar('Tap tracks to select'), findsOneWidget);
    expect(findByTooltip('More'), findsNothing);
  });

  testWidgets('a Material computer shows the same bar at a readable width', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(_libraryBar()));
    await tester.pumpAndSettle();

    expect(find.byType(SelectionActionGrid), findsNothing);
    for (final label in ['Play next', 'Add to queue', 'Add to playlist']) {
      expect(_inBar(label), findsOneWidget);
    }
    expect(findByTooltip('More'), findsOneWidget);
    final bar = tester.getRect(find.byType(FloatingChromeSurface));
    expect(bar.width, lessThanOrEqualTo(640));
    expect(bar.center.dx, closeTo(640, 1));
  });

  testWidgets('Mornye keeps its panel', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app(_libraryBar(), mornye: true));
    await tester.pumpAndSettle();
    expect(find.text('Edit Metadata'), findsOneWidget);
    expect(find.text('Delete 3 tracks'), findsOneWidget);
    expect(find.text('Convert 3 tracks'), findsOneWidget);
    expect(findByTooltip('More'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
