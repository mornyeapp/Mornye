import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/home_context_provider.dart';
import 'package:mornye/providers/home_recommendations_provider.dart';
import 'package:mornye/providers/home_top_picks_provider.dart';
import 'package:mornye/providers/library_mixes_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/preview_player_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/weekly_releases_provider.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/services/library_mixes.dart';
import 'package:mornye/services/music_player_runtime.dart';
import 'package:mornye/services/suggestion_outcomes.dart';
import 'package:mornye/services/weekly_releases.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/home_feed/feed_page.dart';
import 'package:mornye/widgets/home_feed/feed_picks.dart';
import 'package:mornye/widgets/home_feed/feed_podium.dart';
import 'package:mornye/widgets/home_feed/feed_preview.dart';
import 'package:mornye/widgets/home_feed/feed_songs.dart';
import 'package:mornye/widgets/home_feed/feed_wall.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/tooltip_finder.dart';

Track _song(String name, {bool preview = true}) => Track(
  id: name,
  name: name,
  artistName: 'By $name',
  albumName: 'Album',
  duration: 200,
  coverUrl: 'https://example.com/$name.jpg',
  previewUrl: preview ? 'https://example.com/$name.mp3' : null,
);

List<Track> _list(String name, int count) => [
  for (var i = 1; i <= count; i++) _song('$name $i'),
];

class _Daily extends Notifier<List<Track>> {
  static List<Track> first = const [];

  @override
  List<Track> build() => first;

  void drop(Set<String> names) => state = [
    for (final track in state)
      if (!names.contains(track.name)) track,
  ];
}

final _daily = NotifierProvider<_Daily, List<Track>>(_Daily.new);

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(
    isInitialized: true,
    extensions: [
      Extension(
        id: 'example-a',
        name: 'example-a',
        displayName: 'Example A',
        version: '1.0.0',
        description: '',
        enabled: true,
        status: 'loaded',
        hasDownloadProvider: true,
      ),
    ],
  );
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

  @override
  Future<DownloadHistoryItem?> findExistingTrackAsync(
    HistoryLookupRequest request,
  ) async => null;
}

class _Recent extends RecentAccessNotifier {
  @override
  RecentAccessState build() => const RecentAccessState(isLoaded: true);
}

class _Queue extends DownloadQueueNotifier {
  final added = <String>[];

  @override
  DownloadQueueState build() => DownloadQueueState();

  void put(Track track, DownloadStatus status) => state = state.copyWith(
    items: [
      DownloadItem(
        id: track.id,
        track: track,
        service: 'example-a',
        status: status,
        progress: 0.4,
        createdAt: DateTime(2026),
      ),
    ],
  );

  @override
  String addToQueue(
    Track track,
    String service, {
    String? qualityOverride,
    String? playlistName,
    int? playlistPosition,
    bool keepBoth = false,
  }) {
    added.add(track.name);
    return track.id;
  }

  @override
  void addMultipleToQueue(
    List<Track> tracks,
    String service, {
    String? qualityOverride,
    String? playlistName,
    List<int?>? playlistPositions,
  }) => added.addAll([for (final track in tracks) track.name]);
}

/// Plays without an audio engine.
class _Preview extends PreviewPlayerController {
  @override
  PreviewPlayerState build() => const PreviewPlayerState();

  @override
  Future<void> toggle(String? url, {PreviewLinkRefresh? refresh}) async =>
      state = state.isActiveUrl(url) && state.status == PreviewStatus.playing
      ? state.copyWith(status: PreviewStatus.paused)
      : PreviewPlayerState(
          activeUrl: url,
          status: PreviewStatus.playing,
          position: const Duration(seconds: 6),
          duration: const Duration(seconds: 30),
        );
}

class _Outcomes extends SuggestionOutcomes {
  final shown = <(String, int)>[];
  final acted = <(String, SuggestionAction)>[];

  @override
  void recommendationShown({
    required String artist,
    required String title,
    required int rank,
    int? sourceRank,
    double? fit,
  }) => shown.add((title, rank));

  @override
  void recommendationActed({
    required String artist,
    required String title,
    required SuggestionAction action,
  }) => acted.add((title, action));
}

class _Home {
  final queue = _Queue();
  final preview = _Preview();
  final outcomes = _Outcomes();
  final inSight = ValueNotifier(true);
}

Future<_Home> _open(
  WidgetTester tester,
  List<Track> daily, {
  Size size = const Size(393, 852),
  bool mornye = false,
  double text = 1,
  Map<String, FutureOr<List<Track>>> genres = const {},
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  _Daily.first = daily;
  final home = _Home();
  addTearDown(home.inSight.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        homeRecommendationsProvider.overrideWith(
          (ref) async => ref.watch(_daily),
        ),
        homeGenreRecommendationsProvider.overrideWith(
          (ref, genre) => genres[genre] ?? const [],
        ),
        libraryMixesProvider.overrideWith(
          (ref) async => [
            for (final genre in genres.keys)
              LibraryMixView(
                mix: LibraryMix(
                  kind: LibraryMixKind.genre,
                  key: genre,
                  label: 'Genre $genre',
                  artists: const ['Someone'],
                  songIds: const [],
                ),
                items: const [],
              ),
          ],
        ),
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(
            const AppSettings(
              homeFeedProvider: AppSettings.homeFeedProviderOff,
              defaultService: 'example-a',
              askQualityBeforeDownload: false,
            ),
          ),
        ),
        musicPlayerRuntimeProvider.overrideWith((ref) {
          final runtime = MusicPlayerRuntime(
            dependencies: PlaybackDependencies(
              createSuggestionOutcomes: () => home.outcomes,
            ),
          );
          ref.onDispose(runtime.dispose);
          return runtime;
        }),
        previewPlayerProvider.overrideWith(() => home.preview),
        downloadQueueProvider.overrideWith(() => home.queue),
        downloadHistoryProvider.overrideWith(_History.new),
        downloadHistoryBatchExistsProvider.overrideWith(
          (ref, request) async => <String>{},
        ),
        extensionProvider.overrideWith(_Extensions.new),
        exploreProvider.overrideWith(_Explore.new),
        recentAccessProvider.overrideWith(_Recent.new),
        homeOfflineProvider.overrideWith((ref) => Stream.value(false)),
        homeLinkDeviceProvider.overrideWithValue(null),
        homeHiResAlbumsProvider.overrideWith((ref) async => const []),
        homeNewReleasesProvider.overrideWith(
          (ref) => Stream.value(const <WeeklyRelease>[]),
        ),
        homeTopPicksProvider.overrideWith((ref) async => const <ExploreItem>[]),
        homeRecentlyAddedProvider.overrideWith(
          (ref) async => (items: const <UnifiedLibraryItem>[], trackCount: 0),
        ),
        homeRecentlyPlayedProvider.overrideWith((ref) async => const []),
        homeOnRepeatProvider.overrideWith((ref) async => const []),
        homeQuickSongsProvider.overrideWith((ref) async => const []),
        homeLibraryAlbumsProvider.overrideWith((ref) async => const []),
        playerUiEnabledProvider.overrideWithValue(true),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream.value(null),
        ),
        playbackResumeProvider.overrideWith((ref) async => null),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: ValueListenableBuilder(
          valueListenable: home.inSight,
          builder: (context, inSight, child) =>
              TickerMode(enabled: inSight, child: child!),
          child: const HomeTab(mode: HomeTabMode.browse),
        ),
      ),
    ),
  );
  await _settle(tester);
  return home;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

/// Waits until the covers that never came are given up.
Future<void> _leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 12));
}

Future<void> _openPage(WidgetTester tester) async {
  await tester.tap(
    find.text(isDesktopPlatform ? 'Show all' : 'Recommended for you'),
  );
  await _settle(tester);
}

Future<void> _reach(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    250,
    maxScrolls: 60,
    scrollable: find
        .descendant(
          of: find.byType(FeedPage).last,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        )
        .first,
  );
  await _settle(tester);
}

Finder _rowOf(String song) =>
    find.ancestor(of: find.text(song), matching: find.byType(FeedSongRow));

Finder _downloadOf(String song) =>
    find.descendant(of: _rowOf(song), matching: findByTooltip('Download'));

void main() {
  group('the columns', () {
    test('hold every song and end at one height', () {
      for (final width in [280.0, 361.0, 768.0, 1248.0, 1900.0]) {
        for (var count = 1; count <= 25; count++) {
          final layout = PicksLayout.of(count: count, width: width, row: 64);
          final reason = '$count songs in $width';
          expect(layout.sizes.reduce((a, b) => a + b), count, reason: reason);
          expect(layout.sizes.first, lessThanOrEqualTo(4), reason: reason);
          for (var i = 0; i < layout.sizes.length; i++) {
            expect(layout.sizes[i], greaterThan(0), reason: reason);
            expect(
              layout.leadIn(i) + (layout.sizes[i] - 1) * 66,
              moreOrLessEquals(layout.height),
              reason: reason,
            );
            expect(layout.leadIn(i) - layout.lead, greaterThan(-0.01));
          }
          expect(layout.column, lessThanOrEqualTo(width), reason: reason);
        }
      }
    });

    test('the day fills a computer, and a phone shows that more follow', () {
      final computer = PicksLayout.of(count: 12, width: 1248, row: 64);
      expect(computer.sizes, [4, 4, 4]);
      expect(computer.column * 3 + 24, moreOrLessEquals(1248));

      final phone = PicksLayout.of(count: 12, width: 361, row: 64);
      expect(phone.shown, 1);
      expect(phone.column, lessThan(361 - 12));

      final one = PicksLayout.of(count: 3, width: 361, row: 64);
      expect(one.sizes, [3]);
      expect(one.column, 361);
    });

    test('rows alone are as tall as their number', () {
      for (var count = 1; count <= 12; count++) {
        final layout = PicksLayout.of(
          count: count,
          width: 768,
          row: 64,
          more: 80,
          large: false,
        );
        expect(layout.height, layout.sizes.first * 66 - 2);
      }
    });
  });

  testWidgets('a press lets a song be heard, its button downloads it', (
    tester,
  ) async {
    final home = await _open(tester, _list('Song', 4));
    // Top Picks is the page's large picture.
    expect(find.byType(FeedLeadSong), findsNothing);
    expect(find.byType(FeedSongRow), findsNWidgets(4));
    expect(home.outcomes.shown, [
      for (var i = 1; i <= 4; i++) ('Song $i', i - 1),
    ]);

    await tester.tap(find.text('Song 2'));
    await _settle(tester);
    expect(home.preview.state.activeUrl, 'https://example.com/Song 2.mp3');
    expect(home.outcomes.acted, [('Song 2', SuggestionAction.previewed)]);
    expect(home.queue.added, isEmpty);

    // Again, and it is quiet.
    await tester.tap(find.text('Song 2'));
    await _settle(tester);
    expect(home.preview.state.status, PreviewStatus.paused);

    await tester.tap(_downloadOf('Song 3'));
    await _settle(tester);
    expect(home.queue.added, ['Song 3']);
    expect(home.outcomes.acted.last, ('Song 3', SuggestionAction.downloaded));

    await tester.longPress(find.text('Song 4'));
    await _settle(tester);
    expect(find.text('Wishlist'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _leave(tester);
  });

  testWidgets('a song without a preview opens its menu', (tester) async {
    final home = await _open(tester, [
      _song('Song 1'),
      _song('Quiet', preview: false),
    ]);
    expect(find.byType(FeedPreviewMark), findsOneWidget);
    await tester.tap(find.text('Quiet'));
    await _settle(tester);
    expect(find.text('Wishlist'), findsOneWidget);
    expect(home.preview.state.activeUrl, isNull);
    await _leave(tester);
  });

  testWidgets('a song downloaded here stays until Home is out of sight', (
    tester,
  ) async {
    final home = await _open(tester, _list('Song', 4));
    final daily = ProviderScope.containerOf(
      tester.element(find.byType(HomeTab)),
    ).read(_daily.notifier);
    final place = tester.getTopLeft(find.text('Song 3'));
    await tester.tap(_downloadOf('Song 2'));
    await _settle(tester);
    daily.drop({'Song 2'});
    await _settle(tester);
    expect(find.text('Song 2'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Song 3')), place);

    home.inSight.value = false;
    await tester.pump();
    home.inSight.value = true;
    await _settle(tester);
    expect(find.text('Song 2'), findsNothing);
    expect(find.text('Song 3'), findsOneWidget);

    // One that came in some other way leaves at once.
    daily.drop({'Song 3'});
    await _settle(tester);
    expect(find.text('Song 3'), findsNothing);
    expect(tester.takeException(), isNull);
    await _leave(tester);
  });

  testWidgets('the line about a download moves no song that is in view', (
    tester,
  ) async {
    final songs = _list('Song', 4);
    final home = await _open(tester, songs, size: const Size(393, 380));
    final page = find.byType(CustomScrollView).first;
    final line = find.text('1 downloading', skipOffstage: false);
    await tester.drag(page, const Offset(0, -400));
    await _settle(tester);
    final place = tester.getTopLeft(find.text('Song 3')).dy;
    home.queue.put(songs[1], DownloadStatus.downloading);
    await _settle(tester);
    expect(line, findsOneWidget);
    expect(tester.getTopLeft(find.text('Song 3')).dy, closeTo(place, 0.01));

    // It is there on the way back.
    await tester.drag(page, const Offset(0, 600));
    await _settle(tester);
    expect(line.hitTestable(), findsOneWidget);
    final below = tester.getTopLeft(find.text('Song 1'));
    home.queue.put(songs[1], DownloadStatus.failed);
    await _settle(tester);
    expect(line, findsNothing);
    expect(tester.getTopLeft(find.text('Song 1')).dy, lessThan(below.dy));
    await _leave(tester);
  });

  testWidgets('the page has the whole day under its covers, then the genres', (
    tester,
  ) async {
    final home = await _open(
      tester,
      _list('Song', 12),
      genres: {
        'rock': _list('Rock', 9),
        'jazz': _list('Jazz', 3),
        'soul': Completer<List<Track>>().future,
      },
    );
    await _openPage(tester);
    expect(find.byType(FeedWall), findsOneWidget);
    expect(find.text('12 songs · Based on your Library'), findsOneWidget);
    // No chart: nothing is numbered.
    expect(tester.widget<FeedPodium>(find.byType(FeedPodium)).ranked, isFalse);
    expect(find.text('1'), findsNothing);
    expect(find.text('Song 1').last, findsOneWidget);

    await _reach(tester, find.text('Genre rock'));
    await _reach(tester, find.text('Genre jazz'));
    await _reach(tester, find.byType(FeedPicksSkeleton));
    expect(find.text('Genre soul'), findsOneWidget);

    // Learning hears of the day's songs only.
    await tester.tap(find.text('Jazz 2').first);
    await _settle(tester);
    expect(home.preview.state.activeUrl, 'https://example.com/Jazz 2.mp3');
    expect(home.outcomes.acted, isEmpty);
    expect(tester.takeException(), isNull);
    await _leave(tester);
  });

  testWidgets('a genre with more songs opens as its own page', (tester) async {
    final home = await _open(
      tester,
      _list('Song', 2),
      genres: {'rock': _list('Rock', 9), 'jazz': _list('Jazz', 3)},
    );
    await _openPage(tester);
    // Two covers make no wall, and the page still says where it comes from.
    expect(find.byType(FeedWall), findsNothing);
    expect(find.text('Based on your Library'), findsOneWidget);

    // Three songs are all in sight already.
    expect(findByTooltip('Show all: Genre jazz'), findsNothing);
    await tester.tap(findByTooltip('Show all: Genre rock'));
    await _settle(tester);
    expect(find.text('9 songs'), findsOneWidget);
    await tester.tap(findByTooltip('Download All (9)'));
    await _settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Download'),
      ),
    );
    await _settle(tester);
    expect(home.queue.added, [for (var i = 1; i <= 9; i++) 'Rock $i']);
    expect(home.outcomes.acted, isEmpty);
    await _leave(tester);
  });

  testWidgets('the songs of the page stay while it is open', (tester) async {
    await _open(tester, _list('Song', 6));
    final daily = ProviderScope.containerOf(
      tester.element(find.byType(HomeTab)),
    ).read(_daily.notifier);
    await _openPage(tester);
    daily.drop({'Song 2', 'Song 3'});
    await _settle(tester);
    expect(find.text('6 songs · Based on your Library'), findsOneWidget);
    expect(find.text('Song 2'), findsWidgets);
    await _leave(tester);
  });

  testWidgets('Mornye keeps its shelf', (tester) async {
    await _open(tester, _list('Song', 4), mornye: true);
    expect(find.text('Recommended for you'), findsOneWidget);
    expect(find.byType(FeedPicks), findsNothing);
    await _leave(tester);
  });

  for (final (name, size, desktop) in const [
    ('a narrow phone', Size(320, 640), false),
    ('a phone', Size(412, 892), false),
    ('a phone on its side', Size(844, 390), false),
    ('a tablet', Size(800, 1280), false),
    ('a wide tablet', Size(1280, 800), false),
    ('a small window', Size(520, 600), true),
    ('a computer', Size(1440, 900), true),
  ]) {
    testWidgets('it fits $name', (tester) async {
      if (desktop) debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      for (final text in [1.0, 2.0]) {
        for (final count in [1, 2, 3, 7, 12]) {
          final reason = '$count songs, text of $text';
          await _open(
            tester,
            _list('A rather long song title', count),
            size: size,
            text: text,
            genres: {'rock': _list('Rock', 5)},
          );
          expect(tester.takeException(), isNull, reason: reason);
          expect(find.byType(FeedSongRow), findsWidgets, reason: reason);
          if (count == 2 || count == 12) {
            await _openPage(tester);
            expect(tester.takeException(), isNull, reason: reason);
            await _reach(tester, find.text('Genre rock'));
            expect(tester.takeException(), isNull, reason: reason);
          }
          await _leave(tester);
        }
      }
      debugDesktopPlatformOverride = null;
    });
  }
}
