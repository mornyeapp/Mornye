import 'package:audio_service/audio_service.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playing_playlist_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/main_shell.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/desktop_navigation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const landscapeTablet = Size(1280, 800);
const uprightTablet = Size(800, 1280);

/// Sets up the platform around [pumpTabletShell]; call it once in `main`.
void setUpTabletShell() {
  const backend = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late SchedulingStrategy schedulingStrategy;
  setUp(() {
    schedulingStrategy = SchedulerBinding.instance.schedulingStrategy;
    // Idle tab preloads otherwise poll between frames under fake time.
    SchedulerBinding.instance.schedulingStrategy =
        ({required priority, required scheduler}) => true;
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(backend, (_) async => null);
    debugDesktopPlatformOverride = false;
    desktopSidebarLink.value = null;
  });
  tearDown(() {
    SchedulerBinding.instance.schedulingStrategy = schedulingStrategy;
    messenger.setMockMethodCallHandler(backend, null);
    debugDesktopPlatformOverride = null;
    desktopSidebarLink.value = null;
  });
}

Future<void> settleShell(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

UserPlaylistCollection testPlaylist(int number, {String? cover}) =>
    UserPlaylistCollection(
      id: 'list-$number',
      name: 'List $number',
      coverImagePath: cover,
      createdAt: DateTime(2026, 1, number),
      // The Library lists the last changed first.
      updatedAt: DateTime(2026, 6, 28 - number),
      tracks: const [],
    );

/// The Material shell of a touch device in a window of [size], over a
/// library of [playlists].
Future<void> pumpTabletShell(
  WidgetTester tester, {
  required Size size,
  Stream<MediaItem?>? items,
  List<UserPlaylistCollection> playlists = const [],
  String? playingPlaylist,
  ThemeData? theme,
  bool rtl = false,
  double textScale = 1,
  bool reducedMotion = false,
  PlaybackState? playback,
  List<Override> overrides = const [],
  AppSettings settings = const AppSettings(
    searchProvider: 'example',
    hasSearchedBefore: true,
    // Settings then ends the bar.
    showRadioTab: false,
  ),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [GoRoute(path: '/', builder: (_, _) => const MainShell())],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        initialSettingsProvider.overrideWithValue(settings),
        settingsProvider.overrideWith(_Settings.new),
        extensionProvider.overrideWith(_Extensions.new),
        exploreProvider.overrideWith(_Explore.new),
        downloadHistoryProvider.overrideWith(_History.new),
        recentAccessProvider.overrideWith(_Recent.new),
        localLibraryProvider.overrideWith(_Local.new),
        libraryCollectionsProvider.overrideWith(() => _Collections(playlists)),
        repoProvider.overrideWith(_Repo.new),
        playingPlaylistProvider.overrideWith(() => _Playing(playingPlaylist)),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => items ?? Stream.value(null),
        ),
        playbackStateProvider.overrideWith(
          (ref) => Stream.value(playback ?? PlaybackState(playing: true)),
        ),
        ...overrides,
      ],
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: theme ?? AppTheme.dark(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: reducedMotion,
          ),
          child: Directionality(
            textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
            child: AppScaffoldMessenger(child: child!),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await settleShell(tester);
}

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => ref.read(initialSettingsProvider);
}

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(isInitialized: true);
}

class _Explore extends ExploreNotifier {
  @override
  ExploreState build() => const ExploreState();
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _Recent extends RecentAccessNotifier {
  @override
  RecentAccessState build() => const RecentAccessState(isLoaded: true);
}

class _Local extends LocalLibraryNotifier {
  @override
  LocalLibraryState build() => LocalLibraryState();
}

class _Repo extends RepoNotifier {
  @override
  RepoState build() => const RepoState(isInitialized: true);

  @override
  Future<void> initialize(String cacheDir) async {}
}

class _Collections extends LibraryCollectionsNotifier {
  _Collections(this.lists);

  final List<UserPlaylistCollection> lists;

  @override
  LibraryCollectionsState build() =>
      LibraryCollectionsState(isLoaded: true, playlists: lists);

  void show(List<UserPlaylistCollection> lists) =>
      state = LibraryCollectionsState(isLoaded: true, playlists: lists);
}

/// Changes the library's playlists under the shell.
void showPlaylists(WidgetTester tester, List<UserPlaylistCollection> lists) =>
    (ProviderScope.containerOf(
              tester.element(find.byType(MainShell)),
            ).read(libraryCollectionsProvider.notifier)
            as _Collections)
        .show(lists);

class _Playing extends PlayingPlaylist {
  _Playing(this.id);

  final String? id;

  @override
  String? build() => id;
}
