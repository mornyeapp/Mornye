import 'dart:async';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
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
import 'package:mornye/services/library_mixes.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/weekly_releases.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/audio_quality_badges.dart' show ExplicitCutMark;
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart' show SettingsItem;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/no_spoken_shelves.dart';

final _song = UnifiedLibraryItem.fromLocalLibrary(
  LocalLibraryItem(
    id: 'song',
    trackName: 'Example song',
    artistName: 'Artist',
    albumName: 'Album',
    filePath: '/music/example.flac',
    scannedAt: DateTime.utc(2026, 10, 1),
  ),
);

List<Override> _overrides(
  AppSettings settings, {
  List<UnifiedLibraryItem>? songs,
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
    (ref) async => (items: songs ?? [_song], trackCount: songs?.length ?? 1),
  ),
  homeRecentlyPlayedProvider.overrideWith((ref) async => const []),
  homeOnRepeatProvider.overrideWith((ref) async => const []),
  homeQuickSongsProvider.overrideWith((ref) async => const []),
  homeLibraryAlbumsProvider.overrideWith((ref) async => const []),
  playerUiEnabledProvider.overrideWithValue(true),
  currentMediaItemProvider.overrideWithBuild(
    (ref, notifier) => Stream<MediaItem?>.value(null),
  ),
  playbackResumeProvider.overrideWith((ref) async => null),
  ...noSpokenShelves,
];

Widget _app(
  Widget page, {
  required AppSettings settings,
  bool mornye = false,
  List<Override> overrides = const [],
  List<UnifiedLibraryItem>? songs,
}) => ProviderScope(
  overrides: [
    ..._overrides(settings, songs: songs),
    ...overrides,
  ],
  child: MaterialApp(
    theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: page,
  ),
);

Future<void> _settle(WidgetTester tester) async {
  for (var frame = 0; frame < 8; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _open(
  WidgetTester tester,
  Widget page, {
  AppSettings settings = const AppSettings(
    homeFeedProvider: AppSettings.homeFeedProviderOff,
  ),
  bool mornye = false,
  List<Override> overrides = const [],
  List<UnifiedLibraryItem>? songs,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    _app(
      page,
      settings: settings,
      mornye: mornye,
      overrides: overrides,
      songs: songs,
    ),
  );
  await _settle(tester);
}

AppSettings _settingsOf(WidgetTester tester, Type page) =>
    ProviderScope.containerOf(
      tester.element(find.byType(page)),
    ).read(settingsProvider);

double _top(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text)).dy;

const _home = HomeTab(mode: HomeTabMode.browse);

void main() {
  group('the layout', () {
    test('ships in the order of the sections', () {
      const layout = HomeLayout();
      expect(layout.isDefault, isTrue);
      expect(layout.sections, HomeSection.values);
      expect(
        {
          for (final section in HomeSection.values)
            if (!layout.shows(section)) section,
        },
        {HomeSection.unfinished, HomeSection.onRepeat},
      );
    });

    test('a section that ships off shows once turned on', () {
      final on = const HomeLayout().withVisible(HomeSection.onRepeat, true);
      expect(on.shows(HomeSection.onRepeat), isTrue);
      expect(on.shows(HomeSection.unfinished), isFalse);
      expect(on.isDefault, isFalse);
      expect(HomeLayout.fromJson(on.toJson()), on);
      expect(
        on.withOrder([HomeSection.onRepeat]).shows(HomeSection.onRepeat),
        isTrue,
      );

      final off = on.withVisible(HomeSection.onRepeat, false);
      expect(off, const HomeLayout());
      // A layout saved before the section shipped off never named it.
      final older = HomeLayout.fromJson({
        'order': <String>[],
        'hidden': <String>[],
      });
      expect(older.shows(HomeSection.onRepeat), isFalse);
    });

    group('the Material Home', () {
      const picks = HomeSection.mixes;
      const resume = HomeSection.continueListening;

      List<HomeSection> others(List<HomeSection> sections) => [
        for (final section in sections)
          if (section != picks && section != resume) section,
      ];

      test('leads with its Top Picks until they are moved', () {
        final shipped = const HomeLayout().stageSections;
        expect(shipped, hasLength(HomeSection.values.length));
        expect(others(shipped), others(HomeSection.values));
        final at = shipped.indexOf(picks);
        expect(at, lessThan(shipped.indexOf(HomeSection.quickPlay)));
        expect(shipped[at + 1], resume);
      });

      test('keeps Continue listening with the Top Picks it is one of', () {
        final moved = [...const HomeLayout().stageSections]
          ..remove(picks)
          ..insert(6, picks);
        final layout = const HomeLayout().withStageOrder(moved);
        final sections = layout.stageSections;
        expect(sections.indexOf(resume), sections.indexOf(picks) + 1);
        expect(others(sections), others(moved));
        // The other styles find them there too.
        expect(layout.sections, sections);
      });

      test('gives Continue listening its own place without Top Picks', () {
        final moved = [...HomeSection.values]
          ..remove(resume)
          ..add(resume);
        final layout = const HomeLayout()
            .withVisible(picks, false)
            .withStageOrder(moved);
        expect(layout.stageSections, moved);
      });
    });

    test('a saved order leads and the rest land where they ship', () {
      final layout = const HomeLayout().withOrder([
        HomeSection.onRepeat,
        HomeSection.shortcuts,
      ]);
      final sections = layout.sections;
      expect(sections.toSet(), HomeSection.values.toSet());
      expect(sections.length, HomeSection.values.length);
      expect(
        sections.indexOf(HomeSection.onRepeat),
        lessThan(sections.indexOf(HomeSection.shortcuts)),
      );
      // What ships right after Shortcuts follows them.
      expect(
        sections.indexOf(HomeSection.values[HomeSection.shortcuts.index + 1]),
        sections.indexOf(HomeSection.shortcuts) + 1,
      );
      // What ships before every named section stays at the front.
      expect(sections.first, HomeSection.values.first);
    });

    test('survives a round trip, unknown names and damaged data', () {
      final layout = const HomeLayout()
          .withOrder([HomeSection.recentlyAdded, HomeSection.shortcuts])
          .withVisible(HomeSection.mixes, false);
      expect(HomeLayout.fromJson(layout.toJson()), layout);
      expect(layout.shows(HomeSection.mixes), isFalse);
      expect(
        layout.withVisible(HomeSection.mixes, true).shows(HomeSection.mixes),
        isTrue,
      );

      final odd = HomeLayout.fromJson({
        'order': ['gone', 3, 'shortcuts', 'shortcuts'],
        'hidden': 'mixes',
      });
      expect(odd.sections.length, HomeSection.values.length);
      expect(odd.hidden, isEmpty);
      expect(homeLayoutFromJson('nonsense'), const HomeLayout());
      expect(
        AppSettings.fromJson(
          AppSettings(homeLayout: layout).toJson(),
        ).homeLayout,
        layout,
      );
    });

    test('the two older switches still decide their sections', () {
      const settings = AppSettings(
        homeContinueListening: false,
        homeRecommendations: false,
      );
      expect(settings.homeShows(HomeSection.continueListening), isFalse);
      expect(settings.homeShows(HomeSection.recommended), isFalse);
      expect(settings.homeShows(HomeSection.shortcuts), isTrue);
    });

    test('Hi-Res is offered only where a DAC or exclusive output plays', () {
      for (final mornye in [false, true]) {
        expect(HomeSection.hiRes.availableIn(mornye: mornye), isTrue);
        expect(
          HomeSection.hiRes.availableIn(mornye: mornye, player: false),
          isFalse,
        );
        expect(
          HomeSection.hiRes.availableIn(mornye: mornye, ios: true),
          isFalse,
        );
      }
    });
  });

  group('Home follows the layout', () {
    testWidgets('sections keep the shipped order until moved', (tester) async {
      await _open(tester, _home);
      expect(tester.takeException(), isNull);
      // A phone's shortcuts are a row of pills without a heading.
      expect(
        _top(tester, 'Shuffle library'),
        lessThan(_top(tester, 'Recently added')),
      );
      expect(
        _top(tester, 'Recently added'),
        lessThan(_top(tester, 'Edit Home')),
      );
    });

    testWidgets('a moved section shows in its new place', (tester) async {
      await _open(
        tester,
        _home,
        settings: AppSettings(
          homeFeedProvider: AppSettings.homeFeedProviderOff,
          homeLayout: const HomeLayout().withOrder([
            HomeSection.recentlyAdded,
            HomeSection.shortcuts,
          ]),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        _top(tester, 'Recently added'),
        lessThan(_top(tester, 'Shuffle library')),
      );
    });

    testWidgets('hidden sections are gone, and a Library with songs is not '
        'called empty', (tester) async {
      await _open(
        tester,
        _home,
        settings: AppSettings(
          homeFeedProvider: AppSettings.homeFeedProviderOff,
          homeLayout: const HomeLayout()
              .withVisible(HomeSection.recentlyAdded, false)
              .withVisible(HomeSection.shortcuts, false),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Recently added'), findsNothing);
      expect(find.text('Shuffle library'), findsNothing);
      expect(find.text('Nothing here yet'), findsNothing);
      expect(find.text('Edit Home'), findsOneWidget);
    });

    testWidgets('Mornye follows it too', (tester) async {
      await _open(
        tester,
        _home,
        mornye: true,
        settings: AppSettings(
          homeFeedProvider: AppSettings.homeFeedProviderOff,
          homeLayout: const HomeLayout().withVisible(
            HomeSection.recentlyAdded,
            false,
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Recently added'), findsNothing);
      expect(find.text('Edit Home'), findsOneWidget);
    });

    testWidgets('Mornye opens the first shelf at full height and animates '
        'later arrivals', (tester) async {
      final added = Completer<HomeRecentlyAdded>();
      final quick = Completer<List<UnifiedLibraryItem>>();
      await _open(
        tester,
        ProviderScope(
          overrides: [
            homeRecentlyAddedProvider.overrideWith((ref) => added.future),
            homeQuickSongsProvider.overrideWith((ref) => quick.future),
          ],
          child: _home,
        ),
        mornye: true,
      );
      expect(find.text('Recently added'), findsNothing);
      expect(find.text('Nothing here yet'), findsNothing);

      Future<void> pumpUntilShown(String title) async {
        final heading = find.text(title);
        for (var i = 0; i < 5 && heading.evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(heading, findsOneWidget);
      }

      added.complete((items: [_song], trackCount: 1));
      await pumpUntilShown('Recently added');
      final recent = find.byKey(
        const PageStorageKey(HomeSection.recentlyAdded),
      );
      final firstHeight = tester.getSize(recent).height;
      await _settle(tester);
      expect(firstHeight, tester.getSize(recent).height);

      // Quick play arrives above the visible shelf. It should ease it down.
      final before = _top(tester, 'Recently added');
      quick.complete([_song]);
      await pumpUntilShown('Quick play');
      await tester.pump(const Duration(milliseconds: 80));
      final moving = _top(tester, 'Recently added');
      await _settle(tester);
      expect(moving, greaterThan(before));
      expect(moving, lessThan(_top(tester, 'Recently added')));
    });

    testWidgets('Mornye opens the shelves of a quick Library together', (
      tester,
    ) async {
      final added = Completer<HomeRecentlyAdded>();
      final quick = Completer<List<UnifiedLibraryItem>>();
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          ProviderScope(
            overrides: [
              homeRecentlyAddedProvider.overrideWith((ref) => added.future),
              homeQuickSongsProvider.overrideWith((ref) => quick.future),
            ],
            child: _home,
          ),
          settings: const AppSettings(
            homeFeedProvider: AppSettings.homeFeedProviderOff,
          ),
          mornye: true,
        ),
      );
      Future<void> frames(int count) async {
        for (var i = 0; i < count; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      added.complete((items: [_song], trackCount: 1));
      await frames(6);
      expect(find.text('Recently added'), findsNothing);

      quick.complete([_song]);
      await frames(3);
      final top = _top(tester, 'Recently added');
      expect(top, greaterThan(_top(tester, 'Quick play')));
      await _settle(tester);
      expect(_top(tester, 'Recently added'), top);
    });

    testWidgets(
      'Recently Played falls back to the song when its album disappears',
      (tester) async {
        var album = 'Recent album';
        await _open(
          tester,
          ProviderScope(
            overrides: [
              homeRecentlyPlayedProvider.overrideWith(
                (ref) async => [
                  (
                    track: ListeningTrack(
                      key: 'recent',
                      title: 'Recent song',
                      artist: 'Artist',
                      album: album,
                    ),
                    item: _song,
                  ),
                ],
              ),
            ],
            child: _home,
          ),
          mornye: true,
        );
        expect(find.text('Recent album'), findsOneWidget);
        expect(find.text('Recent song'), findsNothing);
        album = '';
        ProviderScope.containerOf(
          tester.element(find.byType(HomeTab)),
          listen: false,
        ).invalidate(homeRecentlyPlayedProvider);
        await _settle(tester);
        expect(find.text('Recent song'), findsOneWidget);
        expect(find.text('Recent album'), findsNothing);
      },
    );

    testWidgets('refreshing populated shelves keeps the other Home cards', (
      tester,
    ) async {
      var version = 1;
      await _open(
        tester,
        ProviderScope(
          overrides: [
            libraryMixesProvider.overrideWith(
              (ref) async => [
                LibraryMixView(
                  mix: LibraryMix(
                    kind: LibraryMixKind.genre,
                    key: 'genre-$version',
                    label: 'Genre $version',
                    artists: const ['Artist'],
                    songIds: const [],
                  ),
                  items: [_song],
                ),
              ],
            ),
            homeOnRepeatProvider.overrideWith(
              (ref) async => [
                (
                  track: ListeningTrack(
                    key: 'repeat-$version',
                    title: 'Repeated $version',
                    artist: 'Artist',
                    album: 'Album',
                  ),
                  item: _song,
                ),
              ],
            ),
            homeRecommendationsProvider.overrideWith(
              (ref) async => [
                Track(
                  id: 'suggestion-$version',
                  name: 'Suggested $version',
                  artistName: 'Artist',
                  albumName: 'Album',
                  duration: 100,
                ),
              ],
            ),
          ],
          child: _home,
        ),
        settings: AppSettings(
          homeLayout: const HomeLayout().withVisible(
            HomeSection.onRepeat,
            true,
          ),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomeTab)),
        listen: false,
      );
      var builds = 0;
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        previous?.call(element, builtOnce);
        if (element.widget case Text(data: 'Example song')) builds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      expect(find.text('Example song'), findsOneWidget);
      version++;
      for (final (provider, title) in [
        (libraryMixesProvider, 'Genre'),
        (homeOnRepeatProvider, 'Repeated'),
        (homeRecommendationsProvider, 'Suggested'),
      ]) {
        expect(find.textContaining('$title 1'), findsOneWidget);
        container.invalidate(provider);
        await _settle(tester);
        expect(find.textContaining('$title 2'), findsOneWidget);
      }
      expect(builds, 0);
    });

    testWidgets('a phone shows Edit Home once the Library shelves are in, '
        'not waiting for the network', (tester) async {
      final added = Completer<HomeRecentlyAdded>();
      await _open(
        tester,
        ProviderScope(
          overrides: [
            homeQuickSongsProvider.overrideWith((ref) async => [_song]),
            homeRecentlyAddedProvider.overrideWith((ref) => added.future),
            homeRecommendationsProvider.overrideWith(
              (ref) => Completer<List<Track>>().future,
            ),
          ],
          child: _home,
        ),
      );
      // Quick play is in, so Edit Home would stand right under it.
      expect(find.text('Quick play'), findsOneWidget);
      expect(find.text('Edit Home'), findsNothing);
      added.complete((items: [_song], trackCount: 1));
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Recently added'), findsOneWidget);
      expect(find.text('Edit Home'), findsOneWidget);
    });

    testWidgets('the button under the sections folds Home into its list', (
      tester,
    ) async {
      await _open(tester, _home);
      await tester.tap(find.text('Edit Home'));
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('home-edit-list')), findsOneWidget);
      expect(find.byType(HomeLayoutPage), findsNothing);
    });
  });

  group('Edit Home', () {
    Finder switchOf(String section) => find.descendant(
      of: find.ancestor(
        of: find.text(section),
        matching: find.byType(ReorderableDelayedDragStartListener),
      ),
      matching: find.byType(AppSwitch),
    );

    testWidgets('lists the style\'s sections with what Home shows', (
      tester,
    ) async {
      await _open(
        tester,
        const HomeLayoutPage(),
        settings: const AppSettings(homeRecommendations: false),
      );
      expect(tester.takeException(), isNull);
      // The mixes are among the Top Picks, and so is the last session.
      expect(find.text('Top Picks for You'), findsOneWidget);
      expect(find.text('Mixes for you'), findsNothing);
      expect(find.text('Continue listening'), findsNothing);
      expect(tester.widget<AppSwitch>(switchOf('Shortcuts')).value, isTrue);
      expect(
        tester.widget<AppSwitch>(switchOf('Recommended for you')).value,
        isFalse,
      );
    });

    testWidgets('Mornye lists its own sections', (tester) async {
      await _open(tester, const HomeLayoutPage(), mornye: true);
      expect(tester.takeException(), isNull);
      expect(find.text('Top Picks for You'), findsOneWidget);
      expect(find.text('Recently Played'), findsOneWidget);
      expect(find.text('Mixes for you'), findsNothing);
      expect(find.text('Shortcuts'), findsNothing);
    });

    testWidgets('Mornye joins its sections in one group on the page', (
      tester,
    ) async {
      // Opened outside Settings, as Home's own button opens it.
      await _open(tester, const HomeLayoutPage(), mornye: true);
      final rows = find.descendant(
        of: find.byType(SliverReorderableList),
        matching: find.byWidgetPredicate(
          (widget) => widget is Material && widget.borderRadius != null,
        ),
      );
      final page = Theme.of(tester.element(rows.first));
      expect(
        tester.widget<Material>(rows.first).color,
        page.colorScheme.surfaceContainer,
      );
      expect(
        page.colorScheme.surfaceContainer,
        isNot(page.colorScheme.surface),
      );
      // No gap: the line parts them.
      expect(
        tester.getTopLeft(rows.at(1)).dy,
        tester.getBottomLeft(rows.first).dy,
      );
    });

    testWidgets('a switch hides a section, the older ones through their own '
        'setting', (tester) async {
      await _open(tester, const HomeLayoutPage());
      await tester.tap(switchOf('Recently added'));
      await tester.tap(switchOf('Top Picks for You'));
      await _settle(tester);
      // Without Top Picks, Continue listening stands on its own.
      await tester.tap(switchOf('Continue listening'));
      await _settle(tester);
      final settings = _settingsOf(tester, HomeLayoutPage);
      expect(settings.homeLayout.hidden, {'recentlyAdded', 'mixes'});
      expect(settings.homeContinueListening, isFalse);
    });

    testWidgets('dragging a handle reorders the sections', (tester) async {
      await _open(tester, const HomeLayoutPage());
      final handles = find.byIcon(Icons.drag_handle);
      final neighbour = switchOf('Shortcuts');
      final original = tester.widget<AppSwitch>(neighbour);
      // Top Picks is Material's first section; drag it under two.
      final gesture = await tester.startGesture(
        tester.getCenter(handles.first),
      );
      await tester.pump(const Duration(milliseconds: 50));
      for (var step = 0; step < 10; step++) {
        await gesture.moveBy(const Offset(0, 15));
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.widget<AppSwitch>(neighbour), same(original));
      }
      await gesture.up();
      await _settle(tester);
      expect(tester.takeException(), isNull);
      final sections = _settingsOf(tester, HomeLayoutPage).homeLayout.sections;
      expect(
        sections.indexOf(HomeSection.shortcuts),
        lessThan(sections.indexOf(HomeSection.continueListening)),
      );
      // Mornye's sections keep their places around the move.
      expect(
        sections.indexOf(HomeSection.topPicks),
        lessThan(sections.indexOf(HomeSection.shortcuts)),
      );
    });

    for (final mornye in [false, true]) {
      for (final (part, spot, hold) in [
        // Beside the handle's glyph, still inside its 48.
        ('the edge of a handle', const Offset(-18, -18), 0),
        // Between the texts and the switch's edges, where nothing is drawn.
        ('a blank part of a held row', const Offset(-24, -26), 600),
      ]) {
        testWidgets('$part drags the section (Mornye: $mornye)', (
          tester,
        ) async {
          await _open(tester, const HomeLayoutPage(), mornye: mornye);
          final before = _settingsOf(
            tester,
            HomeLayoutPage,
          ).homeLayout.sections;
          final handle = find.byIcon(
            mornye ? CupertinoIcons.line_horizontal_3 : Icons.drag_handle,
          );
          final gesture = await tester.startGesture(
            tester.getCenter(handle.first) + spot,
          );
          await tester.pump(Duration(milliseconds: 50 + hold));
          for (var step = 0; step < 10; step++) {
            await gesture.moveBy(const Offset(0, 15));
            await tester.pump(const Duration(milliseconds: 50));
          }
          await gesture.up();
          await _settle(tester);
          final after = _settingsOf(tester, HomeLayoutPage).homeLayout.sections;
          expect(after, isNot(before));
        });
      }
    }

    testWidgets('the desktop form lists checkboxes with small handles', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1100, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          const MornyeSettingsForm(child: HomeLayoutPage()),
          settings: const AppSettings(
            homeFeedProvider: AppSettings.homeFeedProviderOff,
          ),
          mornye: true,
        ),
      );
      await _settle(tester);
      expect(find.byType(AppSwitch), findsNothing);
      expect(find.byType(SettingsFormCheckRow), findsWidgets);
      final handles = find.byType(ReorderableDragStartListener);
      expect(tester.getSize(handles.first), const Size.square(22));

      await tester.tap(find.text('Recently added'));
      await _settle(tester);
      expect(
        _settingsOf(tester, HomeLayoutPage).homeLayout.hidden,
        contains('recentlyAdded'),
      );

      // Top Picks is Mornye's first section; drag it under Recently Played.
      final gesture = await tester.startGesture(
        tester.getCenter(handles.first),
      );
      await tester.pump(const Duration(milliseconds: 50));
      for (var step = 0; step < 6; step++) {
        await gesture.moveBy(const Offset(0, 12));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await gesture.up();
      await _settle(tester);
      expect(tester.takeException(), isNull);
      final sections = _settingsOf(tester, HomeLayoutPage).homeLayout.sections;
      expect(
        sections.indexOf(HomeSection.recentlyPlayed),
        lessThan(sections.indexOf(HomeSection.topPicks)),
      );
    });

    testWidgets('Reset Home brings the shipped Home back', (tester) async {
      await _open(
        tester,
        const HomeLayoutPage(),
        settings: AppSettings(
          homeContinueListening: false,
          homeLayout: const HomeLayout()
              .withOrder([HomeSection.onRepeat])
              .withVisible(HomeSection.mixes, false),
        ),
      );
      await tester.scrollUntilVisible(find.text('Reset Home'), 200);
      // A red action is red in its icon as in its label.
      final row = tester.widget<SettingsItem>(
        find.byKey(const ValueKey('home-reset')),
      );
      expect(row.iconColor, row.titleColor);
      await tester.tap(find.text('Reset Home'));
      await _settle(tester);
      await tester.tap(find.text('Reset'));
      await _settle(tester);
      expect(tester.takeException(), isNull);
      final settings = _settingsOf(tester, HomeLayoutPage);
      expect(settings.homeLayout, const HomeLayout());
      expect(settings.homeContinueListening, isTrue);
    });

    testWidgets('the Material desktop keeps pins out of Shortcuts\' line', (
      tester,
    ) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      await _open(tester, const HomeLayoutPage());
      expect(tester.takeException(), isNull);
      expect(find.text('Pinned'), findsOneWidget);
      expect(
        find.text('Quick ways into tools and collections'),
        findsOneWidget,
      );
      expect(find.textContaining('what you pinned'), findsNothing);
    });

    group('on a Material computer', () {
      setUp(() => debugDesktopPlatformOverride = true);
      tearDown(() => debugDesktopPlatformOverride = null);

      double top(WidgetTester tester, String name) =>
          tester.getTopLeft(find.text(name)).dy;

      testWidgets('Top Picks takes the place of Mixes for you', (tester) async {
        await _open(tester, const HomeLayoutPage());
        expect(find.text('Mixes for you'), findsNothing);
        expect(
          find.text("Today's mixes, Loved and albums from your Library"),
          findsOneWidget,
        );
        // Shipped first, until the person moves a section.
        expect(
          top(tester, 'Top Picks for You'),
          lessThan(top(tester, 'Quick play')),
        );
        expect(find.text('Continue listening'), findsNothing);
        await tester.tap(switchOf('Top Picks for You'));
        await _settle(tester);
        expect(_settingsOf(tester, HomeLayoutPage).homeLayout.hidden, {
          'mixes',
        });
      });

      testWidgets('a saved order keeps the place of what it has', (
        tester,
      ) async {
        final order = [...HomeSection.values]
          ..remove(HomeSection.continueListening);
        order.insert(
          order.indexOf(HomeSection.mixes),
          HomeSection.continueListening,
        );
        final layout = const HomeLayout().withOrder(order);
        await _open(
          tester,
          const HomeLayoutPage(),
          settings: AppSettings(homeLayout: layout),
        );
        expect(
          top(tester, 'Top Picks for You'),
          greaterThan(top(tester, 'Quick play')),
        );
      });

      testWidgets('the Shortcuts are only shown or hidden', (tester) async {
        await _open(tester, const HomeLayoutPage());
        expect(
          top(tester, 'Shortcuts'),
          lessThan(top(tester, 'Top Picks for You')),
        );
        expect(switchOf('Shortcuts'), findsNothing);
        expect(
          find.byType(AppSwitch),
          findsNWidgets(find.byIcon(Icons.drag_handle).evaluate().length + 1),
        );
        await tester.tap(find.byType(AppSwitch).first);
        await _settle(tester);
        expect(_settingsOf(tester, HomeLayoutPage).homeLayout.hidden, {
          'shortcuts',
        });
      });

      testWidgets('dragging saves the order the page shows', (tester) async {
        await _open(tester, const HomeLayoutPage());
        final gesture = await tester.startGesture(
          tester.getCenter(find.byIcon(Icons.drag_handle).first),
        );
        await tester.pump(const Duration(milliseconds: 50));
        for (var step = 0; step < 6; step++) {
          await gesture.moveBy(const Offset(0, 15));
          await tester.pump(const Duration(milliseconds: 50));
        }
        await gesture.up();
        await _settle(tester);
        expect(tester.takeException(), isNull);
        final layout = _settingsOf(tester, HomeLayoutPage).homeLayout;
        final places = layout.stageSections;
        expect(
          places.indexOf(HomeSection.mixes),
          greaterThan(places.indexOf(HomeSection.spokenContinue)),
        );
        expect(layout.sections, places);
        expect(places.toSet(), HomeSection.values.toSet());
        expect(places, hasLength(HomeSection.values.length));
      });
    });

    testWidgets('Mornye\'s Reset Home promises no shortcuts', (tester) async {
      await _open(tester, const HomeLayoutPage(), mornye: true);
      await tester.scrollUntilVisible(find.text('Reset Home'), 200);
      await tester.ensureVisible(find.text('Reset Home'));
      await tester.pump();
      await tester.tap(find.text('Reset Home'));
      await _settle(tester);
      expect(find.textContaining('What you pinned stays'), findsOneWidget);
      expect(find.textContaining('shortcuts'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('an explicit song under its cover', () {
    const title = 'An explicit song with a title far too long for its tile';
    final loud = UnifiedLibraryItem.fromLocalLibrary(
      LocalLibraryItem(
        id: 'loud',
        trackName: title,
        artistName: 'Artist',
        albumName: 'Album',
        filePath: '/music/loud.flac',
        scannedAt: DateTime.utc(2026, 10, 1),
        explicit: true,
      ),
    );

    testWidgets('has no mark on a phone', (tester) async {
      await _open(tester, _home, mornye: true, songs: [loud, _song]);
      expect(find.text(title), findsOneWidget);
      expect(find.byType(ExplicitCutMark), findsNothing);
    });

    testWidgets('keeps its mark on a Mornye computer', (tester) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      await _open(tester, _home, mornye: true, songs: [loud, _song]);
      expect(find.byType(ExplicitCutMark), findsOneWidget);
      // The title is cut short before the mark, so the mark stays.
      final paragraph = tester.renderObject<RenderParagraph>(find.text(title));
      expect(paragraph.didExceedMaxLines, isTrue);
      expect(
        tester.getRect(find.byType(ExplicitCutMark)).left,
        greaterThan(tester.getRect(find.text(title)).right),
      );
      expect(find.bySemanticsLabel(RegExp('$title.*Explicit')), findsOne);
      // 204pt covers 20pt apart, as on the reference app's Home.
      expect(
        tester.getTopLeft(find.text('Example song')).dx -
            tester.getTopLeft(find.text(title)).dx,
        224,
      );
    });
  });

  testWidgets('with an external player a Recently added song opens in the '
      'other app', (tester) async {
    final opened = <String>[];
    await _open(
      tester,
      _home,
      settings: const AppSettings(
        homeFeedProvider: AppSettings.homeFeedProviderOff,
        playerMode: 'external',
      ),
      overrides: [
        playbackProvider.overrideWith(
          () => PlaybackController(
            openExternal: (path) async => opened.add(path),
          ),
        ),
      ],
    );
    await tester.tap(find.text('Example song'));
    await _settle(tester);
    expect(opened, ['/music/example.flac']);
    expect(tester.takeException(), isNull);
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
