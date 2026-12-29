import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/artist_picture_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_mixes_provider.dart';
import 'package:mornye/providers/playing_pick_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/screens/library_mix_screen.dart';
import 'package:mornye/services/library_mixes.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_detail_header.dart' show HeaderMoreButton;
import 'package:mornye/widgets/collection_hero/hero_buttons.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/home_stage/home_stage.dart';
import 'package:mornye/widgets/library_mix_cover.dart';
import 'package:mornye/widgets/library_radio_art.dart';
import 'package:mornye/widgets/library_track_selection_bar.dart';
import 'package:mornye/widgets/mornye_mix_banner.dart';
import 'package:mornye/widgets/mornye_radio_pick.dart';
import 'package:mornye/widgets/track_card.dart';

import 'support/fixed_settings.dart';
import 'support/pump_frames.dart';
import 'support/tooltip_finder.dart';

final _items = [
  for (var i = 0; i < 24; i++)
    UnifiedLibraryItem.fromLocalLibrary(
      LocalLibraryItem(
        id: 'song$i',
        trackName: 'Song $i',
        artistName: i.isEven ? 'Tyler, The Creator' : 'Frank Ocean',
        albumName: 'Album ${i % 5}',
        filePath: '/music/song$i.flac',
        scannedAt: DateTime(2026, 10, 27),
        duration: 180,
      ),
    ),
];

final _mix = LibraryMixView(
  mix: LibraryMix(
    kind: LibraryMixKind.genre,
    key: 'hiphop',
    label: 'Hip-Hop',
    artists: const ['Tyler, The Creator', 'Frank Ocean'],
    songIds: [for (final item in _items) item.id],
  ),
  items: _items,
);

final _radioItems = [
  for (var i = 0; i < 24; i++)
    UnifiedLibraryItem.fromLocalLibrary(
      LocalLibraryItem(
        id: 'radio$i',
        trackName: 'Song $i',
        artistName: i.isEven
            ? 'Nova Lane'
            : const ['Echo Harbor', 'Paper Comet', 'Dusk Relay'][i ~/ 2 % 3],
        albumName: 'Album ${i % 5}',
        filePath: '/music/radio$i.flac',
        scannedAt: DateTime(2026, 10, 27),
        duration: 180,
      ),
    ),
];

final _radio = LibraryMixView(
  mix: LibraryMix(
    kind: LibraryMixKind.artistRadio,
    key: 'nova lane',
    label: 'Nova Lane',
    artists: const ['Nova Lane', 'Echo Harbor', 'Paper Comet', 'Dusk Relay'],
    songIds: [for (final item in _radioItems) item.id],
  ),
  items: _radioItems,
);

void main() {
  for (final desktop in [false, true]) {
    for (final mornye in [false, true]) {
      testWidgets('Home lists the mixes and opens one '
          '(desktop: $desktop, Mornye: $mornye)', (tester) async {
        debugDesktopPlatformOverride = desktop;
        addTearDown(() => debugDesktopPlatformOverride = null);
        tester.view.physicalSize = desktop
            ? const Size(1280, 800)
            : const Size(430, 932);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await _pumpHome(
          tester,
          mornye: mornye,
          mixes: [_mix],
          overrides: [
            // A Material computer's Top Picks wait for the albums too.
            if (desktop && !mornye)
              homeLibraryAlbumsProvider.overrideWith((ref) async => const []),
          ],
        );

        // The stage opens its space first.
        await pumpFrames(tester);
        final title = find.text('Hip-Hop Mix');
        await tester.scrollUntilVisible(
          title,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        // Rows take taps again once the scroll comes to rest.
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Tyler, The Creator and Frank Ocean'), findsOneWidget);
        if (mornye) {
          expect(find.text('Top Picks for You'), findsOneWidget);
          expect(find.text('Made for You'), findsOneWidget);
          expect(find.byType(MornyeMixBanner), findsOneWidget);
          expect(find.text('Mixes for you'), findsNothing);
          // Music's Home has no tools.
          expect(find.text('Shortcuts', skipOffstage: false), findsNothing);
        } else {
          expect(
            find.descendant(of: find.byType(HomeStage), matching: title),
            findsOneWidget,
          );
          expect(find.text('Mixes for you'), findsNothing);
          expect(find.byType(MornyeMixBanner), findsNothing);
        }

        await tester.tap(title);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.byType(LibraryMixScreen), findsOneWidget);
        expect(find.text('Hip-Hop Mix'), findsWidgets);
        expect(find.textContaining('Made from your Library'), findsOneWidget);
        // The card on Home behind it names the song too.
        expect(
          find.descendant(
            of: find.byType(LibraryMixScreen),
            matching: find.text('Song 0'),
          ),
          findsOneWidget,
        );
        if (desktop) {
          // A genre can hold thousands of songs: a jump through them must
          // not lay out every row on the way.
          final table = tester.widget<SliverTrackTable>(
            find.byType(SliverTrackTable),
          );
          expect(table.uniformRowHeight, isTrue);
        } else {
          expect(find.byType(TrackCard), findsWidgets);
          expect(findByTooltip('Save as playlist'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('the Mornye Top Picks keep their banners when Home hides and '
      'shows again', (tester) async {
    debugDesktopPlatformOverride = false;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tickers = ValueNotifier(true);
    addTearDown(tickers.dispose);
    await _pumpHome(tester, mornye: true, mixes: [_mix], tickers: tickers);
    // A phone mounts a shelf as it enters view.
    await tester.scrollUntilVisible(
      find.text('Hip-Hop Mix'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(seconds: 1));
    final banner = find.byType(MornyeMixBanner);
    expect(banner, findsOneWidget);
    final made = tester.widget<MornyeMixBanner>(banner);
    expect(DecorativePhase.debugClockRunning, isTrue);

    // Another tab only stops the drift.
    tickers.value = false;
    await tester.pump();
    expect(tester.widget<MornyeMixBanner>(banner), same(made));
    expect(DecorativePhase.debugClockRunning, isFalse);
    tickers.value = true;
    await tester.pump();
    expect(tester.widget<MornyeMixBanner>(banner), same(made));
    expect(DecorativePhase.debugClockRunning, isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets('a long press on a phone row selects songs for the Library '
        'actions (Mornye: $mornye)', (tester) async {
      debugDesktopPlatformOverride = false;
      addTearDown(() => debugDesktopPlatformOverride = null);
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pumpMix(tester, mornye: mornye);
      expect(find.byType(LibraryTrackSelectionBar), findsNothing);

      final first = find.text('Song 0');
      await tester.scrollUntilVisible(
        first,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(seconds: 1));
      // The rows are one run, which Material draws as a connected list.
      TrackCardSegment segment(String title) => tester.widget(
        find.ancestor(
          of: find.text(title),
          matching: find.byType(TrackCardSegment),
        ),
      );
      expect(segment('Song 0').first, isTrue);
      expect(segment('Song 0').last, isFalse);
      expect(segment('Song 1').first, isFalse);
      await tester.longPress(first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(LibraryTrackSelectionBar), findsOneWidget);
      expect(find.text('1 selected'), findsOneWidget);
      final cards = tester
          .widgetList<TrackCard>(find.byType(TrackCard))
          .toList();
      expect(cards.first.isSelectionMode, isTrue);
      expect(cards.first.isSelected, isTrue);

      // In selection mode a tap adds the song instead of playing it. The
      // bar follows a frame later, from its overlay.
      await tester.tap(find.text('Song 1'));
      await tester.pump();
      await tester.pump();
      expect(find.text('2 selected'), findsOneWidget);
      await tester.tap(find.text('Song 1'));
      await tester.pump();
      await tester.pump();
      expect(find.text('1 selected'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final mornye in [false, true]) {
    testWidgets('a station shows its name and "Radio Station", on Mornye with '
        'three artists in circles, and opens as a mix (Mornye: $mornye)', (
      tester,
    ) async {
      debugDesktopPlatformOverride = false;
      addTearDown(() => debugDesktopPlatformOverride = null);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final asked = <String>[];
      await _pumpHome(
        tester,
        mornye: mornye,
        mixes: [_radio],
        overrides: [
          savedArtistPictureProvider.overrideWith((ref, artist) async {
            asked.add(artist);
            return null;
          }),
        ],
      );

      await pumpFrames(tester);
      final title = find.text('Nova Lane & Similar Artists');
      await tester.scrollUntilVisible(
        title,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Radio Station'), findsOneWidget);
      expect(find.byType(mornye ? MornyeRadioPick : HomeStage), findsOneWidget);
      expect(find.byType(MornyeMixBanner), findsNothing);
      expect(find.byType(LibraryMixCover), findsNothing);
      if (mornye) {
        // The station's artist large, two similar artists smaller; the
        // fourth has no circle.
        Size circle(String artist) =>
            tester.getSize(find.byKey(ValueKey('radio-artist-$artist')));
        final large = circle('Nova Lane');
        final small = circle('Echo Harbor');
        expect(circle('Paper Comet'), small);
        expect(
          find.byKey(const ValueKey('radio-artist-Dusk Relay')),
          findsNothing,
        );
        expect(large.width / small.width, closeTo(0.58 / 0.3, 0.01));
        final art = tester.getSize(find.byType(LibraryRadioCircles));
        expect(large.width / art.width, closeTo(0.58, 0.01));
        expect(asked, containsAll(['Nova Lane', 'Echo Harbor', 'Paper Comet']));
      }

      await tester.tap(title);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(LibraryMixScreen), findsOneWidget);
      expect(find.text('Nova Lane & Similar Artists'), findsWidgets);
      expect(find.text('Radio Station'), findsWidgets);
      expect(find.text('Song 0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the mix that plays stays on the stage when a new day brings '
      'others', (tester) async {
    debugDesktopPlatformOverride = false;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var mixes = [_mix];
    late ProviderContainer container;
    await _pumpHome(
      tester,
      mornye: false,
      mixesProvider: (ref) async => mixes,
      onContainer: (value) => container = value,
      overrides: [playingPickProvider.overrideWith(_PlayingPick.new)],
    );
    await tester.pump(const Duration(seconds: 1));
    List<String> stage() => [
      for (final pick in tester.widget<HomeStage>(find.byType(HomeStage)).picks)
        pick.title,
    ];
    expect(stage(), ['Hip-Hop Mix']);

    mixes = [_radio];
    container.invalidate(libraryMixesProvider);
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(stage(), ['Hip-Hop Mix', 'Nova Lane & Similar Artists']);

    // Another queue takes its place.
    (container.read(playingPickProvider.notifier) as _PlayingPick).leave();
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(stage(), ['Nova Lane & Similar Artists']);
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets('an emptied mix says so without Play (Mornye: $mornye)', (
      tester,
    ) async {
      debugDesktopPlatformOverride = false;
      addTearDown(() => debugDesktopPlatformOverride = null);
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pumpMix(
        tester,
        mornye: mornye,
        view: LibraryMixView(mix: _mix.mix, items: const []),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('No songs here anymore'), findsOneWidget);
      expect(find.text('0 songs'), findsNothing);
      expect(find.text('Play'), findsNothing);
      expect(findByTooltip('Save as playlist'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Play on a mix without files says so (Mornye: $mornye)', (
      tester,
    ) async {
      debugDesktopPlatformOverride = false;
      addTearDown(() => debugDesktopPlatformOverride = null);
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pumpMix(tester, mornye: mornye);
      await tester.pump(const Duration(milliseconds: 600));
      // On a Material phone Play is the round button by the cover.
      await tester.tap(
        mornye ? find.text('Play') : find.byType(HeroMainButton),
      );
      // The files are looked up on disk.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.text('None of these songs are on this device'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('More on a mix names it over its actions on a tablet', (
    tester,
  ) async {
    debugDesktopPlatformOverride = false;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pumpMix(tester, mornye: false);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.byType(HeaderMoreButton));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final menu = find.byKey(const ValueKey('song-menu'));
    expect(
      find.descendant(of: menu, matching: find.text('Hip-Hop Mix')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: menu, matching: find.text('Queue')),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a station card keeps its circles clear of the caption at any '
      'width and text size', (tester) async {
    for (final width in [180.0, 238.0, 280.0]) {
      for (final scale in [1.0, 2.0]) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              savedArtistPictureProvider.overrideWith(
                (ref, artist) async => null,
              ),
            ],
            child: MaterialApp(
              theme: MornyeTheme.build(Brightness.dark),
              home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: MornyeRadioPick(
                    seed: mornyeBannerSeed('artistRadio/nova lane'),
                    title: 'Nova Lane & Similar Artists',
                    subtitle: 'Radio Station',
                    artists: _radio.mix.artists,
                    items: _radioItems,
                    width: width,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        final circles = tester.getRect(find.byType(LibraryRadioCircles));
        final title = tester.getRect(find.text('Nova Lane & Similar Artists'));
        final lowest = tester.getRect(
          find.byKey(const ValueKey('radio-artist-Paper Comet')),
        );
        expect(lowest.bottom, lessThanOrEqualTo(title.top), reason: '$width');
        expect(circles.width, lessThanOrEqualTo(width));
      }
    }
  });

  testWidgets('Home leaves the section out without mixes', (tester) async {
    await _pumpHome(tester, mornye: false, mixes: const []);
    // The refreshed Home shows its shortcuts as pills, without a heading.
    expect(find.text('Equalizer'), findsOneWidget);
    expect(find.byType(HomeStage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mixes arriving later open above the shortcuts', (tester) async {
    late ProviderContainer container;
    await _pumpHome(
      tester,
      mornye: false,
      mixesProvider: (ref) async => ref.watch(_arrivingMixes),
      onContainer: (value) => container = value,
    );
    final stage = find.byType(HomeStage);
    expect(stage, findsNothing);
    double pillTop() => tester.getTopLeft(find.text('Equalizer')).dy;
    final before = pillTop();

    container.read(_arrivingMixes.notifier).arrive([_mix]);
    for (var frame = 0; frame < 20 && stage.evaluate().isEmpty; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(stage, findsOneWidget);
    // The stage opens its space rather than letting it jump in.
    expect(pillTop() - before, lessThan(100));
    await pumpFrames(tester, 40);
    expect(pillTop() - before, greaterThan(200));
    expect(tester.getRect(stage).bottom, lessThan(pillTop()));
    expect(tester.takeException(), isNull);
  });

  testWidgets('mixes wait until startup settles', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final settled = container.listen(libraryMixesStartupProvider, (_, _) {});
    expect(settled.read(), isFalse);
    // The first frame starts the wait.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(libraryMixesStartupDelay - const Duration(seconds: 1));
    expect(settled.read(), isFalse);
    // Nothing animates, so the next idle check settles it.
    await tester.pump(const Duration(seconds: 3));
    expect(settled.read(), isTrue);
  });

  testWidgets('an endless animation delays the mixes only so long', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final settled = container.listen(libraryMixesStartupProvider, (_, _) {});
    await tester.pumpWidget(
      const MaterialApp(home: Center(child: CircularProgressIndicator())),
    );
    await tester.pump(libraryMixesStartupDelay + const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 16));
    expect(settled.read(), isFalse);
    await tester.pump(libraryMixesIdleTimeout);
    expect(settled.read(), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  test('mix names follow their kind, in the app language', () async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    LibraryMix mix(
      LibraryMixKind kind,
      String key, {
      String label = '',
      List<String> artists = const ['A', 'B', 'C'],
    }) => LibraryMix(
      kind: kind,
      key: key,
      label: label,
      artists: artists,
      songIds: const [],
    );
    expect(
      libraryMixTitle(l10n, mix(LibraryMixKind.favorites, 'favorites')),
      'Favorites Mix',
    );
    // A family takes its translated name, whatever label was cached.
    expect(
      libraryMixTitle(l10n, mix(LibraryMixKind.genre, 'hiphop', label: 'x')),
      'Hip-Hop Mix',
    );
    expect(
      libraryMixTitle(l10n, mix(LibraryMixKind.genre, 'indie')),
      'Indie & Alternative Mix',
    );
    // A tag outside the families keeps its own spelling.
    expect(
      libraryMixTitle(
        l10n,
        mix(LibraryMixKind.genre, 'tag:sundanese', label: 'Sundanese'),
      ),
      'Sundanese Mix',
    );
    expect(
      libraryMixTitle(l10n, mix(LibraryMixKind.decade, '1990', label: '1990')),
      '1990s Mix',
    );
    expect(
      libraryMixTitle(l10n, mix(LibraryMixKind.fresh, 'fresh')),
      'New Additions Mix',
    );
    expect(
      libraryMixTitle(l10n, mix(LibraryMixKind.rediscover, 'rediscover')),
      'Rediscover Mix',
    );
    expect(
      libraryMixTitle(l10n, mix(LibraryMixKind.discover, 'discover')),
      'Discover Mix',
    );
    expect(
      libraryMixTitle(
        l10n,
        mix(LibraryMixKind.artist, 'frank ocean', label: 'Frank Ocean'),
      ),
      'Frank Ocean Mix',
    );
    for (final family in [
      'hiphop',
      'rnb',
      'pop',
      'kpop',
      'jpop',
      'rock',
      'metal',
      'punk',
      'indie',
      'electronic',
      'chill',
      'jazz',
      'blues',
      'classical',
      'soundtrack',
      'country',
      'folk',
      'latin',
      'reggae',
      'afro',
      'gospel',
      'dangdut',
    ]) {
      expect(
        libraryGenreFamilyName(l10n, family),
        libraryGenreFamilyLabel(family),
        reason: family,
      );
    }
    expect(libraryGenreFamilyName(l10n, 'tag:sundanese'), isNull);

    String subtitle(List<String> artists) => libraryMixSubtitle(
      l10n,
      mix(LibraryMixKind.genre, 'pop', artists: artists),
    );
    expect(subtitle(const ['A']), 'A');
    expect(subtitle(const ['A', 'B']), 'A and B');
    expect(subtitle(const ['A', 'B', 'C']), 'A, B and more');
    expect(subtitle(const []), isEmpty);
  });
}

Future<void> _pumpMix(
  WidgetTester tester, {
  required bool mornye,
  LibraryMixView? view,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(const AppSettings()),
        ),
        downloadHistoryProvider.overrideWith(_History.new),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: LibraryMixScreen(view: view ?? _mix),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

/// Home plays from [_mix].
class _PlayingPick extends PlayingPick {
  @override
  String? build() => 'mix:${_mix.mix.kind.name}:${_mix.mix.key}';

  void leave() => state = null;
}

Future<void> _pumpHome(
  WidgetTester tester, {
  required bool mornye,
  List<LibraryMixView> mixes = const [],
  Future<List<LibraryMixView>> Function(Ref ref)? mixesProvider,
  void Function(ProviderContainer container)? onContainer,
  ValueNotifier<bool>? tickers,
  List<Override> overrides = const [],
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(
            const AppSettings(
              searchProvider: 'example',
              homeFeedProvider: AppSettings.homeFeedProviderOff,
              hasSearchedBefore: true,
            ),
          ),
        ),
        extensionProvider.overrideWith(_Extensions.new),
        exploreProvider.overrideWith(_Explore.new),
        downloadHistoryProvider.overrideWith(_History.new),
        recentAccessProvider.overrideWith(_Recent.new),
        libraryMixesProvider.overrideWith(
          mixesProvider ?? (ref) async => mixes,
        ),
        ...overrides,
      ],
      child: Consumer(
        builder: (context, ref, child) {
          onContainer?.call(ProviderScope.containerOf(context));
          return child!;
        },
        child: MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: tickers == null
              ? const HomeTab()
              : ValueListenableBuilder<bool>(
                  valueListenable: tickers,
                  builder: (context, enabled, child) =>
                      TickerMode(enabled: enabled, child: child!),
                  child: const HomeTab(),
                ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

/// Mixes that are built after Home is shown.
final _arrivingMixes = NotifierProvider<_ArrivingMixes, List<LibraryMixView>>(
  _ArrivingMixes.new,
);

class _ArrivingMixes extends Notifier<List<LibraryMixView>> {
  @override
  List<LibraryMixView> build() => const [];

  void arrive(List<LibraryMixView> mixes) => state = mixes;
}

/// Extensions still starting, so Home neither waits for a feed nor asks for
/// a search provider.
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
