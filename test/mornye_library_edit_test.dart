import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_layout.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/mornye_library_screen.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/library_search_results.dart';
import 'package:mornye/widgets/mornye_tablet_scope.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/pump_frames.dart';
import 'support/tooltip_finder.dart';

class _Settings extends SettingsNotifier {
  _Settings(this.initial);

  final AppSettings initial;

  @override
  AppSettings build() => initial;
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

const _labels = [
  'Playlists',
  'Artists',
  'Albums',
  'Songs',
  'Genres',
  'Folders',
  'Downloads',
];

Future<SharedPreferences> _pump(
  WidgetTester tester, {
  LibraryLayout layout = const LibraryLayout(),
  bool reduceMotion = false,
  double textScale = 1,
  List<String>? opened,
  bool? besideSidebar,
}) async {
  SharedPreferences.setMockInitialValues({});
  final preferences = await SharedPreferences.getInstance();
  tester.view.physicalSize = besideSidebar == null
      ? const Size(390, 844)
      : const Size(995, 695);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          () => _Settings(
            AppSettings(localLibraryEnabled: false, libraryLayout: layout),
          ),
        ),
        downloadHistoryProvider.overrideWith(_History.new),
        libraryBrowsePageLoaderProvider.overrideWithValue(
          (page) async => const LibraryBrowsePage([
            LibraryBrowseEntry(
              source: 'downloaded',
              key: 'album-0',
              name: 'Album 0',
              artist: 'Artist 0',
              samplePath: '',
              trackCount: 1,
            ),
          ]),
        ),
      ],
      child: MaterialApp(
        theme: MornyeTheme.build(Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reduceMotion,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: Scaffold(
          body: besideSidebar == null
              ? MornyeLibraryScreen(onOpenSection: (opened ?? []).add)
              : MornyeTabletScope(
                  width: 1194,
                  barWidth: besideSidebar ? null : 400,
                  rootInset: 0,
                  besideSidebar: besideSidebar,
                  child: MornyeLibraryScreen(onOpenSection: (opened ?? []).add),
                ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return preferences;
}

LibraryLayout _saved(SharedPreferences preferences) =>
    loadBootstrapSettings(preferences).libraryLayout;

Future<void> _edit(WidgetTester tester) async {
  await tester.tap(findByTooltip('Edit Library'));
  await tester.pumpAndSettle();
}

Future<void> _done(WidgetTester tester) async {
  await tester.tap(findByTooltip('Done'));
  await tester.pumpAndSettle();
}

/// The section labels on the page, from the top.
List<String> _visibleOrder(WidgetTester tester) {
  final shown = [
    for (final label in _labels)
      if (find.text(label).evaluate().isNotEmpty) label,
  ];
  shown.sort(
    (a, b) => tester
        .getTopLeft(find.text(a))
        .dy
        .compareTo(tester.getTopLeft(find.text(b)).dy),
  );
  return shown;
}

void main() {
  group('LibraryLayout', () {
    test('ignores unknown names and adds new sections at the end', () {
      final layout = LibraryLayout.fromJson({
        'order': ['songs', 'later', 'artists', 'songs', 7],
        'hidden': ['albums', 'later'],
      });
      expect(layout.sections, [
        LibrarySection.songs,
        LibrarySection.artists,
        LibrarySection.playlists,
        LibrarySection.albums,
        LibrarySection.genres,
        LibrarySection.folders,
        LibrarySection.downloads,
      ]);
      expect(layout.shows(LibrarySection.albums), isFalse);
      expect(layout.shownSections, isNot(contains(LibrarySection.albums)));
    });

    test('ships every section in order and survives the settings', () {
      expect(const LibraryLayout().shownSections, LibrarySection.values);
      expect(libraryLayoutFromJson('unreadable'), const LibraryLayout());
      final layout = const LibraryLayout()
          .withOrder([LibrarySection.downloads, LibrarySection.playlists])
          .withVisible(LibrarySection.genres, false);
      expect(
        AppSettings.fromJson(
          AppSettings(libraryLayout: layout).toJson(),
        ).libraryLayout,
        layout,
      );
      expect(
        LibraryLayout.fromJson({
          'hidden': [for (final section in LibrarySection.values) section.name],
        }).shownSections,
        LibrarySection.values,
      );
    });
  });

  testWidgets('the header holds Search and Edit, and Downloads is a row', (
    tester,
  ) async {
    final opened = <String>[];
    await _pump(tester, opened: opened);
    expect(findByTooltip('Search your library'), findsOneWidget);
    expect(findByTooltip('Edit Library'), findsOneWidget);
    expect(findByTooltip('Done'), findsNothing);
    expect(find.text('Open audio'), findsOneWidget);
    expect(_visibleOrder(tester), _labels);
    // The capsule and the avatar sit on the large title's line.
    final title = tester.getCenter(find.text('Library').first).dy;
    expect(
      (tester.getCenter(findByTooltip('Edit Library')).dy - title).abs(),
      lessThan(12),
    );
    await tester.tap(find.text('Downloads'));
    expect(opened, ['downloads']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tablet has the sections in two columns under its tabs', (
    tester,
  ) async {
    final opened = <String>[];
    await _pump(tester, besideSidebar: false, opened: opened);
    Offset at(String label) => tester.getTopLeft(find.text(label));
    expect(at('Artists').dy, at('Playlists').dy);
    expect(at('Artists').dx, greaterThan(995 / 2));
    expect(at('Songs').dy, at('Albums').dy);
    expect(at('Albums').dy, greaterThan(at('Playlists').dy));

    await tester.tap(find.text('Songs'));
    expect(opened, ['all']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('beside the sidebar the page holds only what is new', (
    tester,
  ) async {
    await _pump(tester, besideSidebar: true);
    for (final label in _labels) {
      expect(find.text(label), findsNothing);
    }
    expect(find.text('Recently Added'), findsOneWidget);
    expect(find.text('Album 0'), findsOneWidget);
    expect(findByTooltip('Edit Library'), findsNothing);
    expect(findByTooltip('Open audio'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('closing the search brings the whole Library back', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(findByTooltip('Search your library'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'zzz');
    await pumpFrames(tester);
    expect(find.byType(LibrarySearchResults), findsOneWidget);

    await tester.tap(findByTooltip('Search your library'));
    await pumpFrames(tester);
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(LibrarySearchResults), findsNothing);
    expect(_visibleOrder(tester), _labels);
    expect(tester.takeException(), isNull);
  });

  testWidgets('editing lists every section and Done hides unchecked ones', (
    tester,
  ) async {
    final preferences = await _pump(
      tester,
      layout: const LibraryLayout(hidden: {'folders'}),
    );
    expect(find.text('Folders'), findsNothing);
    expect(find.text('Recently Added'), findsOneWidget);

    await _edit(tester);
    expect(findByTooltip('Done'), findsOneWidget);
    expect(findByTooltip('Edit Library'), findsNothing);
    expect(find.text('Recently Added'), findsNothing);
    expect(_visibleOrder(tester), _labels);
    expect(
      find.byIcon(CupertinoIcons.line_horizontal_3),
      findsNWidgets(_labels.length),
    );

    // A tap toggles instead of opening the section.
    await tester.tap(find.text('Genres'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Folders'));
    await tester.pumpAndSettle();
    expect(find.text('Genres'), findsOneWidget);
    expect(_saved(preferences).hidden, {'genres'});

    await _done(tester);
    expect(find.text('Genres'), findsNothing);
    expect(find.text('Folders'), findsOneWidget);
    expect(find.text('Recently Added'), findsOneWidget);
    expect(findByTooltip('Edit Library'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the last checked section stays checked', (tester) async {
    await _pump(
      tester,
      layout: LibraryLayout(
        hidden: {
          for (final section in LibrarySection.values)
            if (section != LibrarySection.songs) section.name,
        },
      ),
    );
    expect(_visibleOrder(tester), ['Songs']);
    await _edit(tester);
    await tester.tap(find.text('Songs'));
    await tester.pumpAndSettle();
    final settings = ProviderScope.containerOf(
      tester.element(find.byType(MornyeLibraryScreen)),
    ).read(settingsProvider);
    expect(settings.libraryLayout.shows(LibrarySection.songs), isTrue);
    await _done(tester);
    expect(_visibleOrder(tester), ['Songs']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dragging a handle reorders and the order is kept', (
    tester,
  ) async {
    final preferences = await _pump(tester);
    await _edit(tester);
    final handle = find.byIcon(CupertinoIcons.line_horizontal_3).at(3);
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump();
    final target = tester.getTopLeft(find.text('Playlists')).dy - 20;
    const steps = 10;
    final distance = target - tester.getCenter(handle).dy;
    for (var i = 0; i < steps; i++) {
      await gesture.moveBy(Offset(0, distance / steps));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_saved(preferences).sections.first, LibrarySection.songs);
    expect(_visibleOrder(tester).first, 'Songs');

    await _done(tester);
    expect(_visibleOrder(tester), [
      'Songs',
      'Playlists',
      'Artists',
      'Albums',
      'Genres',
      'Folders',
      'Downloads',
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('back while editing leaves editing and keeps the page', (
    tester,
  ) async {
    final preferences = await _pump(tester);
    await _edit(tester);
    await tester.tap(find.text('Albums'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(MornyeLibraryScreen), findsOneWidget);
    expect(findByTooltip('Edit Library'), findsOneWidget);
    expect(find.text('Albums'), findsNothing);
    expect(_saved(preferences).hidden, {'albums'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('large text fits at rest and while editing', (tester) async {
    await _pump(tester, textScale: 2);
    await _edit(tester);
    expect(findByTooltip('Done'), findsOneWidget);
    await _done(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with reduced motion editing switches in place', (tester) async {
    await _pump(tester, reduceMotion: true);
    await tester.tap(findByTooltip('Edit Library'));
    await tester.pump();
    expect(findByTooltip('Done'), findsOneWidget);
    expect(findByTooltip('Edit Library'), findsNothing);
    expect(find.text('Recently Added'), findsNothing);
    await tester.tap(findByTooltip('Done'));
    await tester.pump();
    expect(findByTooltip('Edit Library'), findsOneWidget);
    expect(find.text('Recently Added'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
