import 'package:audio_service/audio_service.dart' hide PlaybackState;
import 'package:audio_service/audio_service.dart' as service;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_search_provider.dart';
import 'package:mornye/providers/library_song_reads.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/track_provider.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/screens/tv/tv_collection_page.dart';
import 'package:mornye/screens/tv/tv_search_pad.dart';
import 'package:mornye/screens/tv/tv_search_page.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_search.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/widgets/tv/tv_room_shell.dart';
import 'package:mornye/widgets/tv_navigation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/library_playback_recorder.dart';
import 'support/search_results_fixture.dart';

LibrarySearchHit _hit(
  LibrarySearchKind kind,
  String title, {
  String artist = 'Aurora Lane',
}) => LibrarySearchHit(
  kind: kind,
  id: title,
  title: title,
  artist: artist,
  source: kind == LibrarySearchKind.artists ? '' : 'local',
);

final _library = [
  _hit(LibrarySearchKind.artists, 'Paper Lanterns', artist: ''),
  _hit(LibrarySearchKind.albums, 'Paper Moons'),
  _hit(LibrarySearchKind.songs, 'Blue Paper'),
  _hit(LibrarySearchKind.songs, 'Paper Boats'),
];

UnifiedLibraryItem _song(String title) => UnifiedLibraryItem.fromLocalLibrary(
  LocalLibraryItem(
    id: title,
    trackName: title,
    artistName: 'Aurora Lane',
    albumName: 'Paper Moons',
    filePath: '/music/$title.flac',
    duration: 204,
    scannedAt: DateTime(2026),
  ),
);

class _Player implements MusicPlayerController {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Recents extends RecentAccessNotifier {
  _Recents(this.items);

  final List<RecentAccessItem> items;

  @override
  RecentAccessState build() => RecentAccessState(items: items, isLoaded: true);
}

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);
}

class _Explore extends ExploreNotifier {
  @override
  ExploreState build() => const ExploreState();

  @override
  Future<void> fetchHomeFeed({bool forceRefresh = false}) async {}
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

/// Remembers the words the online search was asked for.
class _OnlineResults extends SearchFixtureResults {
  final searched = <String>[];

  @override
  Future<void> customSearch(
    String extensionId,
    String query, {
    Map<String, dynamic>? options,
    String? selectedFilter,
    bool allowVerificationRetry = true,
  }) {
    searched.add(query);
    return super.customSearch(
      extensionId,
      query,
      options: options,
      selectedFilter: selectedFilter,
      allowVerificationRetry: allowVerificationRetry,
    );
  }
}

void main() {
  late LibraryPlaybackRecorder playback;
  late _OnlineResults online;
  late List<String> asked;

  setUp(() {
    debugAndroidTvOverride = true;
    playback = LibraryPlaybackRecorder();
    online = _OnlineResults();
    asked = [];
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => debugAndroidTvOverride = null);

  Future<void> settle(WidgetTester tester) async {
    for (var frame = 0; frame < 8; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pumpSearch(
    WidgetTester tester, {
    List<RecentAccessItem> recents = const [],
  }) async {
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final owner = Object();
    const tabs = [ShellTab.home, ShellTab.library, ShellTab.search];
    ShellNavigationService.syncState(currentTabIndex: 2, tabs: tabs);
    ShellNavigationService.registerTabSelectionHandler(
      owner: owner,
      handler: (_) =>
          ShellNavigationService.syncState(currentTabIndex: 2, tabs: tabs),
    );
    addTearDown(
      () => ShellNavigationService.unregisterTabSelectionHandler(owner),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            () => FixedSettingsNotifier(
              const AppSettings(
                searchProvider: 'example',
                hasSearchedBefore: true,
              ),
            ),
          ),
          extensionProvider.overrideWith(SearchFixtureExtensions.new),
          exploreProvider.overrideWith(_Explore.new),
          downloadHistoryProvider.overrideWith(_History.new),
          downloadHistoryBatchExistsProvider.overrideWith(
            (ref, request) async => const <String>{},
          ),
          trackProvider.overrideWith(() => online),
          musicPlayerControllerProvider.overrideWithValue(_Player()),
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream<MediaItem?>.value(null),
          ),
          playbackStateProvider.overrideWith(
            (ref) => Stream.value(service.PlaybackState()),
          ),
          playbackProvider.overrideWith(() => playback),
          // The page alone: its own player route has its own tests.
          playerUiEnabledProvider.overrideWithValue(false),
          libraryCollectionsProvider.overrideWith(_Collections.new),
          recentAccessProvider.overrideWith(() => _Recents(recents)),
          libraryAlbumSongsProvider.overrideWith((ref, key) async => const []),
          libraryTypoSearchProvider.overrideWith(
            (ref, request) async => const [],
          ),
          librarySearchProvider.overrideWith((ref, request) async {
            if (request.kind == LibrarySearchKind.songs) {
              asked.add(request.query);
            }
            return [
              for (final hit in _library)
                if (hit.kind == request.kind &&
                    LibrarySearchQuery(request.query).matches(hit.title))
                  hit,
            ];
          }),
          librarySearchTrackProvider.overrideWith(
            (ref, key) async => _song(key.id),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(navigationMode: NavigationMode.directional),
            child: TvNavigation(child: child!),
          ),
          home: Scaffold(
            body: TvRoomShell(
              destinations: const [
                TvDestination(
                  index: 0,
                  icon: Icon(Icons.search),
                  selectedIcon: Icon(Icons.search),
                  label: 'Search',
                ),
              ],
              selected: 0,
              onSelected: (_) {},
              onOpenPlayer: (_, _) {},
              child: Navigator(
                key: ShellNavigationService.searchTabNavigatorKey,
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(
                    backgroundColor: Colors.transparent,
                    body: TvSearchPage(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey key, [
    int times = 1,
  ]) async {
    for (var i = 0; i < times; i++) {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }
    await settle(tester);
  }

  Future<void> type(WidgetTester tester, String text) async {
    for (final letter in text.split('')) {
      await tester.sendKeyEvent(
        LogicalKeyboardKey(letter.codeUnitAt(0)),
        character: letter,
      );
      await tester.pump();
    }
    await settle(tester);
  }

  String? focus() => FocusManager.instance.primaryFocus?.debugLabel;

  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text).last).dy;

  testWidgets('the remote writes on the letters and the Library answers', (
    tester,
  ) async {
    await pumpSearch(tester);
    expect(focus(), 'TV search letters');
    expect(find.text('Search your library'), findsOneWidget);

    // p is in the third row, a in the first.
    await press(tester, LogicalKeyboardKey.arrowDown, 2);
    await press(tester, LogicalKeyboardKey.arrowRight, 3);
    await press(tester, LogicalKeyboardKey.select);
    await press(tester, LogicalKeyboardKey.arrowUp, 2);
    await press(tester, LogicalKeyboardKey.arrowLeft, 3);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('pa'), findsNWidgets(2));
    // The words start over the first letter.
    expect(
      tester.getTopLeft(find.text('pa').first).dx,
      moreOrLessEquals(tester.getTopLeft(find.byType(TvSearchPad)).dx),
    );

    // What starts with the letters first, and the online search last.
    expect(top(tester, 'Paper Lanterns'), lessThan(top(tester, 'Paper Moons')));
    expect(top(tester, 'Paper Moons'), lessThan(top(tester, 'Paper Boats')));
    expect(top(tester, 'Paper Boats'), lessThan(top(tester, 'Blue Paper')));
    expect(top(tester, 'Blue Paper'), lessThan(top(tester, 'Search online')));
    expect(find.text('3:24'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a keyboard types, and the Library is asked after a pause', (
    tester,
  ) async {
    await pumpSearch(tester);
    await type(tester, 'paper b');
    expect(find.text('paper b'), findsNWidgets(2));
    expect(asked, ['paper b']);
    await press(tester, LogicalKeyboardKey.backspace, 2);
    expect(find.text('paper'), findsNWidgets(2));
  });

  testWidgets('the lower keys: space, one letter back, all back', (
    tester,
  ) async {
    await pumpSearch(tester);
    // A space means nothing before the first letter.
    await press(tester, LogicalKeyboardKey.arrowDown, 6);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('Search your library'), findsOneWidget);

    await type(tester, 'ab');
    await press(tester, LogicalKeyboardKey.select);
    await type(tester, 'c');
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('ab'), findsNWidgets(2));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    await settle(tester);
    expect(find.text('Search your library'), findsOneWidget);
  });

  testWidgets('left of the letters is for the rail', (tester) async {
    await pumpSearch(tester);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focus(), 'TV rail');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focus(), 'TV search letters');
  });

  testWidgets('right leads to the results, left and Back to the letters', (
    tester,
  ) async {
    await pumpSearch(tester);
    // Nothing is beside the letters yet.
    await press(tester, LogicalKeyboardKey.arrowRight, 7);
    expect(focus(), 'TV search letters');
    await type(tester, 'pa');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focus(), 'TV search results');
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focus(), 'TV search letters');

    final navigator =
        ShellNavigationService.searchTabNavigatorKey.currentState!;
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(await navigator.maybePop(), isTrue);
    await settle(tester);
    expect(focus(), 'TV search letters');
    expect(find.text('pa'), findsNWidgets(2));
    // On the letters it takes one away, then leaves the page.
    expect(await navigator.maybePop(), isTrue);
    await settle(tester);
    expect(find.text('p'), findsNWidgets(3));
    expect(await navigator.maybePop(), isTrue);
    await settle(tester);
    expect(await navigator.maybePop(), isFalse);
  });

  testWidgets('an album opens its page, a song plays among the found ones', (
    tester,
  ) async {
    await pumpSearch(tester);
    await type(tester, 'paper');
    await press(tester, LogicalKeyboardKey.arrowRight, 6);
    await press(tester, LogicalKeyboardKey.arrowDown, 2);
    await press(tester, LogicalKeyboardKey.select);
    expect(playback.queues, [
      ['/music/Paper Boats.flac', '/music/Blue Paper.flac'],
    ]);
    expect(playback.starts, [0]);

    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.byType(TvCollectionPage), findsOneWidget);
  });

  testWidgets('with nothing typed, what was opened before is searched again', (
    tester,
  ) async {
    await pumpSearch(
      tester,
      recents: [
        RecentAccessItem(
          id: '1',
          name: 'Paper Moons',
          subtitle: 'Aurora Lane',
          type: RecentAccessType.album,
          accessedAt: DateTime(2026),
        ),
      ],
    );
    expect(find.text('Recently Searched'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowRight, 6);
    await press(tester, LogicalKeyboardKey.select);
    expect(asked, ['Paper Moons']);
    expect(find.text('Recently Searched'), findsNothing);
    expect(focus(), 'TV search results');
    expect(find.text('Search online'), findsOneWidget);
  });

  testWidgets('the online search opens with the words and searches them', (
    tester,
  ) async {
    await pumpSearch(tester);
    await type(tester, 'zebra');
    // The Library has nothing, so it is the only row.
    await press(tester, LogicalKeyboardKey.arrowRight, 6);
    await press(tester, LogicalKeyboardKey.select);
    await settle(tester);
    expect(find.byType(HomeTab), findsOneWidget);
    expect(online.searched, ['zebra']);
    expect(ShellNavigationService.hasPendingSearchQuery, isFalse);

    ShellNavigationService.searchTabNavigatorKey.currentState!.pop();
    await settle(tester);
    expect(find.byType(HomeTab), findsNothing);
    expect(find.text('zebra'), findsNWidgets(2));
    expect(focus(), 'TV search results');
  });

  testWidgets('words sent from elsewhere open the online search', (
    tester,
  ) async {
    await pumpSearch(tester);
    ShellNavigationService.requestSearch(query: 'Night Drive');
    await settle(tester);
    expect(find.byType(HomeTab), findsOneWidget);
    expect(online.searched, ['Night Drive']);

    // Another one while that page is open: the page leaving must not take
    // the words meant for the new one.
    ShellNavigationService.requestSearch(query: 'Low Tide');
    await settle(tester);
    expect(find.byType(HomeTab), findsOneWidget);
    expect(online.searched, ['Night Drive', 'Low Tide']);

    ShellNavigationService.searchTabNavigatorKey.currentState!.pop();
    await settle(tester);
    expect(find.text('Low Tide'), findsNWidgets(2));
  });

  testWidgets('a request without words comes back to the letters', (
    tester,
  ) async {
    await pumpSearch(tester);
    await type(tester, 'pa');
    await press(tester, LogicalKeyboardKey.arrowRight, 6);
    expect(focus(), 'TV search results');
    ShellNavigationService.requestSearch();
    await settle(tester);
    expect(focus(), 'TV search letters');
    expect(find.byType(HomeTab), findsNothing);
  });

  testWidgets('the system keyboard writes and gives the remote back', (
    tester,
  ) async {
    await pumpSearch(tester);
    await press(tester, LogicalKeyboardKey.arrowDown, 6);
    await press(tester, LogicalKeyboardKey.arrowRight, 2);
    await press(tester, LogicalKeyboardKey.select);
    expect(focus(), 'TV search field');
    await tester.enterText(find.byType(TextField), 'paper');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await settle(tester);
    expect(focus(), 'TV search letters');
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Paper Moons'), findsOneWidget);
  });
}
