import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_search_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/mornye_library_artists_screen.dart';
import 'package:mornye/screens/mornye_library_screen.dart';
import 'package:mornye/services/album_completeness.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/desktop/desktop_album_grid.dart';
import 'package:mornye/widgets/desktop/hover_play_button.dart';
import 'package:mornye/widgets/library_search_results.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/empty_library_lyrics.dart';
import 'support/tooltip_finder.dart';

class _Settings extends SettingsNotifier {
  _Settings([this.initial = const AppSettings(localLibraryEnabled: false)]);

  final AppSettings initial;

  @override
  AppSettings build() => initial;
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _Scanning extends LocalLibraryNotifier {
  @override
  LocalLibraryState build() => LocalLibraryState(isScanning: true);
}

LibraryBrowseEntry _album(int index) => LibraryBrowseEntry(
  source: 'downloaded',
  key: 'album-$index',
  name: 'Album $index',
  artist: 'Artist $index',
  samplePath: '',
  trackCount: 1,
);

void main() {
  for (final desktop in [false, true]) {
    for (final newest in [false, true]) {
      testWidgets('album year sort applies and survives reopening '
          '(desktop: $desktop, newest: $newest)', (tester) async {
        SharedPreferences.setMockInitialValues({});
        final preferences = await SharedPreferences.getInstance();
        debugDesktopPlatformOverride = desktop;
        addTearDown(() => debugDesktopPlatformOverride = null);
        tester.view.physicalSize = desktop
            ? const Size(1200, 900)
            : const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final requests = <LibraryBrowseRequest>[];
        Future<void> pumpAlbums() async {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                settingsProvider.overrideWith(
                  () => _Settings(loadBootstrapSettings(preferences)),
                ),
                downloadHistoryProvider.overrideWith(_History.new),
                libraryBrowsePageLoaderProvider.overrideWithValue((page) async {
                  requests.add(page.browse);
                  return LibraryBrowsePage([_album(0)]);
                }),
              ],
              child: MaterialApp(
                theme: MornyeTheme.build(Brightness.light),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: Scaffold(
                  body: MornyeLibraryScreen(
                    page: MornyeLibraryPage.albums,
                    onOpenSection: (_) {},
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        await pumpAlbums();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(MornyeLibraryScreen)),
        );
        await tester.tap(findByTooltip(l10n.searchSortTitle));
        await tester.pumpAndSettle();
        await tester.tap(
          find.text(
            newest
                ? l10n.libraryFilterSortYearDesc
                : l10n.libraryFilterSortYearAsc,
          ),
        );
        await tester.pumpAndSettle();
        final mode = newest ? 'year-desc' : 'year-asc';
        expect(requests.last.sort, mode);
        expect(loadBootstrapSettings(preferences).libraryAlbumSortMode, mode);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await pumpAlbums();
        expect(requests.last.sort, mode);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets(
    'Mornye albums filter incomplete and unknown tags without losing search',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final requests = <LibraryBrowseRequest>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_Settings.new),
            downloadHistoryProvider.overrideWith(_History.new),
            libraryBrowsePageLoaderProvider.overrideWithValue((page) async {
              final request = page.browse;
              requests.add(request);
              final filter = request.completeness;
              return LibraryBrowsePage([
                LibraryBrowseEntry.fromRow({
                  'queue_source': 'downloaded',
                  'album_key': 'album',
                  'album_name': filter == unknownAlbumCompletenessFilter
                      ? 'Unknown'
                      : 'Album',
                  'artist_name': 'Artist',
                  'track_count': 8,
                  if (filter != null) ...{
                    'album_completeness': filter == incompleteAlbumFilter
                        ? 'incomplete'
                        : 'unknown',
                    'album_present_tracks': 8,
                    'album_expected_tracks': filter == incompleteAlbumFilter
                        ? 12
                        : null,
                  },
                }, isArtist: false),
              ]);
            }),
          ],
          child: MaterialApp(
            theme: MornyeTheme.build(Brightness.dark),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: MornyeLibraryScreen(
                page: MornyeLibraryPage.albums,
                onOpenSection: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(findByTooltip('Filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Incomplete albums'));
      await tester.pumpAndSettle();
      expect(requests.last.completeness, incompleteAlbumFilter);
      expect(find.text('8/12'), findsOneWidget);
      expect(findByTooltip('8/12 songs · 4 missing'), findsOneWidget);
      await tester.tap(findByTooltip('Search your library'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'My album');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(requests.last.search, 'My album');
      expect(requests.last.completeness, incompleteAlbumFilter);
      await tester.tap(findByTooltip('Filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Album completeness unknown'));
      await tester.pumpAndSettle();
      expect(requests.last.completeness, unknownAlbumCompletenessFilter);
      expect(find.text('?'), findsOneWidget);
      await tester.tap(findByTooltip('Filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(requests.last.completeness, isNull);
      expect(find.text('?'), findsNothing);
      expect(find.text('8/12'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('an artist row has a gray arrow and a line under its name', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          downloadHistoryProvider.overrideWith(_History.new),
          libraryBrowsePageLoaderProvider.overrideWithValue(
            (_) async => LibraryBrowsePage([_album(0), _album(1)]),
          ),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MornyeLibraryScreen(
              page: MornyeLibraryPage.artists,
              onOpenSection: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final rows = find.byKey(const ValueKey('artist-rows'));
    final arrow = find.descendant(of: rows, matching: find.byType(RowChevron));
    final icon = tester.widget<Icon>(
      find.descendant(of: arrow.first, matching: find.byType(Icon)),
    );
    final colors = Theme.of(tester.element(arrow.first)).colorScheme;
    // As faint as the Library root's own arrows.
    expect(icon.color, colors.onSurfaceVariant.withValues(alpha: 0.6));
    // A line parts the names of one letter, none ends it.
    final lines = find.descendant(
      of: rows,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is ColoredBox &&
            widget.color == colors.onSurface.withValues(alpha: 0.16),
      ),
    );
    expect(lines, findsOneWidget);
    expect(
      tester.getTopLeft(lines).dx,
      tester.getTopLeft(find.text('Artist 0')).dx,
    );
  });

  testWidgets('an empty overview says a first scan is running', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          downloadHistoryProvider.overrideWith(_History.new),
          localLibraryProvider.overrideWith(_Scanning.new),
          libraryBrowsePageLoaderProvider.overrideWithValue(
            (page) async => const LibraryBrowsePage([]),
          ),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: MornyeLibraryScreen(onOpenSection: (_) {})),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Scanning...'), findsOneWidget);
    expect(find.text('Your music will appear here'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('albums fade in with no loading mark, the search field opens '
      'its room and typing keeps the last albums', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          downloadHistoryProvider.overrideWith(_History.new),
          libraryBrowsePageLoaderProvider.overrideWithValue((page) async {
            await Future<void>.delayed(const Duration(milliseconds: 80));
            return LibraryBrowsePage([
              _album(page.browse.search.isEmpty ? 0 : 1),
            ]);
          }),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MornyeLibraryScreen(
              page: MornyeLibraryPage.albums,
              onOpenSection: (_) {},
            ),
          ),
        ),
      ),
    );
    double strength(Finder finder) {
      var value = 1.0;
      tester.element(finder).visitAncestorElements((element) {
        final widget = element.widget;
        if (widget is SliverFadeTransition) value *= widget.opacity.value;
        return true;
      });
      return value;
    }

    final album = find.text('Album 0');
    final shown = <double>{};
    for (var i = 0; i < 40; i++) {
      final mark = find.byType(AppLoadingIndicator);
      if (mark.evaluate().isNotEmpty) expect(strength(mark), 0);
      if (album.evaluate().isNotEmpty) shown.add(strength(album));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(shown.length, greaterThan(4));
    expect(shown.last, 1);

    final rest = tester.getTopLeft(album).dy;
    await tester.tap(findByTooltip('Search your library'));
    final tops = <double>{};
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      tops.add(tester.getTopLeft(album).dy);
    }
    expect(tops.last, greaterThan(rest + 40));
    expect(tops.length, greaterThan(4));

    await tester.enterText(find.byType(TextField), 'other');
    for (var i = 0; i < 60 && album.evaluate().isNotEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.text('Album 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('hiding the search field ends the search', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final requests = <LibraryBrowseRequest>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          downloadHistoryProvider.overrideWith(_History.new),
          libraryBrowsePageLoaderProvider.overrideWithValue((page) async {
            requests.add(page.browse);
            return LibraryBrowsePage([
              if (page.browse.search.isEmpty) _album(0),
            ]);
          }),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MornyeLibraryScreen(
              page: MornyeLibraryPage.albums,
              onOpenSection: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(findByTooltip('Search your library'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'My album');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(requests.last.search, 'My album');
    expect(find.text('Album 0'), findsNothing);
    expect(find.text('Nothing matches'), findsOneWidget);
    expect(find.text('Try another keyword'), findsOneWidget);
    expect(find.text('Your music will appear here'), findsNothing);

    await tester.tap(findByTooltip('Search your library'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Album 0'), findsOneWidget);
    await tester.tap(findByTooltip('Search your library'));
    await tester.pumpAndSettle();
    expect(find.text('My album'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop keeps the search field in the toolbar, unfocused', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final requests = <LibraryBrowseRequest>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          downloadHistoryProvider.overrideWith(_History.new),
          libraryBrowsePageLoaderProvider.overrideWithValue((page) async {
            requests.add(page.browse);
            return LibraryBrowsePage([
              if (page.browse.search.isEmpty) _album(0),
            ]);
          }),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MornyeLibraryScreen(
              page: MornyeLibraryPage.albums,
              onOpenSection: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('library-toolbar-search'));
    expect(field, findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.getSize(field).height, AppSearchField.compactHeight);
    // No button to press first, and no second field under the header.
    expect(findByTooltip('Search your library'), findsNothing);
    // Focus stays out of the field, so one-key shortcuts keep working.
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isFalse,
    );

    await tester.enterText(find.byType(TextField), 'My album');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(requests.last.search, 'My album');
    expect(find.text('Album 0'), findsNothing);
    expect(field, findsOneWidget);

    await tester.enterText(find.byType(TextField), '');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('Album 0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop Recently Added heads albums by when they were added', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = const Size(1400, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final lastYear = now.subtract(const Duration(days: 500));
    LibraryBrowseEntry added(int index, DateTime? at) => LibraryBrowseEntry(
      source: 'downloaded',
      key: 'album-$index',
      name: 'Album $index',
      artist: 'Artist $index',
      samplePath: '',
      trackCount: 1,
      addedAt: at,
    );
    final requests = <LibraryBrowseRequest>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          downloadHistoryProvider.overrideWith(_History.new),
          libraryBrowsePageLoaderProvider.overrideWithValue((page) async {
            requests.add(page.browse);
            return LibraryBrowsePage([
              added(0, now.subtract(const Duration(days: 2))),
              added(1, now.subtract(const Duration(days: 3))),
              added(2, now.subtract(const Duration(days: 70))),
              // An unknown time stays with the albums before it.
              added(3, null),
              added(4, lastYear),
            ]);
          }),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MornyeLibraryScreen(
              page: MornyeLibraryPage.recent,
              onOpenSection: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(requests.last.sort, 'latest');
    // Its order is fixed, so only the filter stands beside the field.
    expect(find.byIcon(Icons.sort), findsNothing);
    expect(find.text('Find in Recently Added'), findsOneWidget);
    // The first period names the toolbar; the others head their covers.
    expect(find.text('This Month'), findsOneWidget);
    expect(find.text('Last 3 Months'), findsOneWidget);
    expect(find.text('${lastYear.year}', skipOffstage: false), findsOneWidget);
    final heading = tester.getTopLeft(find.text('Last 3 Months'));
    expect(
      heading.dy,
      greaterThan(tester.getBottomLeft(find.text('Artist 1')).dy),
    );
    expect(
      tester.getTopLeft(find.text('Album 3')).dy,
      tester.getTopLeft(find.text('Album 2')).dy,
    );

    // The toolbar names the period whose heading scrolled under it, as soon
    // as one scroll carries the heading there.
    final position = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    // Only the toolbar title changes when we cross a period boundary.
    final tiles = find
        .byType(DesktopAlbumTile, skipOffstage: false)
        .evaluate()
        .toSet();
    expect(tiles, isNotEmpty);
    var tileRebuilds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (tiles.contains(element)) tileRebuilds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);
    position.jumpTo(heading.dy - 50);
    await tester.pumpAndSettle();
    expect(find.text('This Month'), findsNothing);
    expect(find.text('Last 3 Months'), findsWidgets);

    position.jumpTo(heading.dy - 54);
    await tester.pumpAndSettle();
    expect(find.text('This Month'), findsOneWidget);
    expect(tileRebuilds, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a desktop album menu offers Share; songs it cannot read '
      'leave out the queue actions', (tester) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          downloadHistoryProvider.overrideWith(_History.new),
          libraryBrowsePageLoaderProvider.overrideWithValue(
            (page) async => LibraryBrowsePage([_album(0), _album(1)]),
          ),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MornyeLibraryScreen(
              page: MornyeLibraryPage.albums,
              onOpenSection: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(LibraryBrowseArtwork).first),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    // The menu waits a moment for whether the album misses songs.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    for (final label in ['Open', 'Play', 'Pin to Home', 'Share']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    // A downloaded album's songs are not loaded for a menu.
    for (final label in ['Shuffle', 'Play next', 'Add to queue']) {
      expect(find.text(label), findsNothing, reason: label);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop rings a held cover on release, not on press', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          downloadHistoryProvider.overrideWith(_History.new),
          libraryBrowsePageLoaderProvider.overrideWithValue(
            (page) async => LibraryBrowsePage([_album(0), _album(1)]),
          ),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MornyeLibraryScreen(
              page: MornyeLibraryPage.albums,
              onOpenSection: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final ring = find.byWidgetPredicate(
      (widget) =>
          widget is DecoratedBox &&
          widget.decoration is BoxDecoration &&
          (widget.decoration as BoxDecoration).border is Border &&
          ((widget.decoration as BoxDecoration).border! as Border).top.width ==
              4,
    );
    final cover = tester.getCenter(find.byType(LibraryBrowseArtwork).first);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(cover);
    await tester.pump();
    // Hovering adds nothing over the cover.
    expect(find.byType(DesktopHoverPlayButton), findsNothing);

    await mouse.down(cover);
    await tester.pump(const Duration(milliseconds: 100));
    expect(ring, findsNothing);
    await tester.pump(kLongPressTimeout);
    expect(ring, findsNothing);
    await mouse.up();
    await tester.pumpAndSettle();
    expect(ring, findsOneWidget);
    // A held press does not open the album.
    expect(find.text('Album 0').hitTestable(), findsOneWidget);

    await tester.tapAt(const Offset(1100, 800), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(ring, findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets('Library separates browsing and downloads ($brightness)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final opened = <String>[];
      final requests = <LibraryBrowseRequest>[];
      final searches = <LibrarySearchRequest>[];
      final queue = DownloadQueueLookup.fromItems([
        for (final status in [DownloadStatus.queued, DownloadStatus.completed])
          DownloadItem(
            id: status.name,
            service: 'example',
            status: status,
            createdAt: DateTime(2026),
            track: Track(
              id: status.name,
              name: 'Track',
              artistName: 'Artist',
              albumName: 'Album',
              duration: 100,
            ),
          ),
      ]);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            downloadQueueLookupProvider.overrideWithValue(queue),
            settingsProvider.overrideWith(_Settings.new),
            downloadHistoryProvider.overrideWith(_History.new),
            libraryBrowsePageLoaderProvider.overrideWithValue((page) async {
              final request = page.browse;
              requests.add(request);
              return LibraryBrowsePage([_album(0), _album(1)]);
            }),
            ...emptyLibraryLyrics,
            librarySearchProvider.overrideWith((ref, request) async {
              searches.add(request);
              return [];
            }),
            libraryTypoSearchProvider.overrideWith((ref, request) async => []),
          ],
          child: MaterialApp(
            theme: MornyeTheme.build(brightness),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: MornyeLibraryScreen(onOpenSection: opened.add),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Recently Added'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('Playlists'), findsOneWidget);
      expect(find.text('Songs'), findsOneWidget);
      final grid = tester.widget<SliverGrid>(find.byType(SliverGrid));
      expect(
        (grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount,
        2,
      );
      await tester.tap(find.text('Downloads'));
      await tester.tap(find.text('Songs'));
      await tester.tap(find.text('Playlists'));
      expect(opened, ['downloads', 'all', 'playlists']);

      await tester.tap(findByTooltip('Search your library'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'green lilac');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(searches, hasLength(4));
      expect(find.byType(TextField), findsOneWidget);
      await tester.tap(findByTooltip('Clear'));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Artists'));
      await tester.pumpAndSettle();
      expect(requests.last.artists, isTrue);
      expect(find.byType(MornyeLibraryArtistsScreen), findsOneWidget);
      expect(find.text('Artist 0'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('albums go on where a page fits a large window', (tester) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = const Size(2600, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final offsets = <int>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          downloadHistoryProvider.overrideWith(_History.new),
          libraryBrowsePageLoaderProvider.overrideWithValue((page) async {
            offsets.add(page.offset);
            return LibraryBrowsePage([
              for (var i = page.offset; i < page.offset + 40 && i < 70; i++)
                _album(i),
            ]);
          }),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MornyeLibraryScreen(
              page: MornyeLibraryPage.albums,
              onOpenSection: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(offsets, [0, 40]);
    await tester.pumpWidget(const SizedBox());
    debugDesktopPlatformOverride = null;
  });

  testWidgets('Library search is local and album pages load on scroll', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final requests = <LibraryBrowseRequest>[];
    final offsets = <int>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          downloadHistoryProvider.overrideWith(_History.new),
          libraryBrowsePageLoaderProvider.overrideWithValue((page) async {
            final request = page.browse;
            requests.add(request);
            offsets.add(page.offset);
            return LibraryBrowsePage(
              List.generate(request.limit, (i) => _album(page.offset + i)),
            );
          }),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MornyeLibraryScreen(
              page: MornyeLibraryPage.albums,
              onOpenSection: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final covers = find.byType(LibraryBrowseArtwork);
    final cover = tester.widget<LibraryBrowseArtwork>(covers.first);
    expect(cover.localCacheExtent, tester.getSize(covers.first).width.ceil());
    final scroll = tester.widget<CustomScrollView>(
      find.byType(CustomScrollView),
    );
    scroll.controller!.jumpTo(scroll.controller!.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(requests.last.limit, 40);
    expect(offsets, [0, 40]);
    expect(
      tester
          .widget<SliverGrid>(find.byType(SliverGrid))
          .delegate
          .estimatedChildCount,
      80,
    );
    scroll.controller!.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.tap(findByTooltip('Search your library'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    // The field scrolls with the page over its plain background.
    expect(
      find.descendant(
        of: find.byType(AppSearchField),
        matching: find.byType(BackdropFilter),
      ),
      findsNothing,
    );
    await tester.enterText(find.byType(TextField), 'My album');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(requests.last.search, 'My album');
    expect(requests.last.limit, 40);
    expect(offsets.last, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a song from the Library search plays on in the Songs sort', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            () => _Settings(
              const AppSettings(
                localLibraryEnabled: true,
                historySortMode: 'oldest',
              ),
            ),
          ),
          downloadHistoryProvider.overrideWith(_History.new),
          libraryBrowsePageLoaderProvider.overrideWithValue(
            (page) async => const LibraryBrowsePage([]),
          ),
          ...emptyLibraryLyrics,
          librarySearchProvider.overrideWith((ref, request) async => []),
          libraryTypoSearchProvider.overrideWith((ref, request) async => []),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: MornyeLibraryScreen(onOpenSection: (_) {})),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(findByTooltip('Search your library'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'green lilac');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    // The overview has no filters of its own; the Songs page's last only
    // while that page is open.
    expect(
      tester
          .widget<LibrarySearchResults>(find.byType(LibrarySearchResults))
          .songList,
      (
        filterMode: 'all',
        sortMode: 'oldest',
        source: null,
        quality: null,
        format: null,
        metadata: null,
        includeLocal: true,
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
