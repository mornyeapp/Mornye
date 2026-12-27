import 'dart:async';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/home_layout.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/home_context_provider.dart';
import 'package:mornye/providers/home_recommendations_provider.dart';
import 'package:mornye/providers/home_top_picks_provider.dart';
import 'package:mornye/providers/home_unfinished_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_mixes_provider.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/weekly_releases_provider.dart';
import 'package:mornye/screens/home_first/home_first_view.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/services/weekly_releases.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/home_feed/feed_preview.dart';
import 'package:mornye/widgets/preview_button.dart';

import 'support/fixed_settings.dart';

const _title = 'Nothing here yet';

/// What a Material phone says instead, over its first Home.
const _firstTitle = 'Your music starts here';

const _searching = Extension(
  id: 'example',
  name: 'example',
  displayName: 'Example',
  version: '1.0.0',
  description: '',
  enabled: true,
  status: 'loaded',
  searchBehavior: SearchBehavior(enabled: true),
);

const _album = LibraryBrowseEntry(
  source: 'downloaded',
  key: 'album',
  name: 'Example album',
  artist: 'Artist',
  samplePath: '',
  trackCount: 2,
);

/// Home without extensions, a feed or a song in the player, with [added] as
/// its Recently added shelf and [recommended] as its recommendations. Each
/// other shelf notes its name in [reads] when it loads.
Widget _home({
  required bool mornye,
  List<UnifiedLibraryItem> added = const [],
  List<Track> recommended = const [],
  AppSettings settings = const AppSettings(
    homeFeedProvider: AppSettings.homeFeedProviderOff,
  ),
  List<String>? reads,
  Future<List<LibraryBrowseEntry>> Function()? libraryAlbums,
  bool player = true,
  List<Extension> extensions = const [],
}) => ProviderScope(
  overrides: [
    homeLinkDeviceProvider.overrideWith((ref) {
      reads?.add('link');
      return null;
    }),
    homeRecommendationsProvider.overrideWith((ref) async => recommended),
    homeNewReleasesProvider.overrideWith((ref) {
      reads?.add('newReleases');
      return Stream.value(const <WeeklyRelease>[]);
    }),
    settingsProvider.overrideWith(() => FixedSettingsNotifier(settings)),
    extensionProvider.overrideWith(() => _Extensions(extensions)),
    exploreProvider.overrideWith(_Explore.new),
    downloadHistoryProvider.overrideWith(_History.new),
    recentAccessProvider.overrideWith(_Recent.new),
    libraryMixesProvider.overrideWith((ref) async {
      reads?.add('mixes');
      return const [];
    }),
    homeTopPicksProvider.overrideWith((ref) async {
      reads?.add('topPicks');
      return const <ExploreItem>[];
    }),
    homeRecentlyAddedProvider.overrideWith(
      (ref) async => (items: added, trackCount: added.length),
    ),
    homeRecentlyPlayedProvider.overrideWith((ref) async {
      reads?.add('recentlyPlayed');
      return const [];
    }),
    homeOnRepeatProvider.overrideWith((ref) async {
      reads?.add('onRepeat');
      return const [];
    }),
    homeLibraryAlbumsProvider.overrideWith((ref) {
      reads?.add('libraryAlbums');
      return libraryAlbums?.call() ?? Future.value(const []);
    }),
    homeIncompleteAlbumCountProvider.overrideWith((ref) async {
      reads?.add('unfinished');
      return 0;
    }),
    homeRecognizedMissingProvider.overrideWith((ref) async {
      reads?.add('unfinished');
      return 0;
    }),
    homeQuickSongsProvider.overrideWith((ref) async => const []),
    podcastInProgressProvider.overrideWith((ref) async => const []),
    podcastLatestProvider.overrideWith((ref) async => const []),
    audiobooksInProgressProvider.overrideWith((ref) async => const []),
    radioProvider.overrideWith(_Radio.new),
    playerUiEnabledProvider.overrideWithValue(player),
    currentMediaItemProvider.overrideWithBuild(
      (ref, notifier) => Stream<MediaItem?>.value(null),
    ),
    playbackResumeProvider.overrideWith((ref) async => null),
  ],
  child: MaterialApp(
    theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: const HomeTab(mode: HomeTabMode.browse),
  ),
);

Future<void> _open(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(home);
  for (var frame = 0; frame < 6; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('the Mornye Home with nothing to show says so', (tester) async {
    await _open(tester, _home(mornye: true));
    expect(tester.takeException(), isNull);

    expect(find.byType(EmptyState), findsOneWidget);
    expect(find.text(_title), findsOneWidget);
    expect(
      find.text('Songs you add to your Library or play show up here.'),
      findsOneWidget,
    );
    // Search needs an extension; a folder works without one.
    expect(find.text('Find music'), findsNothing);
    expect(find.text('Add a folder'), findsOneWidget);
  });

  testWidgets('with an extension that searches it leads to Search', (
    tester,
  ) async {
    final requested = <ShellTab>[];
    final owner = Object();
    ShellNavigationService.registerTabSelectionHandler(
      owner: owner,
      handler: requested.add,
    );
    addTearDown(
      () => ShellNavigationService.unregisterTabSelectionHandler(owner),
    );
    await _open(tester, _home(mornye: true, extensions: const [_searching]));
    expect(tester.takeException(), isNull);

    expect(find.text(_title), findsOneWidget);
    await tester.ensureVisible(find.text('Find music'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Find music'));
    expect(requested, [ShellTab.search]);
  });

  testWidgets('a Mornye Home with a shelf has no empty state', (tester) async {
    await _open(
      tester,
      _home(
        mornye: true,
        added: [
          UnifiedLibraryItem.fromLocalLibrary(
            LocalLibraryItem(
              id: 'song',
              trackName: 'Example song',
              artistName: 'Artist',
              albumName: 'Album',
              filePath: '/music/example.flac',
              scannedAt: DateTime.utc(2026, 10, 1),
            ),
          ),
        ],
      ),
    );
    expect(tester.takeException(), isNull);

    expect(find.text('Recently added'), findsOneWidget);
    expect(find.text(_title), findsNothing);
  });

  testWidgets('the message of an empty Mornye Home fades as songs come', (
    tester,
  ) async {
    final added = <UnifiedLibraryItem>[];
    await _open(tester, _home(mornye: true, added: added));
    expect(find.text(_title), findsOneWidget);

    added.add(
      UnifiedLibraryItem.fromLocalLibrary(
        LocalLibraryItem(
          id: 'song',
          trackName: 'Example song',
          artistName: 'Artist',
          albumName: 'Album',
          filePath: '/music/example.flac',
          scannedAt: DateTime.utc(2026, 10, 1),
        ),
      ),
    );
    ProviderScope.containerOf(
      tester.element(find.byType(HomeTab)),
    ).invalidate(homeRecentlyAddedProvider);
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.text('Recently added'), findsOneWidget);
    expect(find.text(_title), findsOneWidget);
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.text(_title), findsNothing);
    expect(find.text('Edit Home'), findsOneWidget);
  });

  testWidgets('the Material Home shows its first page instead', (tester) async {
    await _open(tester, _home(mornye: false));
    expect(tester.takeException(), isNull);

    expect(find.byType(HomeFirstView), findsOneWidget);
    expect(find.text(_title), findsNothing);
    expect(find.text('Shuffle library').hitTestable(), findsNothing);
  });

  testWidgets('a Material Home with a shelf has no empty state', (
    tester,
  ) async {
    await _open(
      tester,
      _home(
        mornye: false,
        added: [
          UnifiedLibraryItem.fromLocalLibrary(
            LocalLibraryItem(
              id: 'song',
              trackName: 'Example song',
              artistName: 'Artist',
              albumName: 'Album',
              filePath: '/music/example.flac',
              scannedAt: DateTime.utc(2026, 10, 1),
            ),
          ),
        ],
      ),
    );
    expect(tester.takeException(), isNull);

    expect(find.text('Recently added'), findsOneWidget);
    expect(find.text(_title), findsNothing);
  });

  for (final mornye in [false, true]) {
    testWidgets('Home recommends songs outside the Library '
        '(${mornye ? 'Mornye' : 'Material'})', (tester) async {
      await _open(
        tester,
        _home(
          mornye: mornye,
          recommended: const [
            Track(
              id: 'one',
              name: 'Example song',
              artistName: 'Example artist',
              albumName: 'Album',
              duration: 200,
              previewUrl: 'https://example.test/preview.mp3',
            ),
            Track(
              id: 'two',
              name: 'Another song',
              artistName: 'Someone',
              albumName: 'Album',
              duration: 200,
            ),
          ],
        ),
      );
      expect(tester.takeException(), isNull);

      expect(find.text('Recommended for you'), findsOneWidget);
      expect(find.text(_title), findsNothing);
      expect(find.text('Example song'), findsOneWidget);
      expect(find.text('Example artist'), findsOneWidget);
      // Only a song with a preview offers one.
      if (mornye) {
        expect(find.byType(PreviewButton), findsNWidgets(2));
        expect(
          find.descendant(
            of: find.byType(PreviewButton),
            matching: find.byType(AppIconButton),
          ),
          findsOneWidget,
        );
      } else {
        expect(find.byType(FeedPreviewMark), findsOneWidget);
      }
    });
  }

  final added = [
    UnifiedLibraryItem.fromLocalLibrary(
      LocalLibraryItem(
        id: 'song',
        trackName: 'Example song',
        artistName: 'Artist',
        albumName: 'Album',
        filePath: '/music/example.flac',
        scannedAt: DateTime.utc(2026, 10, 1),
      ),
    ),
  ];
  const off = AppSettings.homeFeedProviderOff;

  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';

    testWidgets('sections off by default load nothing ($style)', (
      tester,
    ) async {
      final reads = <String>[];
      await _open(
        tester,
        _home(
          mornye: mornye,
          added: added,
          reads: reads,
          settings: const AppSettings(
            homeFeedProvider: off,
            listeningStatisticsEnabled: false,
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Recently added'), findsOneWidget);
      expect(reads, isNot(contains('onRepeat')));
      expect(reads, isNot(contains('unfinished')));
      // Top Picks still offer the day's albums.
      expect(reads, contains('libraryAlbums'));
    });

    testWidgets('sections the person hid load nothing ($style)', (
      tester,
    ) async {
      final reads = <String>[];
      var layout = const HomeLayout();
      for (final section in [
        HomeSection.link,
        HomeSection.newReleases,
        HomeSection.mixes,
        HomeSection.topPicks,
        HomeSection.recentlyPlayed,
      ]) {
        layout = layout.withVisible(section, false);
      }
      await _open(
        tester,
        _home(
          mornye: mornye,
          added: added,
          reads: reads,
          settings: AppSettings(homeFeedProvider: off, homeLayout: layout),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Recently added'), findsOneWidget);
      expect(reads, isEmpty);
    });

    testWidgets('an empty Library still counts a hidden shelf ($style)', (
      tester,
    ) async {
      final reads = <String>[];
      await _open(
        tester,
        _home(
          mornye: mornye,
          reads: reads,
          libraryAlbums: () async => const [_album],
          // Without Top Picks every album of the day goes to the hidden
          // From your Library.
          settings: AppSettings(
            homeFeedProvider: off,
            listeningStatisticsEnabled: false,
            homeLayout: const HomeLayout().withVisible(
              HomeSection.topPicks,
              false,
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(reads, contains('libraryAlbums'));
      expect(find.text('From your Library'), findsNothing);
      expect(find.text(_title), findsNothing);
      expect(find.text('Edit Home'), findsOneWidget);
      // Material still has its Shortcuts, so Home is not empty there.
      expect(
        find.text('Home is empty'),
        mornye ? findsOneWidget : findsNothing,
      );
    });

    testWidgets('an empty Home with another app playing does not promise '
        'played songs ($style)', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await _open(tester, _home(mornye: mornye, player: false));
      expect(tester.takeException(), isNull);

      expect(find.text(mornye ? _title : _firstTitle), findsOneWidget);
      expect(
        find.text('Songs you add to your Library show up here.'),
        findsOneWidget,
      );
    });

    testWidgets('a Home with every section turned off says so ($style)', (
      tester,
    ) async {
      var layout = const HomeLayout();
      for (final section in HomeSection.values) {
        layout = layout.withVisible(section, false);
      }
      await _open(
        tester,
        _home(
          mornye: mornye,
          added: added,
          settings: AppSettings(homeFeedProvider: off, homeLayout: layout),
        ),
      );
      expect(tester.takeException(), isNull);

      expect(find.text('Recently added'), findsNothing);
      expect(find.text('Shuffle library'), findsNothing);
      expect(find.text(_title), findsNothing);
      expect(find.byType(EmptyState), findsOneWidget);
      expect(find.text('Home is empty'), findsOneWidget);
      expect(
        find.text('The sections with something to show are turned off.'),
        findsOneWidget,
      );
      // One way back to the page that turns them on again.
      expect(find.text('Edit Home'), findsOneWidget);
    });

    testWidgets('the message waits for a hidden shelf to answer ($style)', (
      tester,
    ) async {
      final albums = Completer<List<LibraryBrowseEntry>>();
      await _open(
        tester,
        _home(
          mornye: mornye,
          libraryAlbums: () => albums.future,
          settings: AppSettings(
            homeFeedProvider: off,
            listeningStatisticsEnabled: false,
            homeLayout: const HomeLayout().withVisible(
              mornye ? HomeSection.topPicks : HomeSection.mixes,
              false,
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text(_title), findsNothing);
      expect(find.text(_firstTitle), findsNothing);
      expect(find.text('Edit Home'), findsNothing);

      albums.complete(const []);
      for (var frame = 0; frame < 3; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
      expect(find.text(mornye ? _title : _firstTitle), findsOneWidget);
      expect(find.text('Edit Home'), findsNothing);
    });
  }
}

class _Extensions extends ExtensionNotifier {
  _Extensions(this.extensions);

  final List<Extension> extensions;

  @override
  ExtensionState build() => ExtensionState(extensions: extensions);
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

class _Recent extends RecentAccessNotifier {
  @override
  RecentAccessState build() => const RecentAccessState(isLoaded: true);
}

class _Radio extends RadioNotifier {
  @override
  RadioState build() => RadioState(isLoaded: true);
}
