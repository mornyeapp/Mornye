import 'dart:math' as math;

import 'package:audio_service/audio_service.dart'
    show AudioProcessingState, MediaItem, PlaybackState;
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/home_pin.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/home_context_provider.dart';
import 'package:mornye/providers/home_first_provider.dart';
import 'package:mornye/providers/home_pins_provider.dart';
import 'package:mornye/providers/home_recommendations_provider.dart';
import 'package:mornye/providers/home_top_picks_provider.dart';
import 'package:mornye/providers/home_unfinished_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_mixes_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/system_volume_provider.dart';
import 'package:mornye/providers/weekly_releases_provider.dart';
import 'package:mornye/screens/home_first/home_first_flow.dart';
import 'package:mornye/screens/home_first/home_first_scope.dart';
import 'package:mornye/screens/home_first/home_places.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/services/library_mixes.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/services/user_profile_store.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/desktop/desktop_navigation.dart';
import 'package:mornye/widgets/desktop/desktop_now_playing.dart';
import 'package:mornye/widgets/desktop/desktop_player_bar.dart';
import 'package:mornye/widgets/desktop/desktop_shortcuts.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';
import 'package:mornye/widgets/desktop/keyboard_focus_ring.dart';
import 'package:mornye/widgets/desktop/library_drop_target.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixed_settings.dart';

const deskFolder = LocalLibrarySource(
  id: 'folder',
  path: '/home/someone/Music',
  displayName: '/home/someone/Music',
);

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

const _tabs = [
  (ShellTab.home, Icons.home_outlined, Icons.home, 'Home'),
  (ShellTab.search, Icons.search, Icons.search, 'Search'),
  (
    ShellTab.library,
    Icons.library_music_outlined,
    Icons.library_music,
    'Library',
  ),
  (ShellTab.radio, Icons.radio, Icons.radio, 'Radio'),
  (ShellTab.settings, Icons.settings_outlined, Icons.settings, 'Settings'),
];

/// A computer's window with an empty Home, whose Library a test fills.
class DeskFirstHome {
  DeskFirstHome(this.tester, {this.covers});

  final WidgetTester tester;

  /// A folder of numbered pictures to use as covers.
  final String? covers;
  final player = _Player();
  final tabs = <ShellTab>[];

  late final container = ProviderScope.containerOf(
    tester.element(find.byType(HomeTab)),
  );

  UnifiedLibraryItem song(int index) => UnifiedLibraryItem.fromLocalLibrary(
    LocalLibraryItem(
      id: 'song$index',
      trackName: 'Song $index',
      artistName: 'Artist $index',
      albumName: 'Album $index',
      filePath: '/music/$index.flac',
      coverPath: covers == null
          ? null
          : '$covers/${'${index % 21}'.padLeft(2, '0')}.png',
      duration: 200,
      scannedAt: DateTime.utc(2026, 12, 1),
    ),
  );

  LibraryMixView _mix(int index) => LibraryMixView(
    mix: LibraryMix(
      kind: LibraryMixKind.genre,
      key: 'Genre $index',
      label: 'Genre $index',
      artists: const ['Someone'],
      songIds: const [],
    ),
    items: [for (var i = 0; i < 4; i++) song(index * 4 + i)],
  );

  Future<void> open({
    Size size = const Size(1280, 800),
    int stored = 0,
    bool searches = false,
    bool still = false,
    bool playerOn = true,
    bool mornye = false,
    bool desktop = true,
    ValueNotifier<bool>? visible,
    HomeFirstRun run = HomeFirstRun.none,
    List<HomePin> pins = const [],
    Brightness brightness = Brightness.dark,
    Locale? locale,
    double scale = 1,
    double text = 1,
    TextDirection? direction,
  }) async {
    SharedPreferences.setMockInitialValues({});
    debugDesktopPlatformOverride = desktop;
    debugDesktopTitleBarInContentOverride = desktop;
    desktopSidebarCollapsed.value = false;
    desktopSidebarIcons.value = false;
    desktopPlayerDismissed.value = false;
    desktopPlayerTucked.value = false;
    addTearDown(() {
      debugDesktopPlatformOverride = null;
      debugDesktopTitleBarInContentOverride = null;
    });
    resize(size);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    ShellNavigationService.registerTabSelectionHandler(
      owner: this,
      handler: tabs.add,
    );
    addTearDown(
      () => ShellNavigationService.unregisterTabSelectionHandler(this),
    );
    const home = HomeTab();
    final page = visible == null
        ? home
        : ValueListenableBuilder(
            valueListenable: visible,
            child: home,
            builder: (context, shown, child) =>
                TickerMode(enabled: shown, child: child!),
          );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localLibraryProvider.overrideWith(DeskLibrary.new),
          _storedSongs.overrideWith(() => _Stored(stored)),
          homeFirstRunProvider.overrideWith(() => _Run(run)),
          homeLinkDeviceProvider.overrideWith((ref) => null),
          homePinsProvider.overrideWith(() => _Pins(pins)),
          homeRecommendationsProvider.overrideWith((ref) async => const []),
          homeNewReleasesProvider.overrideWith((ref) => Stream.value(const [])),
          settingsProvider.overrideWith(
            () => FixedSettingsNotifier(
              const AppSettings(
                homeFeedProvider: AppSettings.homeFeedProviderOff,
              ),
            ),
          ),
          extensionProvider.overrideWith(
            () => _Extensions([if (searches) _searching]),
          ),
          exploreProvider.overrideWith(_Explore.new),
          downloadHistoryProvider.overrideWith(_History.new),
          recentAccessProvider.overrideWith(_Recent.new),
          libraryCollectionsProvider.overrideWith(_Collections.new),
          libraryMixesProvider.overrideWith((ref) async {
            final count = ref.watch(_storedSongs);
            return [
              if (count >= 20)
                for (var i = 0; i < 4; i++) _mix(i),
            ];
          }),
          homeTopPicksProvider.overrideWith((ref) async => const []),
          homeRecentlyAddedProvider.overrideWith((ref) async {
            final count = ref.watch(_storedSongs);
            return (
              items: [
                for (var i = 0; i < math.min(count, 12); i++)
                  song(count - 1 - i),
              ],
              trackCount: count,
            );
          }),
          homeRecentlyPlayedProvider.overrideWith((ref) async => const []),
          homeOnRepeatProvider.overrideWith((ref) async => const []),
          homeLibraryAlbumsProvider.overrideWith((ref) async {
            final count = ref.watch(_storedSongs);
            return [
              for (var i = 0; i < math.min(count, 8); i++)
                LibraryBrowseEntry(
                  source: 'local',
                  cover: song(i).localCoverPath,
                  key: 'album$i',
                  name: 'Album $i',
                  artist: 'Artist $i',
                  samplePath: '',
                  trackCount: 10,
                ),
            ];
          }),
          homeIncompleteAlbumCountProvider.overrideWith((ref) async => 0),
          homeRecognizedMissingProvider.overrideWith((ref) async => 0),
          homeQuickSongsProvider.overrideWith((ref) async {
            final count = ref.watch(_storedSongs);
            return [for (var i = 0; i < math.min(count, 16); i++) song(i)];
          }),
          podcastInProgressProvider.overrideWith((ref) async => const []),
          podcastLatestProvider.overrideWith((ref) async => const []),
          audiobooksInProgressProvider.overrideWith((ref) async => const []),
          radioProvider.overrideWith(_Radio.new),
          playerUiEnabledProvider.overrideWithValue(playerOn),
          musicPlayerControllerProvider.overrideWithValue(player),
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream<MediaItem?>.value(ref.watch(_nowPlaying)),
          ),
          playbackStateProvider.overrideWith(
            (ref) => Stream.value(
              PlaybackState(
                playing: ref.watch(_nowPlaying) != null,
                processingState: AudioProcessingState.ready,
              ),
            ),
          ),
          playbackResumeProvider.overrideWith((ref) async => null),
          activeRemotePlaybackProvider.overrideWithValue(null),
          linkDevicesAvailableProvider.overrideWithValue(false),
          systemVolumeProvider.overrideWith((ref) => Stream.value(.5)),
          desktopSidebarPlaylistsProvider.overrideWithValue(const []),
          desktopSidebarProfileProvider.overrideWithValue(
            const UserProfile(name: 'Someone'),
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: mornye
              ? MornyeTheme.build(brightness)
              : brightness == Brightness.light
              ? AppTheme.light()
              : AppTheme.dark(),
          locale: locale,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: still,
              textScaler: TextScaler.linear(text),
            ),
            child: AdaptiveUiScaler(
              userScale: scale,
              child: Directionality(
                textDirection: direction ?? Directionality.of(context),
                child: AppScaffoldMessenger(
                  child: DesktopLibraryDropTarget(
                    child: !desktop
                        ? child!
                        : KeyboardFocusRing(
                            child: DesktopShortcuts(child: child!),
                          ),
                  ),
                ),
              ),
            ),
          ),
          home: !desktop
              ? page
              : Scaffold(
                  body: DesktopShellLayout(
                    destinations: [
                      for (final (tab, icon, chosen, label) in _tabs)
                        DesktopDestination(
                          tab: tab,
                          icon: icon,
                          selectedIcon: chosen,
                          label: label,
                        ),
                    ],
                    selected: ShellTab.home,
                    onSelected: tabs.add,
                    nowPlaying: const DesktopNowPlaying(),
                    body: page,
                  ),
                ),
        ),
      ),
    );
  }

  void resize(Size size) => tester.view.physicalSize = size;

  Future<void> run(double seconds) async {
    for (var frame = 0; frame < seconds * 30; frame++) {
      await tester.pump(const Duration(microseconds: 33333));
    }
    expect(tester.takeException(), isNull);
  }

  HomeFirstWidget get _view =>
      tester.widget(find.bySubtype<HomeFirstWidget>()) as HomeFirstWidget;

  HomeFirstController get controller => _view.controller;

  HomePlaces get places => controller.places!;

  /// The middle of the place at [index], from the top left, on the screen.
  Offset place(int index) => tester
      .renderObject<RenderBox>(
        find.descendant(
          of: find.bySubtype<HomeFirstWidget>(),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is CustomPaint && widget.painter is HomePlacesPainter,
          ),
        ),
      )
      .localToGlobal(places.middleOf(places.places[index]));

  /// The folder scan has read [read] of [total] files, and [stored] of its
  /// songs are in the Library.
  void scan(int read, int total, {int stored = 0, bool done = false}) {
    library.put(
      LocalLibraryState(
        isScanning: !done,
        scannedFiles: read,
        scanTotalFiles: total,
        scanProgress: total == 0 ? 0 : read / total * 100,
        scanningSourceId: done ? null : deskFolder.id,
        sources: const [deskFolder],
        totalCount: stored,
      ),
    );
    container.read(_storedSongs.notifier).put(stored);
  }

  DeskLibrary get library =>
      container.read(localLibraryProvider.notifier) as DeskLibrary;

  void pin(HomePin pin) =>
      (container.read(homePinsProvider.notifier) as _Pins).put([pin]);

  void play(int index) => container
      .read(_nowPlaying.notifier)
      .put(
        MediaItem(
          id: 'play$index',
          title: 'Play $index',
          artist: 'Someone',
          duration: const Duration(minutes: 3),
          artUri: covers == null ? null : Uri.file('$covers/05.png'),
        ),
      );

  DropTarget get _window => tester.widget(find.byType(DropTarget));

  void hold(Offset? at) {
    final details = DropEventDetails(
      localPosition: at ?? Offset.zero,
      globalPosition: at ?? Offset.zero,
    );
    at == null
        ? _window.onDragExited!(details)
        : _window.onDragUpdated!(details);
  }

  /// Lets [path] go at [at], and waits for the disk to be looked at.
  Future<void> drop(Offset at, String path) => tester.runAsync(() async {
    _window.onDragDone!(
      DropDoneDetails(
        files: [DropItemFile(path)],
        localPosition: at,
        globalPosition: at,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 60));
  });

  Future<void> press(LogicalKeyboardKey key) => tester.sendKeyEvent(key);
}

/// Says what was asked of it, and shows what a test puts in it.
class DeskLibrary extends LocalLibraryNotifier {
  final added = <String>[];
  final scans = <String>[];

  @override
  LocalLibraryState build() => LocalLibraryState();

  void put(LocalLibraryState next) => state = next;

  @override
  Future<LocalLibrarySource> addSource({
    required String path,
    required String displayName,
    String? bookmark,
    String? volumeId,
    bool isRemovable = false,
  }) async {
    added.add(path);
    return LocalLibrarySource(id: path, path: path, displayName: displayName);
  }

  @override
  Future<void> startSourceScan(
    String sourceId, {
    bool forceFullScan = false,
    bool notify = true,
    bool waitForCurrentScan = false,
  }) async => scans.add(sourceId);
}

class _Stored extends Notifier<int> {
  _Stored(this.first);

  final int first;

  @override
  int build() => first;

  void put(int next) => state = next;
}

final _storedSongs = NotifierProvider<_Stored, int>(() => _Stored(0));

class _Playing extends Notifier<MediaItem?> {
  @override
  MediaItem? build() => null;

  void put(MediaItem next) => state = next;
}

final _nowPlaying = NotifierProvider<_Playing, MediaItem?>(_Playing.new);

class _Run extends HomeFirstRunNotifier {
  _Run(this.first);

  final HomeFirstRun first;

  @override
  HomeFirstRun build() => first;
}

class _Pins extends HomePinsNotifier {
  _Pins(this.initial);

  final List<HomePin> initial;

  @override
  List<HomePin> build() => initial;

  void put(List<HomePin> next) => state = next;
}

class _Player extends MusicPlayerController {
  int shuffles = 0;
  final toggles = <bool>[];

  @override
  Future<bool> shuffleLibrary({String? artist}) async {
    shuffles++;
    return true;
  }

  @override
  Future<void> togglePlayPause(bool isPlaying) async => toggles.add(isPlaying);
}

class _Extensions extends ExtensionNotifier {
  _Extensions(this.extensions);

  final List<Extension> extensions;

  @override
  ExtensionState build() =>
      ExtensionState(extensions: extensions, isInitialized: true);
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

class _Radio extends RadioNotifier {
  @override
  RadioState build() => RadioState(isLoaded: true);
}
