import 'dart:convert';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/home_context_provider.dart';
import 'package:mornye/providers/home_first_provider.dart';
import 'package:mornye/providers/home_recommendations_provider.dart';
import 'package:mornye/providers/home_top_picks_provider.dart';
import 'package:mornye/providers/home_unfinished_provider.dart';
import 'package:mornye/providers/library_mixes_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/weekly_releases_provider.dart';
import 'package:mornye/screens/home_first/home_first_scope.dart';
import 'package:mornye/screens/home_first/home_first_view.dart';
import 'package:mornye/screens/home_first/home_places.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/animated_cover.dart';
import 'support/fixed_settings.dart';
import 'support/painted_objects.dart';

const _start = 'Your music starts here';

const _source = LocalLibrarySource(
  id: 'folder',
  path: '/storage/emulated/0/Music',
  displayName: 'Music',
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

UnifiedLibraryItem _song(int index) => UnifiedLibraryItem.fromLocalLibrary(
  LocalLibraryItem(
    id: 'song$index',
    trackName: 'Song $index',
    artistName: 'Artist',
    albumName: 'Album $index',
    filePath: '/music/$index.flac',
    scannedAt: DateTime.utc(2026, 12, 1),
  ),
);

/// Home over a Library the test fills itself.
class _Home {
  _Home(this.tester);

  final WidgetTester tester;
  final player = _Player();
  final tabs = <ShellTab>[];

  late final container = ProviderScope.containerOf(
    tester.element(find.byType(HomeTab)),
  );

  Future<void> open({
    int stored = 0,
    bool searches = false,
    bool still = false,
    MaterialMotionTier tier = MaterialMotionTier.flagship,
    ValueNotifier<bool>? visible,
    bool playerOn = true,
    List<RadioStation> favorites = const [],
    HomeFirstRun run = HomeFirstRun.none,
    double scale = 1,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    ShellNavigationService.registerTabSelectionHandler(
      owner: this,
      handler: tabs.add,
    );
    addTearDown(
      () => ShellNavigationService.unregisterTabSelectionHandler(this),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localLibraryProvider.overrideWith(_Library.new),
          _stored.overrideWith(() => _Stored(stored)),
          homeFirstRunProvider.overrideWith(() => _Run(run)),
          homeLinkDeviceProvider.overrideWith((ref) => ref.watch(_computer)),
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
          libraryMixesProvider.overrideWith((ref) async => const []),
          homeTopPicksProvider.overrideWith((ref) async => const []),
          homeRecentlyAddedProvider.overrideWith((ref) async {
            final count = ref.watch(_stored);
            return (
              items: [
                for (var i = 0; i < math.min(count, 10); i++)
                  _song(count - 1 - i),
              ],
              trackCount: count,
            );
          }),
          homeRecentlyPlayedProvider.overrideWith((ref) async => const []),
          homeOnRepeatProvider.overrideWith((ref) async => const []),
          homeLibraryAlbumsProvider.overrideWith((ref) async => const []),
          homeIncompleteAlbumCountProvider.overrideWith((ref) async => 0),
          homeRecognizedMissingProvider.overrideWith((ref) async => 0),
          homeQuickSongsProvider.overrideWith((ref) async {
            final count = ref.watch(_stored);
            return [for (var i = 0; i < math.min(count, 9); i++) _song(i)];
          }),
          podcastInProgressProvider.overrideWith((ref) async => const []),
          podcastLatestProvider.overrideWith((ref) async => const []),
          audiobooksInProgressProvider.overrideWith((ref) async => const []),
          radioProvider.overrideWith(() => _Radio(favorites)),
          playerUiEnabledProvider.overrideWithValue(playerOn),
          musicPlayerControllerProvider.overrideWithValue(player),
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream<MediaItem?>.value(ref.watch(_playing)),
          ),
          playbackResumeProvider.overrideWith((ref) async => null),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: AdaptiveUiScaler(userScale: scale, child: child!),
          ),
          home: MaterialMotionScope(
            tier: tier,
            child: visible == null
                ? const HomeTab()
                : ValueListenableBuilder(
                    valueListenable: visible,
                    child: const HomeTab(),
                    builder: (context, shown, child) =>
                        TickerMode(enabled: shown, child: child!),
                  ),
          ),
        ),
      ),
    );
  }

  Future<void> run(double seconds) async {
    for (var frame = 0; frame < seconds * 30; frame++) {
      await tester.pump(const Duration(microseconds: 33333));
    }
    expect(tester.takeException(), isNull);
  }

  /// The folder scan has read [read] of [total] files, and [stored] of its
  /// songs are in the Library.
  void scan(int read, int total, {int stored = 0, bool done = false}) {
    (container.read(localLibraryProvider.notifier) as _Library).put(
      LocalLibraryState(
        isScanning: !done,
        scannedFiles: read,
        scanTotalFiles: total,
        scanProgress: read / total * 100,
        scanningSourceId: done ? null : _source.id,
        sources: const [_source],
        totalCount: stored,
      ),
    );
    container.read(_stored.notifier).put(stored);
  }

  void play(int index) => container
      .read(_playing.notifier)
      .put(
        MediaItem(id: 'play$index', title: 'Play $index', artist: 'Someone'),
      );

  /// The page is an ordinary Home.
  void expectShelves() {
    expect(find.byType(HomeFirstView), findsNothing);
    expect(find.text('Quick play'), findsOneWidget);
    expect(find.text('Song 0'), findsWidgets);
    for (final opacity in tester.widgetList<Opacity>(
      find.ancestor(
        of: find.text('Quick play'),
        matching: find.byType(Opacity),
      ),
    )) {
      expect(opacity.opacity, 1);
    }
  }
}

void main() {
  testWidgets('a GIF wakes the Home place only for its poster', (tester) async {
    final art = HomePlaceArt(
      id: 'local',
      label: 'My song',
      image: MemoryImage(base64Decode(animatedCoverGif)),
      icon: Icons.music_note,
    );
    addTearDown(art.dispose);
    var ready = 0;
    art.load(ImageConfiguration.empty, () => ready++);

    Future<void> frame() async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 120));
    }

    for (var i = 0; i < 100 && !art.ready; i++) {
      await frame();
    }
    final poster = art.picture;
    expect(poster, isNotNull);
    for (var i = 0; i < 8; i++) {
      await frame();
    }
    expect(ready, 1);
    expect(art.picture, same(poster));
    art.dispose();
    expect(poster!.debugDisposed, isTrue);
  });

  testWidgets('offer frames leave the shelves alone until they enter', (
    tester,
  ) async {
    final controller = HomeFirstController()..stage = HomeFirstStage.places;
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: HomeFirstScope(
          controller: controller,
          child: const HomeFirstEntrance(
            delay: 0,
            child: HomeFirstTile(slot: 0, child: SizedBox.expand()),
          ),
        ),
      ),
    );
    bool visible() => TickerMode.getValuesNotifier(
      tester.element(find.byType(HomeFirstTile)),
    ).value.enabled;
    expect(visible(), isFalse);
    final built = await builtWidgets(() async {
      for (var i = 0; i < 6; i++) {
        controller.frame.value++;
        await tester.pump();
      }
    });
    expect(built, isEmpty);
    controller.stage = HomeFirstStage.settling;
    await tester.pump();
    expect(visible(), isTrue);
    for (final opacity in tester.widgetList<Opacity>(find.byType(Opacity))) {
      expect(opacity.opacity, 1);
    }
  });

  testWidgets('a covered first Home waits between offers', (tester) async {
    final visible = ValueNotifier(true);
    addTearDown(visible.dispose);
    final home = _Home(tester);
    await home.open(visible: visible);
    await home.run(2.9);
    expect(find.text('Songs on this phone'), findsOneWidget);
    visible.value = false;
    await tester.pump();
    final controller = tester
        .widget<HomeFirstView>(find.byType(HomeFirstView))
        .controller;
    final before = controller.frame.value;
    await tester.pump(const Duration(seconds: 5));
    expect(controller.frame.value, before);
    expect(find.text('Songs on this phone'), findsOneWidget);
    visible.value = true;
    await home.run(2.2);
    expect(find.text('Live radio'), findsOneWidget);
  });

  testWidgets('a low tier keeps the offers and skips the cover flight', (
    tester,
  ) async {
    final home = _Home(tester);
    await home.open(tier: MaterialMotionTier.low);
    await home.run(1.6);
    expect(find.text('Songs on this phone'), findsOneWidget);
    home.scan(20, 20, stored: 20, done: true);
    await home.run(2.5);
    home.expectShelves();
  });

  testWidgets('an empty Home offers what works right away, one at a time', (
    tester,
  ) async {
    final home = _Home(tester);
    await home.open();
    await home.run(1.6);
    expect(find.text(_start), findsOneWidget);
    expect(find.text('Songs on this phone'), findsOneWidget);
    expect(find.text('Add a folder'), findsOneWidget);
    // Search needs an extension first.
    expect(find.text('Get extensions'), findsOneWidget);
    expect(find.text('Find a song'), findsNothing);
    expect(find.byType(EmptyState), findsNothing);

    await home.run(2.7);
    expect(find.text('Songs on this phone'), findsNothing);
    expect(find.text('Live radio'), findsOneWidget);

    await tester.tap(find.text('Play radio'));
    expect(home.tabs, [ShellTab.radio]);
  });

  testWidgets('with an extension that searches, Home starts with a song', (
    tester,
  ) async {
    final home = _Home(tester);
    await home.open(searches: true);
    await home.run(1.6);
    expect(find.text('Get extensions'), findsNothing);
    expect(find.text('Add a folder'), findsOneWidget);
    await tester.tap(find.text('Find a song'));
    expect(home.tabs, [ShellTab.search]);
  });

  testWidgets('without the player there is no radio to play', (tester) async {
    final home = _Home(tester);
    await home.open(playerOn: false);
    await home.run(4.3);
    expect(find.text(_start), findsOneWidget);
    expect(find.text('Play radio'), findsNothing);
    expect(find.text('Live radio'), findsNothing);
  });

  testWidgets('a large folder can be played before it is read', (tester) async {
    final home = _Home(tester);
    await home.open(run: HomeFirstRun.covered);
    home.scan(0, 2140);
    await home.run(1);
    home.container.read(homeFirstRunProvider.notifier).open();
    await home.run(1.6);
    expect(find.text('Adding your Music folder'), findsOneWidget);
    expect(find.text('Add a folder'), findsNothing);
    expect(find.text('Start listening'), findsNothing);

    home.scan(60, 2140, stored: 50);
    await home.run(2);
    expect(find.text('60 songs'), findsOneWidget);
    await tester.tap(find.text('Start listening'));
    expect(home.player.shuffles, 1);
    home.play(0);
    await home.run(1);
    expect(find.text('Start listening'), findsNothing);

    // The covers leave for the shelves; the folder goes on in a pill.
    home.scan(420, 2140, stored: 400);
    await home.run(8);
    home.expectShelves();
    expect(find.text('Adding 420 songs'), findsOneWidget);

    home.scan(2140, 2140, stored: 2100, done: true);
    await home.run(1);
    expect(find.text('2,100 songs added'), findsOneWidget);
    await home.run(3);
    expect(find.text('2,100 songs added'), findsNothing);
    home.expectShelves();
  });

  testWidgets('a small folder goes straight to the shelves', (tester) async {
    final home = _Home(tester);
    await home.open();
    await home.run(1.6);
    home.scan(4, 4);
    await home.run(.3);
    home.scan(4, 4, stored: 4, done: true);
    await home.run(1);
    expect(find.text('4 songs'), findsOneWidget);
    expect(find.text('From your Music folder'), findsOneWidget);
    expect(find.text('Start listening'), findsNothing);
    await home.run(6);
    home.expectShelves();
    expect(find.textContaining('songs added'), findsNothing);
  });

  testWidgets('a place flies to its cover at another interface size', (
    tester,
  ) async {
    final home = _Home(tester);
    await home.open(scale: 1.2);
    await home.run(1.6);
    final paint = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is HomePlacesPainter,
    );
    final painter = tester.widget<CustomPaint>(paint).painter;
    const cover = Rect.fromLTWH(120, 480, 60, 60);
    final target = (painter! as HomePlacesPainter).toLocal(cover);
    final box = tester.renderObject<RenderBox>(paint);
    expect(
      box.localToGlobal(target.center),
      offsetMoreOrLessEquals(cover.center),
    );
    expect(target.width, moreOrLessEquals(50));
  });

  testWidgets('a cover that landed never fades with its shelf', (tester) async {
    final home = _Home(tester);
    await home.open();
    await home.run(1.6);
    home.scan(20, 20, stored: 20, done: true);
    final covers = find.byWidgetPredicate(
      (widget) => widget is HomeFirstCover && widget.slot != null,
      skipOffstage: false,
    );
    double opacity(Finder finder) => tester
        .widgetList<Opacity>(finder)
        .fold(1, (all, opacity) => all * opacity.opacity);
    var waited = 0;
    for (var frame = 0; frame < 300; frame++) {
      await home.run(1 / 30);
      for (final cover in covers.evaluate()) {
        final at = find.byElementPredicate((element) => element == cover);
        final own = find
            .descendant(of: at, matching: find.byType(Opacity))
            .first;
        final around = opacity(
          find.ancestor(of: at, matching: find.byType(Opacity)),
        );
        if (opacity(own) == 1) {
          expect(around, 1, reason: 'frame $frame');
        } else if (around > 0) {
          waited++;
        }
      }
    }
    expect(waited, greaterThan(0));
    home.expectShelves();
  });

  testWidgets('a folder without songs is said, and the offers go on', (
    tester,
  ) async {
    final home = _Home(tester);
    await home.open();
    await home.run(1.6);
    await tester.tap(find.text('Add a folder'));
    await home.run(.2);
    home.scan(0, 1);
    await home.run(1);
    home.scan(0, 1, done: true);
    await home.run(1);
    expect(find.text('No songs in Music'), findsOneWidget);
    expect(find.text('Add a folder'), findsOneWidget);
    await home.run(5);
    expect(find.text('No songs in Music'), findsNothing);
    expect(find.text(_start), findsOneWidget);
  });

  testWidgets('what is played takes a place each', (tester) async {
    final home = _Home(tester);
    await home.open();
    await home.run(1.6);
    home.play(0);
    await home.run(2);
    expect(find.text('Your first song'), findsOneWidget);
    expect(find.text('Play 0 by Someone'), findsOneWidget);
    home.play(1);
    await home.run(5);
    expect(find.text('Home is filling up'), findsOneWidget);
    expect(find.text('2 of 9'), findsOneWidget);
    expect(find.text('Add a folder'), findsOneWidget);
  });

  testWidgets('switching on a screen reader stops offers taking turns', (
    tester,
  ) async {
    final home = _Home(tester);
    await home.open();
    await home.run(1.6);
    expect(find.text('Songs on this phone'), findsOneWidget);
    final dispatcher = tester.binding.platformDispatcher;
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      accessibleNavigation: true,
    );
    await home.run(.7);
    expect(
      find.text('Songs you add to your Library or play show up here.'),
      findsOneWidget,
    );
    home.play(0);
    await home.run(.3);
    final controller = tester
        .widget<HomeFirstView>(find.byType(HomeFirstView))
        .controller;
    expect(controller.places!.isLanding, isFalse);
    expect(find.text('Your first song'), findsOneWidget);
  });

  testWidgets('reduced motion shows every offer and skips the flight', (
    tester,
  ) async {
    final home = _Home(tester);
    final semantics = tester.ensureSemantics();
    await home.open(still: true);
    await home.run(.8);
    expect(
      find.text('Songs you add to your Library or play show up here.'),
      findsOneWidget,
    );
    for (final offer in [
      'Songs on this phone',
      'Live radio',
      'Podcasts',
      'Search, with an extension',
      'Songs on your computer',
      'Songs on your server or NAS',
      'Audiobooks',
    ]) {
      expect(find.semantics.byLabel(offer), findsOne, reason: offer);
    }
    tester.semantics.performAction(
      find.semantics.byLabel('Live radio'),
      SemanticsAction.tap,
    );
    expect(home.tabs, [ShellTab.radio]);

    home.scan(12, 12, stored: 12, done: true);
    home.scan(12, 14, stored: 12);
    await home.run(.3);
    home.scan(14, 14, stored: 14, done: true);
    await home.run(3);
    home.expectShelves();
    semantics.dispose();
  });

  testWidgets('after the first run its songs come in once', (tester) async {
    final home = _Home(tester);
    await home.open(stored: 40, run: HomeFirstRun.covered);
    await home.run(1.5);
    // The last picture of the first run is still there.
    expect(find.text('40 songs').hitTestable(), findsNothing);
    home.container.read(homeFirstRunProvider.notifier).open();
    await home.run(2);
    expect(find.text('40 songs'), findsOneWidget);
    expect(home.container.read(homeFirstRunProvider), HomeFirstRun.none);
    await home.run(6);
    home.expectShelves();
  });

  testWidgets('a Home with songs is an ordinary one', (tester) async {
    final home = _Home(tester);
    await home.open(stored: 40);
    await home.run(.4);
    home.expectShelves();
    // A scan at the start of a session changes nothing.
    home.scan(10, 40, stored: 40);
    await home.run(1);
    home.expectShelves();
    expect(find.textContaining('Adding'), findsNothing);
  });

  testWidgets('the places make room for a computer that connects', (
    tester,
  ) async {
    final home = _Home(tester);
    await home.open();
    await home.run(1.6);
    expect(find.byType(HomeFirstView), findsOneWidget);
    home.container.read(_computer.notifier).attach();
    await home.run(4);
    expect(find.byType(HomeFirstView), findsNothing);
    expect(find.textContaining('Desk').hitTestable(), findsOneWidget);
    expect(find.byType(EmptyState), findsOneWidget);
  });

  testWidgets('a Home with a station keeps it and leads to a folder', (
    tester,
  ) async {
    final home = _Home(tester);
    await home.open(
      favorites: const [
        RadioStation(
          id: 'radio:custom:1',
          name: 'First station',
          streamUrl: 'https://example.com/first',
        ),
      ],
    );
    await home.run(1);
    expect(find.byType(HomeFirstView), findsNothing);
    expect(find.text('First station'), findsOneWidget);
    expect(find.byType(EmptyState), findsOneWidget);
    expect(find.text('Add a folder'), findsOneWidget);
    expect(find.text('Find music'), findsNothing);
  });
}

class _Library extends LocalLibraryNotifier {
  @override
  LocalLibraryState build() => LocalLibraryState();

  void put(LocalLibraryState next) => state = next;
}

class _Stored extends Notifier<int> {
  _Stored(this.first);

  final int first;

  @override
  int build() => first;

  void put(int next) => state = next;
}

final _stored = NotifierProvider<_Stored, int>(() => _Stored(0));

class _Playing extends Notifier<MediaItem?> {
  @override
  MediaItem? build() => null;

  void put(MediaItem next) => state = next;
}

final _playing = NotifierProvider<_Playing, MediaItem?>(_Playing.new);

class _Computer extends Notifier<HomeLinkDevice?> {
  @override
  HomeLinkDevice? build() => null;

  void attach() =>
      state = (name: 'Desk', count: 1, phone: false, hosting: false);
}

final _computer = NotifierProvider<_Computer, HomeLinkDevice?>(_Computer.new);

class _Run extends HomeFirstRunNotifier {
  _Run(this.first);

  final HomeFirstRun first;

  @override
  HomeFirstRun build() => first;
}

class _Player extends MusicPlayerController {
  int shuffles = 0;

  @override
  Future<bool> shuffleLibrary({String? artist}) async {
    shuffles++;
    return true;
  }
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

class _Radio extends RadioNotifier {
  _Radio(this.favorites);

  final List<RadioStation> favorites;

  @override
  RadioState build() => RadioState(favorites: favorites, isLoaded: true);
}
