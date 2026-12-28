import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/app_crash_report.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/home_layout.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/app_crash_provider.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/home_context_provider.dart';
import 'package:mornye/providers/home_recommendations_provider.dart';
import 'package:mornye/providers/home_status_provider.dart';
import 'package:mornye/providers/home_top_picks_provider.dart';
import 'package:mornye/providers/home_unfinished_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_mixes_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/weekly_releases_provider.dart';
import 'package:mornye/providers/wishlist_owned_provider.dart';
import 'package:mornye/screens/home_first/desk/home_first_desk.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/weekly_releases.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/app_crash_banner.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

const _track = Track(
  id: 'example-provider:song',
  name: 'Song',
  artistName: 'Artist',
  albumName: 'Album',
  duration: 180,
);

CollectionTrackEntry _wish(int index) => CollectionTrackEntry(
  key: 'example-provider:song-$index',
  track: _track,
  addedAt: DateTime.utc(2026),
);

DownloadItem _item(String id, DownloadStatus status, {double progress = 0}) =>
    DownloadItem(
      id: id,
      track: _track.copyWith(id: 'track-$id', name: 'Song $id'),
      service: 'example-provider',
      status: status,
      progress: progress,
      createdAt: DateTime.utc(2026),
      error: status == DownloadStatus.failed ? 'failed' : null,
    );

final _crash = AppCrashReport.fromMap({
  'id': 'crash-1',
  'timestamp': DateTime.utc(2026, 11, 30).millisecondsSinceEpoch,
  'reason': 'crash',
  'description': 'Example fault',
});

class _Collections extends LibraryCollectionsNotifier {
  _Collections(this.initial);
  final List<CollectionTrackEntry> initial;
  @override
  LibraryCollectionsState build() =>
      LibraryCollectionsState(wishlist: initial, isLoaded: true);
}

class _Queue extends DownloadQueueNotifier {
  _Queue(this.initial);
  final List<DownloadItem> initial;
  final retries = <bool>[];
  @override
  DownloadQueueState build() =>
      const DownloadQueueState().copyWith(items: initial, isPaused: true);
  @override
  Future<void> retryAllFailed({bool networkOnly = false}) async {
    retries.add(networkOnly);
    state = state.copyWith(items: const []);
  }
}

class _Crash extends AppCrashNotifier {
  _Crash(this.report);
  final AppCrashReport? report;
  @override
  Future<AppCrashReport?> build() async => report;
  @override
  Future<void> markShown(String id) async {}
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

/// Home with only the given app-only blocks.
Widget _home({
  bool mornye = true,
  bool player = true,
  bool resume = false,
  bool linkDevice = false,
  bool downloading = false,
  HomeArrivals arrivals = (count: 0, sinceYesterday: false),
  _Queue? queue,
  List<CollectionTrackEntry> wishlist = const [],
  Widget child = const HomeTab(mode: HomeTabMode.browse),
}) => ProviderScope(
  overrides: [
    homeNewReleasesProvider.overrideWith(
      (ref) => Stream.value(const <WeeklyRelease>[]),
    ),
    homeRecommendationsProvider.overrideWith((ref) async => const <Track>[]),
    settingsProvider.overrideWith(
      () => FixedSettingsNotifier(
        AppSettings(
          homeFeedProvider: AppSettings.homeFeedProviderOff,
          homeLayout: const HomeLayout().withVisible(
            HomeSection.unfinished,
            true,
          ),
        ),
      ),
    ),
    extensionProvider.overrideWith(_Extensions.new),
    exploreProvider.overrideWith(_Explore.new),
    downloadHistoryProvider.overrideWith(_History.new),
    recentAccessProvider.overrideWith(_Recent.new),
    libraryMixesProvider.overrideWith((ref) async => const []),
    libraryMixesStartupProvider.overrideWithBuild((ref, notifier) => true),
    homeTopPicksProvider.overrideWith((ref) async => const <ExploreItem>[]),
    homeRecentlyAddedProvider.overrideWith(
      (ref) async => (items: const <UnifiedLibraryItem>[], trackCount: 0),
    ),
    homeRecentlyPlayedProvider.overrideWith((ref) async => const []),
    homeOnRepeatProvider.overrideWith((ref) async => const []),
    homeQuickSongsProvider.overrideWith((ref) async => const []),
    homeLibraryAlbumsProvider.overrideWith((ref) async => const []),
    playerUiEnabledProvider.overrideWithValue(player),
    currentMediaItemProvider.overrideWithBuild(
      (ref, notifier) => Stream<MediaItem?>.value(null),
    ),
    playbackResumeProvider.overrideWith(
      (ref) async => resume
          ? (
              media: const PlayableMedia(
                id: '/music/saved.flac',
                source: '/music/saved.flac',
                title: 'Saved song',
                artist: 'Artist',
                duration: Duration(minutes: 4),
              ),
              position: const Duration(minutes: 1),
            )
          : null,
    ),
    playbackPlayingProvider.overrideWith((ref) => false),
    libraryCollectionsProvider.overrideWith(() => _Collections(wishlist)),
    wishlistOwnedKeysProvider.overrideWith((ref) async => const {}),
    downloadQueueProvider.overrideWith(() => queue ?? _Queue(const [])),
    homeIncompleteAlbumCountProvider.overrideWith((ref) async => 0),
    homeRecognizedMissingProvider.overrideWith((ref) async => 0),
    homeLinkDeviceProvider.overrideWithValue(
      linkDevice
          ? (name: 'Example phone', count: 1, phone: true, hosting: true)
          : null,
    ),
    homeArrivalsProvider.overrideWithValue(arrivals),
    homeActiveDownloadsProvider.overrideWithValue(0),
    homeQueueSummaryProvider.overrideWithValue(
      downloading
          ? (currentId: 'now', active: 2, waiting: 1, failed: 0, paused: false)
          : (currentId: null, active: 0, waiting: 0, failed: 0, paused: false),
    ),
    homeFinishedTodayProvider.overrideWithValue(0),
    downloadQueueLookupProvider.overrideWithValue(
      DownloadQueueLookup.fromItems(
        downloading
            ? [_item('now', DownloadStatus.downloading, progress: 0.42)]
            : const [],
      ),
    ),
    appCrashProvider.overrideWith(() => _Crash(_crash)),
  ],
  child: MaterialApp(
    theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  ),
);

Future<void> _open(
  WidgetTester tester,
  Widget home, {
  bool desktop = true,
}) async {
  debugDesktopPlatformOverride = desktop;
  addTearDown(() => debugDesktopPlatformOverride = null);
  tester.view.physicalSize = const Size(1400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(home);
  for (var frame = 0; frame < 8; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

double? _fontSize(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style?.fontSize;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Mornye on a computer', () {
    testWidgets('lists loose ends as flat 13 pt rows with glyph actions', (
      tester,
    ) async {
      final queue = _Queue([_item('failed', DownloadStatus.failed)]);
      await _open(tester, _home(wishlist: [_wish(0)], queue: queue));
      expect(tester.takeException(), isNull);

      expect(find.byType(SettingsGroup), findsNothing);
      const wishlist = '1 wishlist song you do not have yet';
      expect(_fontSize(tester, wishlist), 13);
      final row = find
          .ancestor(of: find.text(wishlist), matching: find.byType(Semantics))
          .first;
      expect(tester.getSize(row).height, lessThanOrEqualTo(36));
      expect(tester.getSize(row).width, lessThanOrEqualTo(560));

      final retry = find.byKey(const ValueKey('home-unfinished-retry'));
      expect(tester.getSize(retry), const Size.square(28));
      await tester.tap(retry);
      await tester.pump();
      expect(queue.retries, [false]);
    });

    testWidgets('shows Continue listening without a card, with the Play '
        'capsule', (tester) async {
      await _open(tester, _home(resume: true));
      expect(tester.takeException(), isNull);

      expect(_fontSize(tester, 'Saved song'), 15);
      expect(
        find.ancestor(of: find.text('Saved song'), matching: find.byType(Ink)),
        findsNothing,
      );
      expect(find.widgetWithText(HeaderFilledButton, 'Play'), findsOneWidget);
      final progress = tester.widget<AppProgressIndicator>(
        find.byType(AppProgressIndicator),
      );
      expect(progress.minHeight, 3);
    });

    testWidgets('names the Link device in a flat row', (tester) async {
      await _open(tester, _home(linkDevice: true));
      expect(find.byType(SettingsGroup), findsNothing);
      expect(_fontSize(tester, 'Connected to Example phone'), 13);
    });

    testWidgets('shows the queue as flat rows with a thin track', (
      tester,
    ) async {
      await _open(tester, _home(player: false, downloading: true));
      expect(tester.takeException(), isNull);
      expect(find.byType(SettingsGroup), findsNothing);
      expect(_fontSize(tester, 'Song now'), 13);
      final progress = tester.widget<AppProgressIndicator>(
        find.byType(AppProgressIndicator),
      );
      expect(progress.minHeight, 3);
      expect(progress.value, closeTo(0.42, 0.001));
    });

    testWidgets('says Home is empty as every page does', (tester) async {
      await _open(tester, _home());
      expect(tester.takeException(), isNull);
      // The shared gray notice: a 13 pt title and one accent capsule.
      expect(find.byType(EmptyState), findsOneWidget);
      expect(
        find.widgetWithText(HeaderFilledButton, 'Add a folder'),
        findsNothing,
      );
      expect(_fontSize(tester, 'Nothing here yet'), 13);
      expect(
        find.widgetWithText(DesktopPushButton, 'Add a folder'),
        findsOneWidget,
      );
    });

    testWidgets('sets the status line at 13 pt', (tester) async {
      await _open(tester, _home(arrivals: (count: 3, sinceYesterday: true)));
      expect(_fontSize(tester, '3 songs added since yesterday'), 13);
    });

    testWidgets('notes a crash without a red card', (tester) async {
      await _open(tester, _home(child: const AppCrashBanner()));
      expect(tester.takeException(), isNull);
      expect(find.byType(AppContentCard), findsNothing);
      expect(find.text('Example fault'), findsOneWidget);
      expect(find.byType(HeaderFilledButton), findsOneWidget);
    });
  });

  group('elsewhere nothing changes', () {
    for (final (name, mornye, desktop) in [
      ('a Mornye phone', true, false),
      ('the Material desktop', false, true),
    ]) {
      testWidgets('$name keeps the grouped rows', (tester) async {
        await _open(
          tester,
          _home(mornye: mornye, wishlist: [_wish(0)]),
          desktop: desktop,
        );
        expect(tester.takeException(), isNull);
        expect(
          find.text('1 wishlist song you do not have yet'),
          findsOneWidget,
        );
        // The Material computer has its own box of rows.
        expect(
          find.byType(SettingsGroup),
          desktop ? findsNothing : findsWidgets,
        );
      });

      testWidgets('$name keeps its empty page', (tester) async {
        await _open(tester, _home(mornye: mornye), desktop: desktop);
        expect(tester.takeException(), isNull);
        expect(
          find.byType(desktop ? HomeFirstDesk : EmptyState),
          findsOneWidget,
        );
        expect(find.byType(HeaderFilledButton), findsNothing);
      });

      testWidgets('$name keeps the red crash card', (tester) async {
        await _open(
          tester,
          _home(mornye: mornye, child: const AppCrashBanner()),
          desktop: desktop,
        );
        expect(find.byType(AppContentCard), findsOneWidget);
      });
    }
  });
}
