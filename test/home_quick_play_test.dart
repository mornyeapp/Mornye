import 'dart:async';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/home_layout.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/home_recommendations_provider.dart';
import 'package:mornye/providers/home_top_picks_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_mixes_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/weekly_releases_provider.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/screens/settings/home_layout_page.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/weekly_releases.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/library_playback_recorder.dart';
import 'support/no_spoken_shelves.dart';
import 'support/tooltip_finder.dart';

UnifiedLibraryItem _song(String name, {String? album, String? artist}) =>
    UnifiedLibraryItem.fromLocalLibrary(
      LocalLibraryItem(
        id: name,
        trackName: name,
        artistName: artist ?? 'Artist of $name',
        albumName: album ?? 'Album of $name',
        filePath: '/music/$name.flac',
        scannedAt: DateTime.utc(2026, 10, 1),
      ),
    );

final _nine = [for (var index = 1; index <= 9; index++) _song('Quick $index')];

const _grid = ValueKey('home-quick-play-grid');
const _box9Key = ValueKey('home-quick-play-local_Quick 9');
const _home = HomeTab(mode: HomeTabMode.browse);
const _noFeed = AppSettings(homeFeedProvider: AppSettings.homeFeedProviderOff);

class _PendingPlayer extends MusicPlayerController {
  final result = Completer<bool>();
  int requests = 0;

  @override
  Future<bool> resumeSavedSession() {
    requests++;
    return result.future;
  }

  @override
  Future<bool> shuffleLibrary({String? artist}) => result.future;
}

List<Override> _overrides(
  AppSettings settings, {
  required bool player,
  required bool saved,
}) => [
  homeRecommendationsProvider.overrideWith((ref) async => const <Track>[]),
  homeNewReleasesProvider.overrideWith(
    (ref) => Stream.value(const <WeeklyRelease>[]),
  ),
  settingsProvider.overrideWith(() => FixedSettingsNotifier(settings)),
  extensionProvider.overrideWith(_Extensions.new),
  exploreProvider.overrideWith(_Explore.new),
  downloadHistoryProvider.overrideWith(_History.new),
  recentAccessProvider.overrideWith(_Recent.new),
  libraryCollectionsProvider.overrideWith(_Collections.new),
  libraryMixesProvider.overrideWith((ref) async => const []),
  homeTopPicksProvider.overrideWith((ref) async => const <ExploreItem>[]),
  homeRecentlyAddedProvider.overrideWith(
    (ref) async => (items: [_song('Newest')], trackCount: 10),
  ),
  homeRecentlyPlayedProvider.overrideWith((ref) async => const []),
  homeOnRepeatProvider.overrideWith((ref) async => const []),
  homeLibraryAlbumsProvider.overrideWith((ref) async => const []),
  ...noSpokenShelves,
  playerUiEnabledProvider.overrideWithValue(player),
  currentMediaItemProvider.overrideWithBuild(
    (ref, notifier) => Stream<MediaItem?>.value(null),
  ),
  playbackResumeProvider.overrideWith(
    (ref) async => saved
        ? (
            media: const PlayableMedia(
              id: 'network://nas/Album/song.flac',
              source: 'network://nas/Album/song.flac',
              title: 'Saved song',
              artist: 'Artist',
            ),
            position: const Duration(seconds: 23),
          )
        : null,
  ),
];

Future<void> _settle(WidgetTester tester) async {
  for (var frame = 0; frame < 8; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<ScrollPosition> _scrollToEnd(WidgetTester tester, Element from) async {
  final vertical = Scrollable.of(from, axis: Axis.vertical).position;
  await tester.scrollUntilVisible(
    find.text('Edit Home'),
    220,
    scrollable: find.byWidget(vertical.context.storageContext.widget),
  );
  await _settle(tester);
  return vertical;
}

/// Opens [page] in a [width] wide window with [songs] as the Quick play
/// picks. [reads] counts how often Home asked for them.
Future<void> _open(
  WidgetTester tester,
  Widget page, {
  List<UnifiedLibraryItem>? songs,
  AppSettings settings = _noFeed,
  bool mornye = false,
  bool player = true,
  bool saved = true,
  bool desktop = false,
  double width = 400,
  double height = 2000,
  List<int>? reads,
  List<Override> overrides = const [],
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  if (desktop) {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ..._overrides(settings, player: player, saved: saved),
        homeQuickSongsProvider.overrideWith((ref) async {
          reads?.add(1);
          return songs ?? _nine;
        }),
        ...overrides,
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: page,
      ),
    ),
  );
  await _settle(tester);
}

double _top(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text)).dy;

/// The fill of the grid's song `Quick [index]` at rest.
ShapeDecoration _fill(WidgetTester tester, int index) => tester
    .widgetList<DecoratedBox>(
      find.descendant(
        of: find.byKey(ValueKey('home-quick-play-local_Quick $index')),
        matching: find.byType(DecoratedBox),
      ),
    )
    .map((box) => box.decoration)
    .whereType<ShapeDecoration>()
    .first;

/// The box of the grid's song `Quick [index]`.
Rect _box(WidgetTester tester, int index) =>
    tester.getRect(find.byKey(ValueKey('home-quick-play-local_Quick $index')));

void main() {
  group('the day\'s stretches', () {
    test('a small Library is read whole', () {
      expect(homeQuickSongStretches(0, '2026-11-23'), [(offset: 0, limit: 90)]);
      expect(homeQuickSongStretches(90, '2026-11-23'), [
        (offset: 0, limit: 90),
      ]);
    });

    test('a large one gives three stretches that move with the day', () {
      final today = homeQuickSongStretches(5000, '2026-11-23');
      expect(today, hasLength(3));
      for (final (:offset, :limit) in today) {
        expect(limit, 30);
        expect(offset, inInclusiveRange(0, 5000 - 30));
      }
      expect(homeQuickSongStretches(5000, '2026-11-23'), today);
      expect(homeQuickSongStretches(5000, '2026-11-24'), isNot(today));
    });
  });

  group('the picks', () {
    List<String> names(List<UnifiedLibraryItem> songs) => [
      for (final song in songs) song.trackName,
    ];

    final pool = [for (var index = 1; index <= 40; index++) _song('P$index')];

    test('played songs lead in their order, the pool fills to nine', () {
      final played = [_song('A'), _song('B'), _song('C')];
      final picks = homeQuickSongPicks(
        played: played,
        pool: pool,
        day: '2026-11-23',
      );
      expect(picks, hasLength(9));
      expect(names(picks).take(3), ['A', 'B', 'C']);
      expect(names(picks).toSet(), hasLength(9));
    });

    test('nine played songs need no pool, more are cut', () {
      final played = [
        for (var index = 1; index <= 12; index++) _song('$index'),
      ];
      expect(names(homeQuickSongPicks(played: played, pool: pool, day: 'd')), [
        for (var index = 1; index <= 9; index++) '$index',
      ]);
    });

    test('a song is never shown twice', () {
      final picks = homeQuickSongPicks(
        played: [pool[3], pool[3], pool[7]],
        pool: pool.take(9).toList(),
        day: '2026-11-23',
      );
      expect(names(picks).take(2), ['P4', 'P8']);
      expect(names(picks).toSet(), hasLength(picks.length));
      expect(picks, hasLength(9));
    });

    test('the day sets the order, not how the Library was read', () {
      List<String> on(String day, List<UnifiedLibraryItem> pool) =>
          names(homeQuickSongPicks(played: const [], pool: pool, day: day));
      expect(on('2026-11-23', pool), on('2026-11-23', pool.reversed.toList()));
      expect(on('2026-11-23', pool), isNot(on('2026-11-24', pool)));
    });

    test('other albums come before a second song of one', () {
      final picks = homeQuickSongPicks(
        played: const [],
        pool: [
          for (var index = 1; index <= 20; index++)
            _song('Same $index', album: 'One album', artist: 'One artist'),
          for (var index = 1; index <= 8; index++) _song('Other $index'),
        ],
        day: '2026-11-23',
      );
      expect(picks, hasLength(9));
      expect(
        names(picks).where((name) => name.startsWith('Other')),
        hasLength(8),
      );
    });

    test('songs already shown keep their tiles while the Library grows', () {
      final shown = homeQuickSongPicks(
        played: const [],
        pool: pool.take(12).toList(),
        day: '2026-11-23',
      );
      List<String> after(List<UnifiedLibraryItem> still) => names(
        homeQuickSongPicks(
          played: const [],
          shown: still,
          pool: pool.skip(12).toList(),
          day: '2026-11-23',
        ),
      );
      expect(after(shown), names(shown));
      expect(after(shown.skip(1).toList()).take(8), names(shown).skip(1));
    });

    test('a shown second song of an album makes room for another album', () {
      final picks = homeQuickSongPicks(
        played: const [],
        shown: [
          _song('Same 1', album: 'One album', artist: 'One artist'),
          _song('Same 2', album: 'One album', artist: 'One artist'),
        ],
        pool: pool,
        day: '2026-11-23',
      );
      expect(names(picks).first, 'Same 1');
      expect(names(picks), isNot(contains('Same 2')));
    });

    test('a small Library gives what it has', () {
      final picks = homeQuickSongPicks(
        played: const [],
        pool: [_song('Only'), _song('Two')],
        day: '2026-11-23',
      );
      expect(names(picks).toSet(), {'Only', 'Two'});
    });
  });

  group('Home', () {
    for (final mornye in [false, true]) {
      final style = mornye ? 'Mornye' : 'Material';
      testWidgets('$style keeps a scrolled-away card only while resuming', (
        tester,
      ) async {
        final controller = _PendingPlayer();
        await _open(
          tester,
          ProviderScope(
            overrides: [
              musicPlayerControllerProvider.overrideWithValue(controller),
              homeRecommendationsProvider.overrideWith(
                (ref) async => [for (final song in _nine) song.toTrack()],
              ),
            ],
            child: _home,
          ),
          mornye: mornye,
          height: 440,
        );
        final container = ProviderScope.containerOf(
          tester.element(find.byType(HomeTab)),
        );
        final before = container.read(playbackResumeProvider.future);
        await tester.tap(findByTooltip('Play').first);
        await tester.pump();
        expect(controller.requests, 1);
        final saved = tester.element(find.text('Saved song'));
        final vertical = await _scrollToEnd(tester, saved);
        expect(saved.mounted, isTrue);
        controller.result.complete(true);
        await _settle(tester);
        expect(
          container.read(playbackResumeProvider.future),
          isNot(same(before)),
        );
        expect(saved.mounted, isFalse);
        vertical.jumpTo(0);
        await _settle(tester);
        expect(find.text('Saved song'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    for (final shuffle in [false, true]) {
      final action = shuffle ? 'Shuffle library' : 'Quick 1';
      testWidgets('$action reports failure after its row scrolls away', (
        tester,
      ) async {
        final player = _PendingPlayer();
        final play = Completer<void>();
        await _open(
          tester,
          ProviderScope(
            overrides: [
              musicPlayerControllerProvider.overrideWithValue(player),
              playbackProvider.overrideWith(
                () => LibraryPlaybackRecorder(pending: play.future),
              ),
              homeRecommendationsProvider.overrideWith(
                (ref) async => [_song('Suggestion').toTrack()],
              ),
              homeNewReleasesProvider.overrideWith(
                (ref) => Stream.value([
                  WeeklyRelease(
                    id: 'release',
                    name: 'Release',
                    artist: 'Artist',
                    providerId: 'example',
                    date: DateTime(2026, 11),
                  ),
                ]),
              ),
            ],
            child: _home,
          ),
          saved: false,
          height: 440,
        );
        final tile = tester.element(find.text(action));
        await tester.tap(find.text(action));
        // The ripple keeps its row until it has gone.
        await _settle(tester);
        await _scrollToEnd(tester, tile);
        expect(tile.mounted, isFalse);
        if (shuffle) {
          player.result.complete(false);
        } else {
          play.completeError(StateError('File missing'));
        }
        await _settle(tester);
        expect(
          find.textContaining(
            shuffle ? 'Your library is empty' : 'Cannot open file',
          ),
          findsOneWidget,
        );
      });
    }

    for (final (device, width, mornye) in [
      ('phone', 393.0, true),
      ('tablet', 960.0, true),
      ('Material phone', 393.0, false),
      ('Material tablet', 960.0, false),
    ]) {
      testWidgets('$device builds nearby shelves and restores their scroll', (
        tester,
      ) async {
        final firstSections = [
          HomeSection.recentlyAdded,
          HomeSection.quickPlay,
          HomeSection.recommended,
          HomeSection.continueListening,
          HomeSection.newReleases,
        ];
        final order = [
          ...firstSections,
          ...HomeSection.values.where(
            (section) => !firstSections.contains(section),
          ),
        ];
        final layout = const HomeLayout()
            .withOrder(order)
            .withVisible(HomeSection.topPicks, false);
        var release = 0;
        await _open(
          tester,
          ProviderScope(
            overrides: [
              homeRecentlyAddedProvider.overrideWith(
                (ref) async => (items: _nine, trackCount: _nine.length),
              ),
              homeRecommendationsProvider.overrideWith(
                (ref) async => [for (final song in _nine) song.toTrack()],
              ),
              homeNewReleasesProvider.overrideWith(
                (ref) => Stream.value([
                  WeeklyRelease(
                    id: 'release',
                    name: 'Last shelf album ${++release}',
                    artist: 'Artist',
                    providerId: 'example',
                    date: DateTime(2026, 11),
                  ),
                ]),
              ),
            ],
            child: _home,
          ),
          mornye: mornye,
          width: width,
          height: 640,
          settings: _noFeed.copyWith(homeLayout: layout),
        );
        const headings = [
          'Recently added',
          'Quick play',
          'Recommended for you',
          'Continue listening',
          'New releases',
        ];
        expect(
          headings.where((title) => find.text(title).evaluate().isNotEmpty),
          [
            'Recently added',
            'Quick play',
            if (width >= 600 || !mornye) 'Recommended for you',
          ],
        );
        expect(find.textContaining('Last shelf album'), findsNothing);

        // A new album on a distant shelf leaves the mounted songs alone.
        final container = ProviderScope.containerOf(
          tester.element(find.byType(HomeTab)),
        );
        final titles = find.textContaining(RegExp(r'^Quick \d'));
        final before = tester.widgetList<Text>(titles).toList();
        expect(before, isNotEmpty);
        container.invalidate(homeNewReleasesProvider);
        await _settle(tester);
        expect(release, 2);
        expect(tester.widgetList<Text>(titles), before);

        final recent = find.byKey(
          const PageStorageKey(HomeSection.recentlyAdded),
        );
        ScrollPosition recentPosition() => tester
            .state<ScrollableState>(
              find.descendant(of: recent, matching: find.byType(Scrollable)),
            )
            .position;
        final vertical = Scrollable.of(
          tester.element(find.text('Recently added')),
          axis: Axis.vertical,
        ).position;
        recentPosition().jumpTo(180);
        await tester.pump();
        await tester.scrollUntilVisible(
          find.text('Last shelf album 2'),
          260,
          scrollable: find.byWidget(vertical.context.storageContext.widget),
        );
        expect(find.text('Recently added'), findsNothing);
        vertical.jumpTo(0);
        await _settle(tester);
        expect(recentPosition().pixels, 180);

        final settings = container.read(settingsProvider.notifier);
        settings.setHomeLayout(
          layout.withOrder([order[1], order[0], ...order.skip(2)]),
        );
        await _settle(tester);
        expect(
          _top(tester, 'Quick play'),
          lessThan(_top(tester, 'Recently added')),
        );
        expect(recentPosition().pixels, 180);
        final originalHeight = tester.getSize(recent).height;
        settings.setHomeSectionVisible(HomeSection.recentlyAdded, false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        final shrinkingHeight = tester.getSize(recent).height;
        expect(shrinkingHeight, greaterThan(0));
        expect(shrinkingHeight, lessThan(originalHeight));
        await _settle(tester);
        expect(find.text('Recently added'), findsNothing);
        settings.setHomeSectionVisible(HomeSection.recentlyAdded, true);
        await _settle(tester);
        expect(recentPosition().pixels, 180);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Quick play and Recently added update independently', (
      tester,
    ) async {
      var revision = 0;
      var picks = _nine;
      await _open(
        tester,
        ProviderScope(
          overrides: [
            homeQuickSongsProvider.overrideWith((ref) async => picks),
            homeRecentlyAddedProvider.overrideWith(
              (ref) async => (
                items: [_song('Download ${++revision}')],
                trackCount: revision,
              ),
            ),
          ],
          child: _home,
        ),
      );
      expect(find.text('Download 1'), findsOneWidget);
      final titles = find.textContaining(RegExp(r'^Quick \d'));
      final before = tester.widgetList<Text>(titles).toList();
      expect(before, hasLength(6));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomeTab)),
      );
      container.invalidate(homeRecentlyAddedProvider);
      await _settle(tester);
      final download = tester.widget<Text>(find.text('Download 2'));
      expect(tester.widgetList<Text>(titles), before);
      picks = [_song('Today')];
      container.invalidate(homeQuickSongsProvider);
      await _settle(tester);
      expect(find.text('Today'), findsOneWidget);
      expect(tester.widget<Text>(find.text('Download 2')), same(download));
    });

    testWidgets('a phone shows six songs in two columns under the shortcuts', (
      tester,
    ) async {
      await _open(tester, _home);
      expect(tester.takeException(), isNull);
      expect(
        _top(tester, 'Saved song'),
        lessThan(_top(tester, 'Shuffle library')),
      );
      expect(
        _top(tester, 'Shuffle library'),
        lessThan(_top(tester, 'Quick play')),
      );
      expect(find.byKey(_grid), findsOneWidget);

      Rect box(int index) => _box(tester, index);
      for (final row in [1, 3, 5]) {
        expect(box(row).top, box(row + 1).top);
        expect(box(row).left, box(1).left);
        expect(box(row + 1).left, box(2).left);
      }
      // Tiles as tall as a cover, eight apart, from the page margin.
      expect(box(1).height, 56);
      expect(box(1).width, box(2).width);
      expect(box(2).left - box(1).right, 8);
      expect(box(3).top - box(1).bottom, 8);
      expect(box(5).top - box(3).bottom, 8);
      expect(box(1).left, 16);
      expect(box(2).right, moreOrLessEquals(384, epsilon: 1));
      expect(find.text('Quick 7'), findsNothing);
      // The cover is flush with the tile's start; the title sits beside it.
      for (var index = 1; index <= 6; index++) {
        final title = tester.getRect(find.text('Quick $index'));
        expect(box(index).contains(title.topLeft), isTrue);
        expect(title.left, greaterThanOrEqualTo(box(index).left + 56));
      }
      expect(find.text('Artist of Quick 1'), findsNothing);
      // Quiet fills, rounded at 14.
      final tile = _fill(tester, 1);
      final scheme = Theme.of(tester.element(find.byKey(_grid))).colorScheme;
      expect(tile.color, scheme.surfaceContainerLow);
      expect(
        (tile.shape as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(14),
      );
    });

    // A 393 dp phone at the Interface sizes 1.15 and 1.3, and a 360 dp one
    // at 1.3: two columns while a title keeps its room, then one.
    for (final (width, columns) in [(341.0, 2), (302.0, 1), (277.0, 1)]) {
      testWidgets('a phone ${width.round()} wide sets $columns column(s)', (
        tester,
      ) async {
        await _open(tester, _home, width: width);
        expect(tester.takeException(), isNull);
        final first = _box(tester, 1);
        final second = _box(tester, 2);
        if (columns == 2) {
          expect(second.top, first.top);
          expect(second.left, greaterThan(first.right));
        } else {
          expect(second.left, first.left);
          expect(second.top, greaterThan(first.bottom));
          expect(find.text('Artist of Quick 1'), findsOneWidget);
        }
        // Every title keeps more room than a short word beside its cover.
        final title = tester.getRect(find.text('Quick 1'));
        expect(first.right - title.left, greaterThanOrEqualTo(64));
      });
    }

    testWidgets('a tap plays that song with the others after it', (
      tester,
    ) async {
      final player = LibraryPlaybackRecorder();
      await _open(
        tester,
        _home,
        overrides: [playbackProvider.overrideWith(() => player)],
      );
      await tester.tap(
        find.byKey(const ValueKey('home-quick-play-local_Quick 5')),
      );
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(player.starts, [4]);
      expect(player.paths, ['/music/Quick 5.flac']);
      // The queue is the six songs a phone shows.
      expect(player.queues.single, [
        for (var index = 1; index <= 6; index++) '/music/Quick $index.flac',
      ]);
    });

    testWidgets('fewer songs leave the last row short', (tester) async {
      await _open(tester, _home, songs: _nine.take(3).toList());
      expect(tester.takeException(), isNull);
      expect(find.text('Quick 3'), findsOneWidget);
      expect(find.text('Quick 4'), findsNothing);
      expect(_box(tester, 3).left, _box(tester, 1).left);
      expect(_box(tester, 3).width, _box(tester, 1).width);
    });

    testWidgets('no songs, no section', (tester) async {
      await _open(tester, _home, songs: const []);
      expect(tester.takeException(), isNull);
      expect(find.text('Quick play'), findsNothing);
      expect(find.text('Shuffle library'), findsOneWidget);
    });

    testWidgets('a hidden section is not read either', (tester) async {
      final reads = <int>[];
      await _open(
        tester,
        _home,
        reads: reads,
        settings: AppSettings(
          homeFeedProvider: AppSettings.homeFeedProviderOff,
          homeLayout: const HomeLayout().withVisible(
            HomeSection.quickPlay,
            false,
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Quick play'), findsNothing);
      expect(reads, isEmpty);
    });

    testWidgets('another app as the player leaves it out', (tester) async {
      final reads = <int>[];
      await _open(tester, _home, player: false, reads: reads);
      expect(tester.takeException(), isNull);
      expect(find.text('Quick play'), findsNothing);
      expect(reads, isEmpty);
    });

    testWidgets('Mornye shows the grid too', (tester) async {
      await _open(tester, _home, mornye: true);
      expect(tester.takeException(), isNull);
      expect(find.text('Quick play'), findsOneWidget);
      expect(find.byKey(_grid), findsOneWidget);
      // Boxes start under the section title, as Mornye's shelves do.
      expect(
        _box(tester, 1).left,
        tester.getTopLeft(find.text('Quick play')).dx,
      );
      expect(_box(tester, 1).top, _box(tester, 2).top);
      expect(_box(tester, 2).left - _box(tester, 1).right, 4);
      // Mornye keeps nine square covers, three across.
      expect(_box(tester, 3).top, _box(tester, 1).top);
      expect(_box(tester, 4).top, greaterThan(_box(tester, 1).bottom));
      expect(_box(tester, 1).width, _box(tester, 1).height);
      expect(find.byKey(_box9Key), findsOneWidget);
      expect(find.byKey(const ValueKey('home-shortcut-pills')), findsNothing);
    });

    testWidgets('a phone on its side lays the songs out as a shelf', (
      tester,
    ) async {
      await _open(tester, _home, width: 900, height: 400);
      expect(tester.takeException(), isNull);
      expect(find.text('Quick play'), findsOneWidget);
      expect(find.byKey(_grid), findsNothing);
      expect(
        tester.getTopLeft(find.text('Quick 1')).dy,
        tester.getTopLeft(find.text('Quick 4')).dy,
      );
      expect(find.text('Artist of Quick 1'), findsOneWidget);
    });

    for (final (width, columns, shown) in [(800.0, 3, 9), (1280.0, 4, 8)]) {
      testWidgets('a tablet ${width.round()} wide sets $shown songs in '
          '$columns columns of compact tiles', (tester) async {
        await _open(tester, _home, width: width);
        expect(tester.takeException(), isNull);
        expect(find.byKey(_grid), findsOneWidget);
        expect(find.text('Quick $shown'), findsOneWidget);
        expect(find.text('Quick ${shown + 1}'), findsNothing);
        // Rows of [columns] tiles, eight apart, from margin to margin.
        expect(_box(tester, columns).top, _box(tester, 1).top);
        expect(_box(tester, columns + 1).left, _box(tester, 1).left);
        expect(_box(tester, columns + 1).top - _box(tester, 1).bottom, 8);
        expect(_box(tester, 2).left - _box(tester, 1).right, 8);
        expect(_box(tester, 1).left, 16);
        expect(
          _box(tester, columns).right,
          moreOrLessEquals(width - 16, epsilon: 1),
        );
        // The phone's quiet tile, as tall as its cover, gains the artist.
        expect(_box(tester, 1).height, 56);
        expect(find.text('Artist of Quick 1'), findsOneWidget);
        final tile = _fill(tester, 1);
        final scheme = Theme.of(tester.element(find.byKey(_grid))).colorScheme;
        expect(tile.color, scheme.surfaceContainerLow);
        expect(
          (tile.shape as RoundedRectangleBorder).borderRadius,
          BorderRadius.circular(14),
        );
      });
    }

    testWidgets('a computer sets nine songs in three boxes of rows', (
      tester,
    ) async {
      await _open(tester, _home, desktop: true, width: 1280);
      expect(tester.takeException(), isNull);
      expect(find.byKey(_grid), findsOneWidget);
      // Down each box, then on to the next.
      expect(_box(tester, 3).left, _box(tester, 1).left);
      expect(_box(tester, 2).top, _box(tester, 1).bottom);
      expect(_box(tester, 4).top, _box(tester, 1).top);
      expect(_box(tester, 4).left, greaterThan(_box(tester, 1).right));
      expect(_box(tester, 9).top, _box(tester, 3).top);
    });

    testWidgets('a landscape tablet\'s top stays above it', (tester) async {
      await _open(tester, _home, width: 1280);
      expect(tester.takeException(), isNull);
      expect(
        _top(tester, 'Saved song'),
        lessThan(_top(tester, 'Shuffle library')),
      );
      expect(
        _top(tester, 'Shuffle library'),
        lessThan(_top(tester, 'Quick play')),
      );
    });

    testWidgets('on a landscape tablet each section keeps its own place in '
        'the person\'s order', (tester) async {
      await _open(
        tester,
        _home,
        width: 1280,
        settings: AppSettings(
          homeFeedProvider: AppSettings.homeFeedProviderOff,
          homeLayout: const HomeLayout().withOrder([
            HomeSection.quickPlay,
            HomeSection.shortcuts,
            HomeSection.continueListening,
            HomeSection.mixes,
          ]),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        _top(tester, 'Quick play'),
        lessThan(_top(tester, 'Shuffle library')),
      );
      expect(
        _top(tester, 'Shuffle library'),
        lessThan(_top(tester, 'Saved song')),
      );
    });
  });

  group('wide Home', () {
    final recommended = homeRecommendationsProvider.overrideWith(
      (ref) async => [for (final song in _nine) song.toTrack()],
    );
    Finder tileOf(String title) =>
        find.ancestor(of: find.text(title), matching: find.byType(InkWell));
    double radiusOf(WidgetTester tester, String title) =>
        (tester
                    .widget<ClipRRect>(
                      find
                          .descendant(
                            of: tileOf(title).first,
                            matching: find.byType(ClipRRect),
                          )
                          .first,
                    )
                    .borderRadius
                as BorderRadius)
            .topLeft
            .x;

    testWidgets('a Material tablet takes the phone headings, shelves and '
        'quiet Edit', (tester) async {
      await _open(
        tester,
        ProviderScope(overrides: [recommended], child: _home),
        width: 1280,
        saved: false,
      );
      expect(tester.takeException(), isNull);
      final theme = Theme.of(tester.element(find.text('Quick play')));
      expect(
        tester.widget<Text>(find.text('Quick play')).style?.fontSize,
        theme.textTheme.titleLarge?.fontSize,
      );
      // A heading that opens a page gives under a press.
      expect(
        find.ancestor(
          of: find.text('Recommended for you'),
          matching: find.byType(ExpressivePressable),
        ),
        findsOneWidget,
      );
      expect(tester.getSize(tileOf('Newest').first).width, 148);
      expect(radiusOf(tester, 'Newest'), 16);
      await tester.ensureVisible(find.text('Edit Home'));
      expect(
        tester
            .renderObject<RenderParagraph>(find.text('Edit Home'))
            .text
            .style
            ?.color,
        theme.colorScheme.onSurfaceVariant,
      );
    });

    testWidgets('TV keeps its shelf, tiles and grid of shortcuts', (
      tester,
    ) async {
      debugAndroidTvOverride = true;
      addTearDown(() => debugAndroidTvOverride = null);
      await _open(tester, _home, width: 1280, saved: false);
      expect(tester.takeException(), isNull);
      expect(find.byKey(_grid), findsNothing);
      expect(find.byKey(const ValueKey('home-shortcut-pills')), findsNothing);
      expect(find.text('Shortcuts'), findsOneWidget);
      expect(tester.getSize(tileOf('Newest').first).width, 120);
      expect(radiusOf(tester, 'Newest'), 20);
    });

    testWidgets('Mornye on a tablet keeps its own shelves', (tester) async {
      await _open(tester, _home, width: 1280, mornye: true, saved: false);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('home-shortcut-pills')), findsNothing);
      expect(tester.getSize(tileOf('Newest').first).width, 160);
      expect(radiusOf(tester, 'Newest'), 10);
    });
  });

  group('Edit Home', () {
    testWidgets('lists Quick play after Shortcuts', (tester) async {
      await _open(tester, const HomeLayoutPage());
      expect(tester.takeException(), isNull);
      expect(
        find.text(
          'Songs you play most and the day\'s picks from your Library, one '
          'tap from playing',
        ),
        findsOneWidget,
      );
      expect(
        _top(tester, 'Top Picks for You'),
        lessThan(_top(tester, 'Shortcuts')),
      );
      expect(_top(tester, 'Shortcuts'), lessThan(_top(tester, 'Quick play')));
    });

    testWidgets('leaves it out while another app is the player', (
      tester,
    ) async {
      await _open(tester, const HomeLayoutPage(), player: false);
      expect(tester.takeException(), isNull);
      expect(find.text('Quick play'), findsNothing);
      expect(find.text('Shortcuts'), findsOneWidget);
    });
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
