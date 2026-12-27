import 'dart:async';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/home_layout.dart';
import 'package:mornye/models/home_pin.dart';
import 'package:mornye/models/home_shortcut.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/home_context_provider.dart';
import 'package:mornye/providers/home_pins_provider.dart';
import 'package:mornye/providers/home_recommendations_provider.dart';
import 'package:mornye/providers/home_status_provider.dart';
import 'package:mornye/providers/home_top_picks_provider.dart';
import 'package:mornye/providers/home_unfinished_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_mixes_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/weekly_releases_provider.dart';
import 'package:mornye/screens/home_first/desk/home_first_desk.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/services/library_mixes.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/services/weekly_releases.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/desktop/desktop_scroll_arrows.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';
import 'package:mornye/widgets/home_feed/feed_preview.dart';
import 'package:mornye/widgets/home_stage/cover_kick.dart';
import 'package:mornye/widgets/home_stage/home_stage.dart';
import 'package:mornye/widgets/progress_wave.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/library_playback_recorder.dart';
import 'support/tooltip_finder.dart';

UnifiedLibraryItem _song(String name, {int seconds = 200}) =>
    UnifiedLibraryItem.fromLocalLibrary(
      LocalLibraryItem(
        id: name,
        trackName: name,
        artistName: 'Artist of $name',
        albumName: 'Album of $name',
        filePath: '/music/$name.flac',
        duration: seconds,
        scannedAt: DateTime.utc(2026, 10, 1),
      ),
    );

List<UnifiedLibraryItem> _songs(String name, int count) => [
  for (var index = 1; index <= count; index++) _song('$name $index'),
];

LibraryMixView _mix(String genre) => LibraryMixView(
  mix: LibraryMix(
    kind: LibraryMixKind.genre,
    key: genre,
    label: genre,
    artists: const ['Someone'],
    songIds: const [],
  ),
  items: _songs('$genre song', 3),
);

LibraryBrowseEntry _album(String name, {required bool local}) =>
    LibraryBrowseEntry(
      source: local ? 'local' : 'downloaded',
      cover: local ? '/missing/cover.png' : null,
      key: name,
      name: name,
      artist: 'Artist of $name',
      samplePath: '',
      trackCount: 10,
    );

const _show = PodcastShow(
  id: 'podcast:show',
  feedUrl: 'https://example.com/feed.xml',
  title: 'Example show',
);

PodcastEpisodeView _episode(String id, {bool started = false}) =>
    PodcastEpisodeView(
      episode: PodcastEpisode(
        id: id,
        showId: _show.id,
        guid: id,
        title: id,
        audioUrl: 'https://example.com/$id.mp3',
      ),
      show: _show,
      progress: !started
          ? null
          : MediaProgress(
              mediaId: id,
              kind: MediaKind.episode,
              collectionId: _show.id,
              position: const Duration(minutes: 10),
              duration: const Duration(minutes: 22),
              finished: false,
              updatedAt: DateTime(2026, 11, 20),
            ),
    );

const _saved = MediaItem(
  id: 'saved',
  title: 'Saved song',
  artist: 'Saved artist',
);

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
  _Collections(this.loved);

  final int loved;

  @override
  LibraryCollectionsState build() => LibraryCollectionsState(
    isLoaded: true,
    loved: [
      for (var index = 0; index < loved; index++)
        CollectionTrackEntry(
          key: 'loved-$index',
          addedAt: DateTime(2026),
          track: Track(
            id: 'loved-$index',
            name: 'Loved $index',
            artistName: 'Artist',
            albumName: 'Album',
            duration: 100,
          ),
        ),
    ],
  );
}

class _Pins extends HomePinsNotifier {
  _Pins(this.initial);

  final List<HomePin> initial;

  @override
  List<HomePin> build() => initial;
}

class _Radio extends RadioNotifier {
  _Radio(this.favorites);

  final List<RadioStation> favorites;

  @override
  RadioState build() => RadioState(favorites: favorites, isLoaded: true);
}

/// Keeps what is set, as the real settings do, without storing it.
class _Settings extends SettingsNotifier {
  _Settings(this.initial);

  final AppSettings initial;

  @override
  AppSettings build() => initial;

  @override
  void setHomeShortcuts(List<HomeShortcut> shortcuts) =>
      state = state.copyWith(homeShortcuts: HomeShortcut.names(shortcuts));
}

class _Player extends MusicPlayerController {
  final calls = <String>[];

  @override
  Future<void> togglePlayPause(bool isPlaying) async =>
      calls.add(isPlaying ? 'pause' : 'play');

  @override
  Future<bool> resumeSavedSession() async {
    calls.add('resume');
    return true;
  }

  @override
  Future<bool> shuffleLibrary({String? artist}) async {
    calls.add('shuffle');
    return true;
  }
}

/// What Home has to show. Nothing by default.
class _Content {
  const _Content({
    this.mixes = 0,
    this.loved = 0,
    this.albums = 0,
    this.quick = 0,
    this.recent = 0,
    this.trackCount,
    this.everything = false,
    this.saved = false,
    this.arrivals = 0,
  });

  final int mixes;
  final int loved;
  final int albums;
  final int quick;
  final int recent;

  /// Songs in the Library; as many as [recent] unless given.
  final int? trackCount;

  /// Adds one of each other section.
  final bool everything;

  /// A session to continue.
  final bool saved;
  final int arrivals;
}

const _full = _Content(
  mixes: 4,
  loved: 3,
  albums: 10,
  quick: 16,
  recent: 20,
  trackCount: 500,
);

class _Home {
  _Home(this.player, this.playback, this.playing);

  final _Player player;
  final LibraryPlaybackRecorder playback;

  /// What the player has loaded.
  final StreamController<MediaItem?> playing;
}

/// In steps short of a stall, whose time the clocks of a move hold back.
Future<void> _settle(WidgetTester tester) async {
  for (var frame = 0; frame < 16; frame++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<_Home> _open(
  WidgetTester tester, {
  _Content content = _full,
  bool localAlbums = false,
  double width = 1280,
  double height = 2400,
  double scale = 1,
  bool desktop = true,
  bool mornye = false,
  bool player = true,
  ThemeData? theme,
  HomeLayout layout = const HomeLayout(),
  AppSettings? settings,
  MediaItem? playing,
  bool titleBar = false,
  Future<void>? loads,
}) async {
  SharedPreferences.setMockInitialValues({});
  debugDesktopPlatformOverride = desktop;
  debugDesktopTitleBarInContentOverride = titleBar;
  addTearDown(() {
    debugDesktopPlatformOverride = null;
    debugDesktopTitleBarInContentOverride = null;
  });
  // A second Home in one test starts from nothing.
  await tester.pumpWidget(const SizedBox());
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final home = _Home(
    _Player(),
    LibraryPlaybackRecorder(),
    StreamController<MediaItem?>.broadcast(),
  );
  addTearDown(home.playing.close);
  final all = content.everything;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          () => _Settings(
            (settings ?? const AppSettings()).copyWith(
              homeFeedProvider: AppSettings.homeFeedProviderOff,
              homeLayout: layout,
            ),
          ),
        ),
        extensionProvider.overrideWith(_Extensions.new),
        exploreProvider.overrideWith(_Explore.new),
        downloadHistoryProvider.overrideWith(_History.new),
        recentAccessProvider.overrideWith(_Recent.new),
        libraryCollectionsProvider.overrideWith(
          () => _Collections(content.loved),
        ),
        libraryMixesProvider.overrideWith((ref) async {
          await loads;
          return [
            for (var index = 1; index <= content.mixes; index++)
              _mix('Genre $index'),
          ];
        }),
        homeTopPicksProvider.overrideWith((ref) async => const []),
        homeLibraryAlbumsProvider.overrideWith(
          (ref) async => [
            for (var index = 1; index <= content.albums; index++)
              _album('Record $index', local: localAlbums),
          ],
        ),
        homeQuickSongsProvider.overrideWith((ref) async {
          await loads;
          return _songs('Quick', content.quick);
        }),
        homeRecentlyAddedProvider.overrideWith((ref) async {
          await loads;
          return (
            items: _songs('New', content.recent),
            trackCount: content.trackCount ?? content.recent,
          );
        }),
        homeRecentlyPlayedProvider.overrideWith((ref) async => const []),
        homeOnRepeatProvider.overrideWith(
          (ref) async => [
            if (all)
              (
                track: const ListeningTrack(
                  key: '/music/Repeated.flac',
                  title: 'Repeated',
                  artist: 'Artist',
                  album: 'Album',
                ),
                item: _song('Repeated'),
              ),
          ],
        ),
        homeRecommendationsProvider.overrideWith(
          (ref) async => [
            if (all)
              const Track(
                id: 'recommended',
                name: 'Recommended song',
                artistName: 'Artist',
                albumName: 'Album',
                duration: 100,
                previewUrl: 'https://example.com/preview.mp3',
              ),
          ],
        ),
        homeNewReleasesProvider.overrideWith(
          (ref) => Stream.value([
            if (all)
              WeeklyRelease(
                id: 'release',
                name: 'New release',
                artist: 'Artist',
                providerId: 'example',
                date: DateTime(2026, 12, 1),
              ),
          ]),
        ),
        homeOfflineProvider.overrideWith((ref) => Stream.value(false)),
        homePinsProvider.overrideWith(
          () => _Pins([
            if (all) HomePin.artist(name: 'Pinned artist', source: 'local'),
          ]),
        ),
        homeLinkDeviceProvider.overrideWithValue(
          all
              ? (name: 'Example phone', count: 1, phone: true, hosting: true)
              : null,
        ),
        homeIncompleteAlbumCountProvider.overrideWith(
          (ref) async => all ? 2 : 0,
        ),
        homeRecognizedMissingProvider.overrideWith((ref) async => 0),
        homeArrivalsProvider.overrideWithValue((
          count: content.arrivals,
          sinceYesterday: true,
        )),
        homeActiveDownloadsProvider.overrideWithValue(0),
        podcastInProgressProvider.overrideWith(
          (ref) async => [if (all) _episode('Started episode', started: true)],
        ),
        podcastLatestProvider.overrideWith(
          (ref) async => [if (all) _episode('Latest episode')],
        ),
        audiobooksInProgressProvider.overrideWith((ref) async => const []),
        radioProvider.overrideWith(
          () => _Radio([
            if (all)
              const RadioStation(
                id: 'radio:custom:1',
                name: 'Example station',
                streamUrl: 'https://example.com/stream',
              ),
          ]),
        ),
        playerUiEnabledProvider.overrideWithValue(player),
        currentMediaItemProvider.overrideWithBuild((ref, notifier) async* {
          yield playing;
          yield* home.playing.stream;
        }),
        playbackPlayingProvider.overrideWith((ref) => true),
        playbackLoadingProvider.overrideWith((ref) => false),
        playbackResumeProvider.overrideWith(
          (ref) async => content.saved
              ? (
                  media: const PlayableMedia(
                    id: 'saved',
                    source: '/music/saved.flac',
                    title: 'Saved song',
                    artist: 'Saved artist',
                    duration: Duration(minutes: 4),
                  ),
                  position: const Duration(minutes: 1, seconds: 5),
                )
              : null,
        ),
        musicPlayerControllerProvider.overrideWithValue(home.player),
        playbackProvider.overrideWith(() => home.playback),
      ],
      child: MaterialApp(
        theme: mornye
            ? MornyeTheme.build(Brightness.dark)
            : theme ?? AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) =>
            AdaptiveUiScaler(userScale: scale, child: child!),
        home: const HomeTab(mode: HomeTabMode.browse),
      ),
    ),
  );
  await _settle(tester);
  return home;
}

Finder _key(String key) => find.byKey(ValueKey(key));

/// The picks the stage has, from its front.
List<String> _picks(WidgetTester tester) => [
  for (final pick in tester.widget<HomeStage>(find.byType(HomeStage)).picks)
    pick.title,
];

/// The large line of the page's header.
Finder _greeting() => find.descendant(
  of: find.byType(AppSliverHeader),
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is Text &&
        widget.data != 'Home' &&
        (widget.style?.fontSize ?? 0) >= 20,
  ),
);

/// The arrows around the shelf that holds [text].
Finder _shelfOf(String text) => find.ancestor(
  of: find.text(text),
  matching: find.byType(DesktopScrollArrows),
);

Future<TestGesture> _hover(WidgetTester tester, Finder target) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  addTearDown(mouse.removePointer);
  await mouse.addPointer(location: Offset.zero);
  await mouse.moveTo(tester.getCenter(target));
  await _settle(tester);
  return mouse;
}

Future<void> _rightClick(WidgetTester tester, Finder target) async {
  await tester.tap(
    target,
    buttons: kSecondaryButton,
    kind: PointerDeviceKind.mouse,
  );
  await _settle(tester);
}

/// The headings of a computer's sections, from the top. The stage of Top
/// Picks has none.
List<String> _headings(WidgetTester tester) {
  const known = {
    'Top Picks for You',
    'Continue listening',
    'Pick up where you left off',
    'Quick play',
    'Pinned',
    'Recently added',
    'New episodes',
    'Your stations',
    'Finish your collection',
    'Recommended for you',
    'New releases',
    'On repeat',
    'From your Library',
  };
  final shown = [
    for (final element in find.byType(Text).evaluate())
      if (known.contains((element.widget as Text).data))
        (
          (element.widget as Text).data!,
          tester.getTopLeft(find.byWidget(element.widget)).dy,
        ),
  ]..sort((a, b) => a.$2.compareTo(b.$2));
  return [for (final (name, _) in shown) name];
}

void main() {
  group('the measures', () {
    test('a shelf holds as many whole covers as fit at 155', () {
      expect(homeCoverFit(1148).count, 6);
      expect(homeCoverFit(1148).size, moreOrLessEquals(178, epsilon: 0.01));
      expect(homeCoverFit(155).count, 1);
      expect(homeCoverFit(80), (count: 1, size: 80.0));
      for (var width = 300.0; width < 2400; width += 37) {
        final (:count, :size) = homeCoverFit(width);
        expect(count * size + (count - 1) * 16, moreOrLessEquals(width));
        expect(size, greaterThanOrEqualTo(155));
      }
    });

    test('Quick play boxes are full and have four rows at most', () {
      expect(homeQuickBoxes(868, 16), (boxes: 2, rows: 4));
      expect(homeQuickBoxes(1148, 16), (boxes: 3, rows: 4));
      expect(homeQuickBoxes(1548, 16), (boxes: 4, rows: 4));
      expect(homeQuickBoxes(1148, 9), (boxes: 3, rows: 3));
      expect(homeQuickBoxes(1148, 8), (boxes: 2, rows: 4));
      expect(homeQuickBoxes(1148, 1), (boxes: 1, rows: 1));
      expect(homeQuickBoxes(300, 16), (boxes: 1, rows: 4));
      expect(homeQuickBoxes(1148, 0), (boxes: 0, rows: 0));
    });
  });

  group('the page', () {
    for (final width in [800.0, 1000.0, 1280.0, 1680.0, 2200.0]) {
      for (final scale in [0.8, 1.0, 1.3]) {
        testWidgets('fills $width wide at interface size $scale', (
          tester,
        ) async {
          await _open(tester, width: width, scale: scale);
          expect(tester.takeException(), isNull);
          expect(_headings(tester), ['Quick play', 'Recently added']);

          // Everything starts and ends on the same two edges.
          final edges = tester.getRect(_key('home-quick-play-grid'));
          final context = tester.element(_key('home-quick-play-grid'));
          final page = MediaQuery.sizeOf(context).width;
          final unit = width / page;
          final stage = tester.getRect(find.byType(HomeStage));
          expect(stage.left, moreOrLessEquals(12 * unit, epsilon: 0.01));
          expect(stage.right, moreOrLessEquals(width - 24 * unit));
          expect(stage.bottom, lessThan(edges.top));
          expect(edges.left, 0);
          expect(edges.width, moreOrLessEquals(width));
          for (final heading in _headings(tester)) {
            expect(
              tester.getTopLeft(find.text(heading)).dx,
              moreOrLessEquals(12 * unit, epsilon: 0.01),
            );
          }

          final fit = homeCoverFit(page - 36);
          final shelf = tester.getRect(
            find.descendant(
              of: _shelfOf('New 1'),
              matching: find.byType(ListView),
            ),
          );
          expect(shelf.left, moreOrLessEquals(12 * unit, epsilon: 0.01));
          expect(shelf.right, moreOrLessEquals(width - 24 * unit));
          // The last cover in view ends where the shelf does.
          final last = tester.getRect(_key('local_New ${fit.count}'));
          expect(
            last.left + fit.size * unit,
            moreOrLessEquals(shelf.right, epsilon: 0.01),
          );

          // The greeting and the Shortcuts share one line.
          final chips = tester.getRect(_key('home-shortcut-chips'));
          expect(chips.right, moreOrLessEquals(width - 24 * unit));
          final greeting = tester.getRect(_greeting());
          expect(greeting.left, moreOrLessEquals(12 * unit, epsilon: 0.01));
          expect(greeting.right, lessThan(chips.left));
          expect(
            chips.center.dy,
            moreOrLessEquals(greeting.center.dy, epsilon: 1),
          );
        });
      }
    }

    testWidgets('sets Quick play in full boxes of four', (tester) async {
      await _open(tester);
      Rect row(int index) =>
          tester.getRect(_key('home-quick-play-local_Quick $index'));
      expect(row(1).height, 48);
      expect(row(4).left, row(1).left);
      expect(row(4).top, row(1).top + 3 * 48);
      expect(row(5).top, row(1).top);
      expect(row(5).left, greaterThan(row(1).right));
      expect(row(12).top, row(4).top);
      expect(row(12).right, moreOrLessEquals(1280 - 24 - 8));
      expect(_key('home-quick-play-local_Quick 13'), findsNothing);
      expect(find.text('3:20'), findsNWidgets(12));
    });

    testWidgets('pages a shelf by the covers in view', (tester) async {
      await _open(tester);
      final shelf = _shelfOf('New 1');
      expect(findByTooltip('Scroll forward'), findsNothing);
      await _hover(tester, _key('local_New 2'));
      final forward = findByTooltip('Scroll forward');
      expect(forward, findsOneWidget);
      // Straddles the last cover's edge, at the middle of the cover.
      final (:count, :size) = homeCoverFit(1280 - 36);
      final button = tester.getRect(forward);
      expect(button.center.dy, tester.getRect(shelf).top + size / 2);
      expect(button.right, 1280 - 12);

      await tester.tap(forward);
      await _settle(tester);
      expect(
        tester.getTopLeft(_key('local_New ${count + 1}')).dx,
        moreOrLessEquals(12, epsilon: 0.5),
      );
    });

    testWidgets('a swipe leaves a shelf on whole covers', (tester) async {
      await _open(tester);
      final list = find.descendant(
        of: _shelfOf('New 1'),
        matching: find.byType(ListView),
      );
      final position = tester
          .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)),
          )
          .position;
      await tester.fling(list, const Offset(-150, 0), 600);
      await _settle(tester);
      await _settle(tester);
      final (count: _, :size) = homeCoverFit(1280 - 36);
      expect(position.pixels, greaterThan(0));
      final covers = position.pixels / (size + 16);
      expect(covers, moreOrLessEquals(covers.roundToDouble(), epsilon: 0.01));
    });

    testWidgets('a shelf keeps its first cover while the window is resized', (
      tester,
    ) async {
      await _open(tester);
      await _hover(tester, _key('local_New 2'));
      await tester.tap(findByTooltip('Scroll forward'));
      await _settle(tester);
      final (:count, size: _) = homeCoverFit(1280 - 36);
      tester.view.physicalSize = const Size(1000, 2400);
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(
        tester.getTopLeft(_key('local_New ${count + 1}')).dx,
        moreOrLessEquals(12, epsilon: 0.5),
      );
    });

    testWidgets('scrolls its last row clear of the player', (tester) async {
      await _open(tester, height: 700);
      final scroll = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      scroll.jumpTo(scroll.maxScrollExtent);
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(find.text('Edit Home')).bottom,
        lessThanOrEqualTo(700),
      );
      // The Shortcuts left with the greeting, and the bar names the page.
      final chips = _key('home-shortcut-chips');
      expect(chips.hitTestable(), findsNothing);
      expect(tester.getRect(chips).bottom, lessThan(56));
      expect(find.text('Home').hitTestable(), findsOneWidget);
    });

    for (final (name, theme) in [
      ('light', AppTheme.light()),
      ('pure black', AppTheme.dark(isAmoled: true)),
    ]) {
      testWidgets('draws in $name', (tester) async {
        await _open(
          tester,
          theme: theme,
          layout: const HomeLayout(shown: {'onRepeat', 'unfinished'}),
          content: const _Content(
            mixes: 1,
            quick: 16,
            recent: 20,
            trackCount: 90,
            everything: true,
            saved: true,
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Quick play'), findsOneWidget);
      });
    }
  });

  group('few items', () {
    testWidgets('one mix has the stage to itself', (tester) async {
      await _open(tester, content: const _Content(mixes: 1, recent: 3));
      expect(tester.takeException(), isNull);
      expect(_picks(tester), ['Genre 1 Mix']);
      final picture = tester.getRect(_key('mix:genre:Genre 1'));
      expect(picture.left, 12);
      expect(picture.right, 1280 - 24);

      // Three songs share the row evenly, as cards of the same height.
      final songs = [
        for (var index = 1; index <= 3; index++)
          tester.getRect(_key('local_New $index')),
      ];
      expect(songs.first.left, 12);
      expect(songs.last.right, moreOrLessEquals(1280 - 24));
      for (final song in songs) {
        expect(song.height, moreOrLessEquals(112));
        expect(song.width, moreOrLessEquals(songs.first.width));
      }
    });

    testWidgets('one cover short of a full shelf grows to fill it', (
      tester,
    ) async {
      final fit = homeCoverFit(1280 - 36);
      await _open(tester, content: _Content(recent: fit.count - 1));
      final first = tester.getRect(_key('local_New 1'));
      final last = tester.getRect(_key('local_New ${fit.count - 1}'));
      expect(first.width, greaterThan(fit.size));
      expect(last.right, moreOrLessEquals(1280 - 24));
      expect(
        first.height,
        greaterThan(first.width),
        reason: 'the name sits under the cover',
      );
    });

    testWidgets('Quick play waits until Recently added cannot show it all', (
      tester,
    ) async {
      await _open(tester, content: const _Content(quick: 8, recent: 8));
      expect(find.text('Quick play'), findsNothing);
      await _open(
        tester,
        content: const _Content(quick: 8, recent: 8),
        layout: const HomeLayout(hidden: {'recentlyAdded'}),
      );
      expect(find.text('Quick play'), findsOneWidget);
      await _open(tester, content: const _Content(quick: 9, recent: 9));
      expect(find.text('Quick play'), findsOneWidget);
    });

    testWidgets('an empty Library shows the first Home alone', (tester) async {
      await _open(tester, content: const _Content());
      expect(tester.takeException(), isNull);
      expect(find.byType(HomeFirstDesk), findsOneWidget);
      expect(find.text('Nothing here yet'), findsNothing);
      expect(_headings(tester), isEmpty);
    });
  });

  group('the sections', () {
    const everything = _Content(
      mixes: 4,
      loved: 2,
      albums: 5,
      quick: 16,
      recent: 20,
      trackCount: 500,
      everything: true,
      saved: true,
    );

    testWidgets('all show, in the shipped order, with Top Picks first', (
      tester,
    ) async {
      await _open(
        tester,
        height: 4000,
        content: everything,
        layout: const HomeLayout(shown: {'onRepeat', 'unfinished'}),
      );
      expect(tester.takeException(), isNull);
      // The last session leads the Top Picks, on the stage above them all.
      expect(_picks(tester).first, 'Saved song');
      expect(_headings(tester), [
        'Pick up where you left off',
        'Quick play',
        'Pinned',
        'Recently added',
        'New episodes',
        'Your stations',
        'Finish your collection',
        'Recommended for you',
        'New releases',
        'On repeat',
      ]);
      for (final item in [
        'Started episode',
        'Pinned artist',
        'Connected to Example phone',
        'Latest episode',
        'Example station',
        'Recommended song',
        'New release',
        'Repeated',
      ]) {
        expect(find.text(item), findsOneWidget, reason: item);
      }
      expect(_key('home-unfinished-fill-albums'), findsOneWidget);
    });

    testWidgets('the ones that ship turned off stay off', (tester) async {
      await _open(tester, height: 4000, content: everything);
      expect(_headings(tester), isNot(contains('On repeat')));
      expect(_headings(tester), isNot(contains('Finish your collection')));
    });

    testWidgets('keep the order and choices saved before Top Picks', (
      tester,
    ) async {
      // Both parts of Top Picks were moved under Recently added.
      const parts = [HomeSection.continueListening, HomeSection.mixes];
      final order = [
        for (final section in HomeSection.values)
          if (!parts.contains(section)) section,
      ];
      order.insertAll(order.indexOf(HomeSection.recentlyAdded) + 1, parts);
      final saved = const HomeLayout().withOrder(order);
      await _open(tester, layout: saved);
      // Away from the top, the stage has a heading as the others do.
      expect(_headings(tester), [
        'Quick play',
        'Recently added',
        'Top Picks for You',
      ]);
      expect(find.byType(HomeStage), findsOneWidget);

      // Turned off, it stays off, whatever it would hold now.
      await _open(tester, layout: saved.withVisible(HomeSection.mixes, false));
      expect(find.byType(HomeStage), findsNothing);
      expect(_headings(tester), ['Quick play', 'Recently added']);
    });

    testWidgets('Top Picks starts with one of each kind', (tester) async {
      await _open(tester, width: 2200);
      final picks = _picks(tester);
      expect(picks.take(6), [
        'Genre 1 Mix',
        'Loved',
        'Record 1',
        'Genre 2 Mix',
        'Genre 3 Mix',
        'Genre 4 Mix',
      ]);
      expect(picks[6], 'Record 2');
      double left(String id) => tester.getTopLeft(_key(id)).dx;
      expect(left('mix:genre:Genre 1'), lessThan(left('loved')));
      expect(left('loved'), lessThan(left('album:downloaded:Record 1')));
      expect(_headings(tester), isNot(contains('Mixes for you')));
    });

    testWidgets('From your Library shows the albums Top Picks leaves', (
      tester,
    ) async {
      await _open(
        tester,
        width: 2200,
        height: 3000,
        settings: const AppSettings(listeningStatisticsEnabled: false),
        layout: const HomeLayout(shown: {'onRepeat'}),
      );
      expect(_headings(tester).last, 'From your Library');
      final shelf = tester.getTopLeft(find.text('From your Library')).dy;
      expect(_picks(tester), containsAll(['Record 1', 'Record 2', 'Record 3']));
      expect(tester.getTopLeft(find.text('Record 4')).dy, greaterThan(shelf));
      expect(_picks(tester), isNot(contains('Record 4')));
    });

    testWidgets('hold their places while they load', (tester) async {
      final loads = Completer<void>();
      await _open(tester, loads: loads.future);
      expect(tester.takeException(), isNull);
      final places = [
        for (final heading in _headings(tester))
          tester.getTopLeft(find.text(heading)),
      ];
      expect(places, hasLength(2));
      expect(find.byType(HomeStage), findsNothing);
      expect(_key('home-quick-play-grid'), findsNothing);
      expect(find.text('Edit Home'), findsNothing);

      loads.complete();
      await _settle(tester);
      expect([
        for (final heading in _headings(tester))
          tester.getTopLeft(find.text(heading)),
      ], places);
      expect(find.byType(HomeStage), findsOneWidget);
      expect(_key('home-quick-play-grid'), findsOneWidget);
    });

    testWidgets('Show all of Recently added opens the Library', (tester) async {
      final tabs = <ShellTab>[];
      ShellNavigationService.registerTabSelectionHandler(
        owner: tabs,
        handler: tabs.add,
      );
      addTearDown(
        () => ShellNavigationService.unregisterTabSelectionHandler(tabs),
      );
      await _open(tester);
      expect(findByTooltip('500 songs'), findsOneWidget);
      await tester.tap(find.text('Show all'));
      await _settle(tester);
      expect(tabs, [ShellTab.library]);
    });
  });

  group('the header', () {
    testWidgets('sits under the row of the window buttons at every size', (
      tester,
    ) async {
      for (final scale in [0.8, 1.0, 1.3]) {
        await _open(tester, scale: scale, titleBar: true);
        expect(tester.takeException(), isNull);
        for (final part in [_greeting(), _key('home-shortcut-chips')]) {
          // The window's row keeps its height at every Interface size.
          expect(tester.getRect(part).center.dy, greaterThan(52));
        }
      }
    });

    testWidgets('names the Shortcuts where they fit', (tester) async {
      // The test font is twice as wide as the app's.
      await _open(tester, width: 2200);
      final chips = _key('home-shortcut-chips');
      for (final name in [
        'Shuffle library',
        'Equalizer',
        'Listening statistics',
        'Network storage',
      ]) {
        expect(
          find.descendant(of: chips, matching: find.text(name)),
          findsOneWidget,
        );
      }
      await _open(tester, width: 1000);
      expect(find.text('Equalizer'), findsNothing);
      expect(findByTooltip('Equalizer'), findsOneWidget);
    });

    testWidgets('shows the arrivals on a line under the greeting', (
      tester,
    ) async {
      await _open(tester, content: const _Content(recent: 20, arrivals: 3));
      final status = tester.getRect(find.text('3 songs added since yesterday'));
      final greeting = tester.getRect(_greeting());
      expect(status.left, moreOrLessEquals(greeting.left, epsilon: 0.01));
      expect(status.top, greaterThan(greeting.bottom));
      expect(status.top - greeting.bottom, lessThan(24));
    });

    testWidgets('a Shortcut acts, and its menu changes, removes and resets', (
      tester,
    ) async {
      final home = await _open(tester, width: 2200);
      await tester.tap(find.text('Shuffle library'));
      await _settle(tester);
      expect(home.player.calls, ['shuffle']);

      await _rightClick(tester, find.text('Equalizer'));
      expect(find.text('Change shortcut'), findsOneWidget);
      await tester.tap(find.text('Remove shortcut'));
      await _settle(tester);
      expect(find.text('Equalizer'), findsNothing);
      expect(find.text('Network storage'), findsOneWidget);

      await _rightClick(tester, find.text('Network storage'));
      expect(find.text('Add shortcut'), findsOneWidget);
      await tester.tap(find.text('Reset shortcuts'));
      await _settle(tester);
      expect(find.text('Equalizer'), findsOneWidget);
    });

    testWidgets('keeps hidden Shortcuts out', (tester) async {
      await _open(tester, layout: const HomeLayout(hidden: {'shortcuts'}));
      expect(tester.takeException(), isNull);
      expect(_key('home-shortcut-chips'), findsNothing);
      expect(find.text('Quick play'), findsOneWidget);
    });
  });

  group('the pointer', () {
    for (final local in [false, true]) {
      testWidgets(
        'the hover shade lets contact reach album art (local: $local)',
        (tester) async {
          await _open(
            tester,
            content: const _Content(albums: 6),
            localAlbums: local,
            settings: const AppSettings(listeningStatisticsEnabled: false),
            layout: const HomeLayout(shown: {'onRepeat'}),
          );
          final artwork = find
              .descendant(
                of: find.byType(KickedCover),
                matching: find.byType(AlbumCoverPress),
              )
              .first;
          // In this ten-track album the sample need not be the first song.
          // Only the explicit local cover identifies the header image.
          final press = tester.widget<AlbumCoverPress>(artwork);
          expect(press.embeddedFile, isNull);
          expect(press.source, local ? '/missing/cover.png' : null);
          void reachesArt() {
            final result = tester.hitTestOnBinding(tester.getCenter(artwork));
            expect(
              result.path.map((entry) => entry.target),
              contains(tester.renderObject(artwork)),
            );
          }

          reachesArt();
          await _hover(tester, artwork);
          reachesArt();
        },
      );
    }

    testWidgets('a click plays a song with the others after it', (
      tester,
    ) async {
      final home = await _open(tester);
      await tester.tap(find.text('Quick 5'));
      await _settle(tester);
      expect(home.playback.paths, ['/music/Quick 5.flac']);
      expect(home.playback.queues.single, hasLength(12));
      await tester.tap(find.text('New 2'));
      await _settle(tester);
      expect(home.playback.paths.last, '/music/New 2.flac');
      expect(home.playback.queues.map((songs) => songs.length), [12, 20]);
    });

    testWidgets('brings up Play on a cover', (tester) async {
      final home = await _open(tester);
      final cover = _key('local_New 2');
      final play = find.descendant(of: cover, matching: findByTooltip('Play'));
      expect(play, findsNothing);
      await _hover(tester, cover);
      expect(play, findsOneWidget);
      expect(tester.getSize(play), const Size.square(44));
      await tester.tap(play);
      await _settle(tester);
      expect(home.playback.paths, ['/music/New 2.flac']);
    });

    testWidgets('swaps a song\'s length for More, which opens its menu', (
      tester,
    ) async {
      await _open(tester);
      final row = _key('home-quick-play-local_Quick 3');
      final more = find.descendant(of: row, matching: findByTooltip('More'));
      expect(more, findsNothing);
      await _hover(tester, row);
      await tester.tap(more);
      await _settle(tester);
      expect(find.text('Play next'), findsOneWidget);
      expect(find.text('Show details'), findsOneWidget);
    });

    testWidgets('a right click opens the menu of a recommended song', (
      tester,
    ) async {
      await _open(tester, content: const _Content(everything: true));
      expect(find.byType(FeedPreviewMark), findsOneWidget);
      await _rightClick(tester, find.text('Recommended song'));
      expect(find.byKey(const ValueKey('song-menu')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a right click opens the menus', (tester) async {
      await _open(tester, width: 2200);
      final menu = find.byKey(const ValueKey('song-menu'));
      Future<void> opens(
        String target,
        List<String> actions, {
        String? at,
      }) async {
        if (at == null) {
          await _rightClick(tester, find.text(target));
        } else {
          // A strip shows only the start of its picture.
          await tester.tapAt(
            tester.getTopLeft(_key(at)) + const Offset(24, 80),
            buttons: kSecondaryButton,
            kind: PointerDeviceKind.mouse,
          );
          await _settle(tester);
        }
        for (final action in actions) {
          // Play on the cover and a button's short word name themselves.
          final row = find.descendant(of: menu, matching: find.text(action));
          final button = find.descendant(
            of: menu,
            matching: findByTooltip(action),
          );
          expect(
            row.evaluate().isEmpty ? button : row,
            findsOneWidget,
            reason: '$target: $action',
          );
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await _settle(tester);
        expect(menu, findsNothing, reason: target);
      }

      await opens('Quick 2', ['Play next', 'Add to queue', 'Show details']);
      await opens('New 2', ['Play next', 'Add to queue', 'Show details']);
      await opens('Genre 1 Mix', [
        'Play',
        'Shuffle',
        'Play next',
        'Add to queue',
        'Open',
        'Save as playlist',
      ], at: 'mix:genre:Genre 1');
      await opens('Loved', [
        'Play',
        'Shuffle',
        'Open',
        'Pin to Home',
      ], at: 'loved');
      await opens('Record 1', [
        'Play',
        'Open',
        'Pin to Home',
      ], at: 'album:downloaded:Record 1');
    });

    testWidgets('the song on air is marked, and its cover pauses it', (
      tester,
    ) async {
      final home = await _open(
        tester,
        playing: const MediaItem(
          id: 'local_Quick 2',
          title: 'Quick 2',
          extras: {'source': '/music/Quick 2.flac'},
        ),
      );
      final row = _key('home-quick-play-local_Quick 2');
      // It alone has a wave, and room for it from the others in its box.
      expect(
        find.descendant(of: row, matching: find.byType(ProgressWave)),
        findsOneWidget,
      );
      expect(find.byType(ProgressWave), findsOneWidget);
      double height(int index) =>
          tester.getSize(_key('home-quick-play-local_Quick $index')).height;
      expect(height(2), moreOrLessEquals(48 + 3 * 8));
      expect(height(1), moreOrLessEquals(48 - 8));
      expect(height(5), 48);
      await tester.tapAt(tester.getRect(row).centerLeft + const Offset(24, 0));
      await _settle(tester);
      expect(home.player.calls, ['pause']);
      expect(home.playback.paths, isEmpty);
    });
  });

  group('the keyboard', () {
    /// The item the focus is on, by the key of its row or cover.
    String? focused() {
      String? key;
      primaryFocus?.context?.visitAncestorElements((element) {
        if (element.widget.key case ValueKey<String>(:final value)) {
          key = value;
          return false;
        }
        return true;
      });
      return key;
    }

    testWidgets('moves between items with the arrows and plays with Enter', (
      tester,
    ) async {
      final home = await _open(tester);
      Focus.of(
        tester.element(
          find.descendant(
            of: _key('home-quick-play-local_Quick 1'),
            matching: find.text('Quick 1'),
          ),
        ),
      ).requestFocus();
      await _settle(tester);
      expect(focused(), 'home-quick-play-local_Quick 1');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await _settle(tester);
      expect(focused(), 'home-quick-play-local_Quick 2');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await _settle(tester);
      expect(focused(), 'home-quick-play-local_Quick 6');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _settle(tester);
      expect(home.playback.paths, ['/music/Quick 6.flac']);
    });

    testWidgets('passes a shelf with one Tab', (tester) async {
      await _open(tester);
      Focus.of(tester.element(find.text('New 1'))).requestFocus();
      await _settle(tester);
      expect(focused(), 'local_New 1');
      // The focused cover offers Play as a pointed at one does.
      expect(
        find.descendant(
          of: _key('local_New 1'),
          matching: findByTooltip('Play'),
        ),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await _settle(tester);
      expect(focused(), 'local_New 2');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await _settle(tester);
      expect(focused(), isNot(startsWith('local_New')));
    });
  });

  group('Continue listening', () {
    const saved = _Content(quick: 16, recent: 20, trackCount: 90, saved: true);

    testWidgets('offers the saved session while nothing is loaded', (
      tester,
    ) async {
      final home = await _open(tester, content: saved);
      expect(tester.takeException(), isNull);
      expect(_picks(tester), ['Saved song']);
      expect(find.text('Saved song'), findsOneWidget);
      expect(find.text('Saved artist, 2:55 left'), findsOneWidget);
      final play = findByTooltip('Play');
      expect(play, findsOneWidget);
      await tester.tap(play);
      await _settle(tester);
      expect(home.player.calls, ['resume']);
    });

    testWidgets('leads the Top Picks before the mixes are read', (
      tester,
    ) async {
      final loads = Completer<void>();
      await _open(
        tester,
        content: const _Content(mixes: 2, loved: 1, saved: true),
        loads: loads.future,
      );
      expect(_picks(tester), ['Saved song', 'Loved']);
      loads.complete();
      await _settle(tester);
      expect(_picks(tester), [
        'Saved song',
        'Genre 1 Mix',
        'Loved',
        'Genre 2 Mix',
      ]);
    });

    testWidgets('folds away for the player and returns after it', (
      tester,
    ) async {
      final home = await _open(tester, content: saved);
      final open = tester.getTopLeft(find.text('Quick play')).dy;
      home.playing.add(_saved);
      await _settle(tester);
      await _settle(tester);
      expect(find.byType(HomeStage), findsNothing);
      final closed = tester.getTopLeft(find.text('Quick play')).dy;
      expect(closed, lessThan(open));

      home.playing.add(null);
      await _settle(tester);
      await _settle(tester);
      expect(find.text('Saved song'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Quick play')).dy, open);
    });

    testWidgets('stays away while its switch is off', (tester) async {
      await _open(
        tester,
        content: saved,
        settings: const AppSettings(homeContinueListening: false),
      );
      expect(find.text('Saved song'), findsNothing);
      expect(find.text('Quick play'), findsOneWidget);
    });
  });

  group('other devices keep their Home', () {
    for (final (name, size, desktop, mornye) in [
      ('a phone', const Size(400, 2400), false, false),
      ('a tablet', const Size(1000, 2400), false, false),
      ('a Mornye computer', const Size(1280, 2400), true, true),
      ('a Mornye phone', const Size(400, 2400), false, true),
    ]) {
      testWidgets(name, (tester) async {
        await _open(
          tester,
          width: size.width,
          height: size.height,
          desktop: desktop,
          mornye: mornye,
        );
        expect(tester.takeException(), isNull);
        expect(_key('home-shortcut-chips'), findsNothing);
        expect(find.text('Quick play'), findsOneWidget);
        expect(
          mornye ? find.text('Top Picks for You') : find.byType(HomeStage),
          findsOneWidget,
        );
      });
    }
  });
}
