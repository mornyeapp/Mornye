import 'dart:async';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/home_recommendations_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_mixes_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/weekly_releases_provider.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/services/weekly_releases.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/page_choices.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/home_stage/home_stage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

UnifiedLibraryItem _song(String name) => UnifiedLibraryItem.fromLocalLibrary(
  LocalLibraryItem(
    id: name,
    trackName: name,
    artistName: 'Artist of $name',
    albumName: 'Album of $name',
    filePath: '/music/$name.flac',
    scannedAt: DateTime.utc(2026, 10, 1),
  ),
);

/// More songs than Recently added alone shows on a computer.
final _songs = [for (var index = 0; index < 60; index++) _song('Song $index')];

const _album = LibraryBrowseEntry(
  source: 'downloaded',
  key: 'album',
  name: 'Example album',
  artist: 'Artist',
  samplePath: '',
  trackCount: 2,
);

const _show = PodcastShow(
  id: 'show',
  feedUrl: 'https://example.com/feed.xml',
  title: 'Example show',
);

final _started = PodcastEpisodeView(
  episode: PodcastEpisode(
    id: 'episode',
    showId: _show.id,
    guid: 'episode',
    title: 'Started episode',
    audioUrl: 'https://example.com/episode.mp3',
  ),
  show: _show,
  progress: MediaProgress(
    mediaId: 'episode',
    kind: MediaKind.episode,
    collectionId: _show.id,
    position: const Duration(minutes: 10),
    duration: const Duration(minutes: 22),
    finished: false,
    updatedAt: DateTime(2026, 11, 20),
  ),
);

/// The reads Home waits for, answered by the test one at a time.
class _Reads {
  final quick = Completer<List<UnifiedLibraryItem>>();
  final added = Completer<HomeRecentlyAdded>();
  final mixes = Completer<List<LibraryMixView>>();
  final albums = Completer<List<LibraryBrowseEntry>>();
  final episodes = Completer<List<PodcastEpisodeView>>();
  final resume = Completer<bool>();

  /// Every read with music, in an order no section follows.
  late final full = <void Function()>[
    () => added.complete((items: _songs.take(10).toList(), trackCount: 60)),
    () => mixes.complete(const []),
    () => quick.complete(_songs.take(24).toList()),
    () => albums.complete(const [_album]),
    () => episodes.complete([_started]),
    () => resume.complete(true),
  ];

  late final empty = <void Function()>[
    () => added.complete((items: const <UnifiedLibraryItem>[], trackCount: 0)),
    () => mixes.complete(const []),
    () => quick.complete(const []),
    () => albums.complete(const []),
    () => episodes.complete(const []),
    () => resume.complete(true),
  ];
}

typedef _Device = ({String name, Size size, bool desktop});

const _devices = <_Device>[
  (name: 'phone', size: Size(400, 1400), desktop: false),
  (name: 'tablet', size: Size(1200, 1600), desktop: false),
  (name: 'computer', size: Size(1200, 2000), desktop: true),
];

Future<void> _open(WidgetTester tester, _Reads reads, _Device device) async {
  tester.view.physicalSize = device.size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  debugDesktopPlatformOverride = device.desktop;
  addTearDown(() => debugDesktopPlatformOverride = null);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(
            const AppSettings(
              homeFeedProvider: AppSettings.homeFeedProviderOff,
            ),
          ),
        ),
        extensionProvider.overrideWith(_Extensions.new),
        exploreProvider.overrideWith(_Explore.new),
        downloadHistoryProvider.overrideWith(_History.new),
        recentAccessProvider.overrideWith(_Recent.new),
        libraryCollectionsProvider.overrideWith(_Collections.new),
        homeRecommendationsProvider.overrideWith(
          (ref) async => const <Track>[],
        ),
        homeNewReleasesProvider.overrideWith(
          (ref) => Stream.value(const <WeeklyRelease>[]),
        ),
        homeOnRepeatProvider.overrideWith((ref) async => const []),
        homeQuickSongsProvider.overrideWith((ref) => reads.quick.future),
        homeRecentlyAddedProvider.overrideWith((ref) => reads.added.future),
        libraryMixesProvider.overrideWith((ref) => reads.mixes.future),
        homeLibraryAlbumsProvider.overrideWith((ref) => reads.albums.future),
        podcastInProgressProvider.overrideWith((ref) => reads.episodes.future),
        podcastLatestProvider.overrideWith((ref) async => const []),
        audiobooksInProgressProvider.overrideWith((ref) async => const []),
        playbackResumeKnownProvider.overrideWith((ref) => reads.resume.future),
        playbackResumeProvider.overrideWith((ref) async => null),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream<MediaItem?>.value(null),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const HomeTab(mode: HomeTabMode.browse),
      ),
    ),
  );
  await tester.pump();
}

/// Lets a section that moves arrive.
Future<void> _settle(WidgetTester tester) async {
  for (var frame = 0; frame < 12; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

const _headings = [
  'Pick up where you left off',
  'Quick play',
  'Recently added',
];

/// Where each heading is, also while a shelf fades in over its place.
List<double> _tops(WidgetTester tester) => [
  for (final heading in _headings)
    {
      for (final (index, _) in find.text(heading).evaluate().indexed)
        tester.getTopLeft(find.text(heading).at(index)).dy,
    }.single,
];

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    PageChoices.restore(prefs);
  });

  tearDown(PageChoices.debugReset);

  for (final device in _devices) {
    testWidgets('a ${device.name} opens Home where it stood', (tester) async {
      final first = _Reads();
      await _open(tester, first, device);
      if (!device.desktop) {
        expect(find.byType(SkeletonBox), findsNothing);
      }
      for (final read in first.full) {
        read();
      }
      await _settle(tester);
      expect(find.byType(HomeStage), findsOneWidget);
      final places = _tops(tester);

      final reads = _Reads();
      await _open(tester, reads, device);
      expect(find.byType(HomeStage), findsNothing);
      expect(find.byType(SkeletonBox), findsWidgets);
      expect(_tops(tester), places);
      for (final (index, read) in reads.full.indexed) {
        read();
        for (var frame = 0; frame < 4; frame++) {
          await tester.pump(const Duration(milliseconds: 80));
          expect(_tops(tester), places, reason: 'after read $index');
        }
      }
      expect(find.byType(HomeStage), findsOneWidget);
      await _settle(tester);
      expect(_tops(tester), places);
      expect(find.byType(SkeletonBox), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a ${device.name} fades each shelf in over its place', (
      tester,
    ) async {
      final first = _Reads();
      await _open(tester, first, device);
      for (final read in first.full) {
        read();
      }
      await _settle(tester);

      final reads = _Reads();
      await _open(tester, reads, device);
      for (final read in reads.full) {
        read();
      }
      double shown(Finder finder) => tester
          .widgetList<FadeTransition>(
            find.ancestor(of: finder, matching: find.byType(FadeTransition)),
          )
          .fold(1, (all, fade) => all * fade.opacity.value);
      for (var frame = 0; frame < 6; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      // Quick play and Recently added start with the same songs.
      for (final part in [find.byType(HomeStage), find.text('Song 1').first]) {
        expect(shown(part), inExclusiveRange(0, 1));
      }
      await _settle(tester);
      expect(shown(find.byType(HomeStage)), 1);
      expect(find.byType(SkeletonBox), findsNothing);
    });
  }

  testWidgets('the stage waits for all it had, then opens as one', (
    tester,
  ) async {
    await prefs.setStringList('home_sections_shown', ['mixes', 'shortcuts']);
    final reads = _Reads();
    await _open(tester, reads, _devices.first);
    reads.mixes.complete(const []);
    reads.albums.complete(const [_album]);
    await _settle(tester);
    expect(find.byType(HomeStage), findsNothing);
    // Whether a dismissed session leads is still open.
    reads.resume.complete(true);
    await _settle(tester);
    expect(find.byType(HomeStage), findsOneWidget);
  });

  testWidgets('a Library emptied since leaves no places behind', (
    tester,
  ) async {
    await prefs.setStringList('home_sections_shown', [
      'mixes',
      'spokenContinue',
      'shortcuts',
      'quickPlay',
      'recentlyAdded',
    ]);
    final reads = _Reads();
    await _open(tester, reads, _devices.first);
    expect(find.text('Quick play'), findsOneWidget);
    for (final read in reads.empty) {
      read();
    }
    await _settle(tester);
    for (final heading in _headings) {
      expect(find.text(heading), findsNothing);
    }
    expect(PageChoices.homeSections, {'shortcuts': 0});

    // The next start holds none of them.
    await _open(tester, _Reads(), _devices.first);
    expect(find.byType(SkeletonBox), findsNothing);
  });
}

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState();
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

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);
}
