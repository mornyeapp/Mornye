import 'dart:async';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryMouseButton;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/home_layout.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_mixes_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/weekly_releases_provider.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/screens/weekly_releases_screen.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/weekly_releases.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/home_stage/home_stage.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/album_cover.dart';
import 'support/fixed_settings.dart';
import 'support/pump_frames.dart';
import 'support/tooltip_finder.dart';

const _cover = 'network://nas/Album/cover.jpg';

/// The Material Home without a feed, resuming a saved song unless
/// [saved] is false, with [playing] loaded in the player, or [items] as
/// they come.
Widget _home({
  bool saved = true,
  bool card = true,
  List<WeeklyRelease> releases = const [],
  _GoneSession? gone,
  MediaItem? playing,
  Stream<MediaItem?>? items,
}) => ProviderScope(
  overrides: [
    if (gone != null)
      musicPlayerControllerProvider.overrideWithValue(
        _RefusingController(gone),
      ),
    homeNewReleasesProvider.overrideWith((ref) => Stream.value(releases)),
    weeklyReleasesProvider.overrideWith(
      (ref, refresh) async => WeeklyReleaseFeed(releases),
    ),
    settingsProvider.overrideWith(
      () => FixedSettingsNotifier(
        AppSettings(
          searchProvider: 'example',
          homeFeedProvider: AppSettings.homeFeedProviderOff,
          hasSearchedBefore: true,
          homeContinueListening: card,
        ),
      ),
    ),
    extensionProvider.overrideWith(_Extensions.new),
    exploreProvider.overrideWith(_Explore.new),
    downloadHistoryProvider.overrideWith(_History.new),
    downloadQueueProvider.overrideWith(_Queue.new),
    recentAccessProvider.overrideWith(_Recent.new),
    libraryMixesProvider.overrideWith((ref) async => const []),
    playerUiEnabledProvider.overrideWithValue(true),
    currentMediaItemProvider.overrideWithBuild(
      (ref, notifier) => items ?? Stream<MediaItem?>.value(playing),
    ),
    playbackResumeProvider.overrideWith(
      (ref) async => saved && !(gone?.cleared ?? false)
          ? (
              media: const PlayableMedia(
                id: 'network://nas/Album/song.flac',
                source: 'network://nas/Album/song.flac',
                title: 'Saved song',
                artist: 'Artist',
                networkArtworkSource: _cover,
              ),
              position: const Duration(seconds: 23),
            )
          : null,
    ),
  ],
  child: MaterialApp(
    theme: AppTheme.dark(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: const HomeTab(),
  ),
);

/// Opens [_home] in a [width] wide window, as the desktop app when
/// [desktop] is true.
Future<void> _open(
  WidgetTester tester, {
  required bool desktop,
  double width = 1280,
  bool saved = true,
  bool card = true,
  List<WeeklyRelease> releases = const [],
  MediaItem? playing,
  Stream<MediaItem?>? items,
}) async {
  tester.view.physicalSize = Size(width, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  debugDesktopPlatformOverride = desktop;
  addTearDown(() => debugDesktopPlatformOverride = null);
  await tester.pumpWidget(
    _home(
      saved: saved,
      card: card,
      releases: releases,
      playing: playing,
      items: items,
    ),
  );
  await tester.pump();
  await tester.pump();
  // A section that arrives opens its space; let it finish before a touch.
  await _settle(tester);
}

/// Lets a menu, sheet or route finish opening. Home keeps an animation
/// running, so it never settles; short frames let the menu spring run.
Future<void> _settle(WidgetTester tester) async {
  for (var frame = 0; frame < 10; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('Continue listening shows a network cover not stored yet', (
    tester,
  ) async {
    const cover = _cover;
    await tester.pumpWidget(_home());
    await pumpFrames(tester);

    expect(find.text('Saved song'), findsOneWidget);
    expect(
      tester
          .widgetList<PlayerArtwork>(find.byType(PlayerArtwork))
          .map((artwork) => artwork.artUri),
      contains(cover),
    );
  });

  for (final width in [700.0, 2200.0]) {
    testWidgets('a computer ${width.round()} wide keeps the shortcuts over '
        'the stage, with or without a session', (tester) async {
      for (final saved in [true, false]) {
        await tester.pumpWidget(const SizedBox());
        await _open(tester, desktop: true, width: width, saved: saved);
        expect(tester.takeException(), isNull);
        expect(find.text('Shortcuts'), findsNothing);
        final chips = tester.getRect(
          find.byKey(const ValueKey('home-shortcut-chips')),
        );
        // On the greeting's line, under the bar's row.
        expect(chips.center.dy, inInclusiveRange(56, 100));
        expect(chips.right, width - 24);
        final title = find.text('Saved song');
        expect(title, saved ? findsOneWidget : findsNothing);
        if (!saved) continue;
        final stage = tester.getRect(find.byType(HomeStage));
        expect(stage.top, greaterThan(chips.bottom));
        expect((stage.left, stage.right), (12, width - 24));
        expect(stage.contains(tester.getCenter(title)), isTrue);
      }
    });
  }

  // From a 360 dp phone at the largest Interface size to a tablet on its
  // side.
  for (final width in [277.0, 302.0, 400.0, 800.0, 1100.0]) {
    testWidgets('a touch screen ${width.round()} wide resumes from the stage '
        'with its one Play', (tester) async {
      await _open(tester, desktop: false, width: width);
      expect(tester.takeException(), isNull);
      expect(find.text('Shortcuts'), findsNothing);
      expect(find.text('Continue listening'), findsNothing);
      final stage = tester.getRect(find.byType(HomeStage));
      expect(stage.left, width - stage.right);
      final title = tester.getRect(find.text('Saved song'));
      expect(stage.contains(title.topLeft), isTrue);
      expect(title.width, greaterThan(0));
      final play = tester.getRect(findByTooltip('Play'));
      expect(play.shortestSide, greaterThanOrEqualTo(48));
      expect(title.overlaps(play), isFalse);
      // The pills run under it, clear of what Play hangs out.
      expect(
        tester.getRect(find.byKey(const ValueKey('home-shortcut-pills'))).top,
        greaterThanOrEqualTo(play.bottom),
      );
    });
  }

  testWidgets('phones set the shortcuts in one row of pills under the stage', (
    tester,
  ) async {
    await _open(tester, desktop: false, width: 400);
    expect(tester.takeException(), isNull);
    // The row names itself to screen readers; no heading over it.
    expect(find.text('Shortcuts'), findsNothing);
    final row = find.byKey(const ValueKey('home-shortcut-pills'));
    expect(
      tester.widget<SingleChildScrollView>(row).scrollDirection,
      Axis.horizontal,
    );
    final pill = find
        .ancestor(
          of: find.text('Shuffle library'),
          matching: find.byType(Material),
        )
        .first;
    final shuffle = tester.getRect(pill);
    expect(shuffle.left, 16);
    expect(shuffle.height, 48);
    for (final label in [
      'Equalizer',
      'Listening statistics',
      'Network storage',
    ]) {
      expect(
        tester.getCenter(find.text(label)).dy,
        moreOrLessEquals(shuffle.center.dy, epsilon: 0.5),
      );
    }
    // Every pill is the same quiet stadium; none is emphasized.
    final scheme = Theme.of(tester.element(pill)).colorScheme;
    final material = tester.widget<Material>(pill);
    expect(material.color, scheme.surfaceContainerLow);
    expect(material.shape, isA<StadiumBorder>());
    expect(
      shuffle.top,
      greaterThan(tester.getRect(find.text('Saved song')).bottom),
    );
  });

  testWidgets('without a saved session the phone keeps its shortcuts '
      'when playback starts and stops', (tester) async {
    final items = StreamController<MediaItem?>.broadcast();
    addTearDown(items.close);
    await _open(
      tester,
      desktop: false,
      width: 400,
      saved: false,
      items: items.stream,
    );
    // Keep the player stream active as the mini player does.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomeTab)),
      listen: false,
    );
    final subscription = container.listen(currentMediaItemProvider, (_, _) {});
    addTearDown(subscription.close);
    final row = find.byKey(const ValueKey('home-shortcut-pills'));
    final shortcuts = tester.widget<SingleChildScrollView>(row);
    for (final item in [const MediaItem(id: 'song', title: 'Song'), null]) {
      items.add(item);
      await _settle(tester);
      expect(container.read(currentMediaItemProvider).value, item);
      expect(find.text('Continue listening'), findsNothing);
      expect(tester.widget<SingleChildScrollView>(row), same(shortcuts));
    }
  });

  testWidgets('a phone leaves a loaded song to the mini player', (
    tester,
  ) async {
    await _open(
      tester,
      desktop: false,
      width: 400,
      playing: const MediaItem(id: 'loaded', title: 'Loaded song'),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Continue listening'), findsNothing);
    expect(find.text('Loaded song'), findsNothing);
    expect(find.text('Saved song'), findsNothing);
    expect(find.text('Shuffle library'), findsOneWidget);
  });

  testWidgets('the first saved session opens a previously empty stage', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_home());
    // The sliver has laid out the closed slot, but it paints no pixels yet.
    final stage = find.byKey(
      const ValueKey(HomeSection.mixes),
      skipOffstage: false,
    );
    final heights = [tester.getSize(stage).height];
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      heights.add(tester.getSize(stage).height);
    }
    expect(heights.first, 0);
    expect(find.text('Saved song'), findsOneWidget);
    expect(heights.last, greaterThan(100));
    for (var i = 1; i < heights.length; i++) {
      final step = heights[i] - heights[i - 1];
      expect(step, inInclusiveRange(-.5, heights.last / 3), reason: 'Frame $i');
    }
  });

  testWidgets('a slow first layout does not swallow a closing stage', (
    tester,
  ) async {
    final items = StreamController<MediaItem?>();
    addTearDown(items.close);
    items.add(null);
    await _open(tester, desktop: false, width: 400, items: items.stream);
    final card = find.byKey(const ValueKey(HomeSection.mixes));
    final height = tester.getSize(card).height;
    items.add(const MediaItem(id: 'loaded', title: 'Loaded song'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 140));
    expect(
      tester.getSize(card).height,
      inExclusiveRange(2 * height / 3, height),
    );
    await _settle(tester);
    expect(find.byType(HomeStage), findsNothing);
  });

  testWidgets('covering Home releases the closing stage before returning', (
    tester,
  ) async {
    final items = StreamController<MediaItem?>();
    addTearDown(items.close);
    items.add(null);
    await _open(tester, desktop: false, width: 400, items: items.stream);
    final navigator = Navigator.of(tester.element(find.byType(HomeTab)));
    final card = find.byKey(
      const ValueKey(HomeSection.mixes),
      skipOffstage: false,
    );
    final height = tester.getSize(card).height;
    items.add(const MediaItem(id: 'loaded', title: 'Loaded song'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 32));
    expect(tester.getSize(card).height, inExclusiveRange(0, height));
    unawaited(
      navigator.push<void>(
        PageRouteBuilder<void>(
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (_, _, _) => const Scaffold(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final held = find.byType(HomeStage, skipOffstage: false).evaluate().length;
    final hiddenHeight = tester.getSize(card).height;
    // Return to Home before checking so the player stream can close.
    navigator.pop();
    await tester.pump();
    await tester.pump();
    expect(held, 0);
    expect(hiddenHeight, 0);
    expect(tester.getSize(card).height, 0);
    items.add(null);
    await _settle(tester);
    expect(tester.getSize(card).height, height);
  });

  testWidgets('reducing motion settles a stage that is folding away', (
    tester,
  ) async {
    final items = StreamController<MediaItem?>();
    addTearDown(items.close);
    items.add(null);
    await _open(tester, desktop: false, width: 400, items: items.stream);
    final card = find.byKey(
      const ValueKey(HomeSection.mixes),
      skipOffstage: false,
    );
    final height = tester.getSize(card).height;
    items.add(const MediaItem(id: 'loaded', title: 'Loaded song'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 48));
    expect(tester.getSize(card).height, inExclusiveRange(0, height));
    final dispatcher = tester.platformDispatcher;
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      reduceMotion: true,
    );
    await tester.pump();
    expect(tester.getSize(card).height, 0);
    items.add(null);
    await tester.pump();
    await tester.pump();
    expect(tester.getSize(card).height, height);
  });

  testWidgets('a phone folds the stage away as a song loads and back as the '
      'player is cleared, moving what is under it', (tester) async {
    final items = StreamController<MediaItem?>();
    addTearDown(items.close);
    items.add(null);
    await _open(tester, desktop: false, width: 400, items: items.stream);
    final heading = find.byType(HomeStage);
    final pill = find.text('Shuffle library');
    final card = find.byKey(const ValueKey(HomeSection.mixes));
    final shownAt = tester.getRect(pill).top;
    final room = tester.getSize(card).height;
    expect(room, greaterThan(100));

    final built = <String, int>{};
    debugOnRebuildDirtyWidget = (element, _) {
      final type = '${element.widget.runtimeType}';
      if (type.startsWith('_Home') && type != '_HomeFold') {
        built[type] = (built[type] ?? 0) + 1;
      }
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);

    /// The pill's place on each frame until it stops. Only the frame that
    /// brings the change builds anything.
    Future<List<double>> track() async {
      await tester.pump();
      final tops = <double>[];
      for (var frame = 0; frame < 60; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (frame == 0) built.clear();
        tops.add(tester.getRect(pill).top);
        if (tops.length > 2 && tops[tops.length - 3] == tops.last) break;
      }
      return tops;
    }

    items.add(const MediaItem(id: 'loaded', title: 'Loaded song'));
    final rising = await track();
    expect(rising.length, greaterThan(6));
    // It rises, never jumping a third of the way in a frame.
    var previous = shownAt;
    for (final top in rising) {
      expect(top, lessThanOrEqualTo(previous + 0.5));
      expect(previous - top, lessThan(room / 3));
      previous = top;
    }
    expect(rising.last, moreOrLessEquals(shownAt - room, epsilon: 0.5));
    // Nothing on Home is built again while it folds.
    expect(built, isEmpty);
    expect(heading, findsNothing);
    expect(find.text('Loaded song'), findsNothing);

    items.add(null);
    final sinking = await track();
    expect(sinking.length, greaterThan(6));
    previous = shownAt - room;
    for (final top in sinking) {
      expect(top, greaterThanOrEqualTo(previous - 0.5));
      expect(top - previous, lessThan(room / 3));
      previous = top;
    }
    expect(sinking.last, moreOrLessEquals(shownAt, epsilon: 0.5));
    expect(heading, findsOneWidget);
    expect(find.text('Saved song'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a folding stage keeps the song it offered', (tester) async {
    final items = StreamController<MediaItem?>();
    addTearDown(items.close);
    items.add(null);
    await _open(tester, desktop: false, width: 400, items: items.stream);
    items.add(const MediaItem(id: 'loaded', title: 'Loaded song'));
    await tester.pump();
    for (var frame = 0; frame < 3; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text('Saved song'), findsOneWidget);
      expect(find.text('Loaded song'), findsNothing);
      // While it folds it takes no touch.
      final ignore = tester.widget<IgnorePointer>(
        find
            .descendant(
              of: find.byKey(const ValueKey(HomeSection.mixes)),
              matching: find.byType(IgnorePointer),
            )
            .first,
      );
      expect(ignore.ignoring, isTrue);
    }
  });

  for (final desktop in [false, true]) {
    testWidgets('a ${desktop ? 'computer' : 'tablet'} leaves a loaded song to '
        'the player', (tester) async {
      const playing = MediaItem(id: 'loaded', title: 'Loaded song');
      await _open(tester, desktop: desktop, width: 1100, playing: playing);
      expect(tester.takeException(), isNull);
      expect(find.byType(HomeStage), findsNothing);
      expect(find.text('Loaded song'), findsNothing);
    });
  }

  for (final desktop in [false, true]) {
    testWidgets('Continue listening can be left off Home '
        '(${desktop ? 'desktop' : 'phone'})', (tester) async {
      await _open(
        tester,
        desktop: desktop,
        // Wide enough for the shortcuts' names in the test font.
        width: desktop ? 2200 : 400,
        card: false,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Continue listening'), findsNothing);
      expect(find.text('Saved song'), findsNothing);
      expect(find.text('Shuffle library'), findsOneWidget);
    });
  }

  testWidgets('Continue listening says so when its songs are gone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final gone = _GoneSession();
    await tester.pumpWidget(_home(gone: gone));
    await tester.pump();
    await tester.pump();
    await _settle(tester);

    // The picture takes the tap, not its words.
    await tester.tapAt(tester.getCenter(find.text('Saved song')));
    await _settle(tester);
    expect(gone.cleared, isTrue);
    expect(
      find.text('The songs from your last session are no longer available.'),
      findsOneWidget,
    );
    expect(find.text('Saved song'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long press changes a shortcut and Reset restores them', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await _open(tester, desktop: false, width: 400);

    await tester.longPress(find.text('Equalizer'));
    await _settle(tester);
    await tester.tap(find.text('Change shortcut'));
    await _settle(tester);
    expect(
      find.text('A shortcut already on Home swaps places with this one'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Loved'));
    await _settle(tester);
    await tester.tap(find.text('Loved'));
    await _settle(tester);

    // Loved takes the Equalizer's place beside Shuffle.
    expect(find.text('Equalizer'), findsNothing);
    expect(
      tester.getRect(find.text('Loved')).top,
      tester.getRect(find.text('Shuffle library')).top,
    );

    await tester.longPress(find.text('Loved'));
    await _settle(tester);
    await tester.tap(find.text('Reset shortcuts'));
    await _settle(tester);
    expect(find.text('Loved'), findsNothing);
    expect(find.text('Equalizer'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shortcuts can be removed down to none and added back', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await _open(tester, desktop: false, width: 400);

    await tester.longPress(find.text('Equalizer'));
    await _settle(tester);
    // Nothing to add while all four slots are taken.
    expect(find.text('Add shortcut'), findsNothing);
    await tester.tap(find.text('Remove shortcut'));
    await _settle(tester);
    expect(find.text('Equalizer'), findsNothing);
    expect(find.text('Shuffle library'), findsOneWidget);

    await tester.longPress(find.text('Shuffle library'));
    await _settle(tester);
    await tester.tap(find.text('Add shortcut'));
    await _settle(tester);
    await tester.ensureVisible(find.text('Loved'));
    await _settle(tester);
    await tester.tap(find.text('Loved'));
    await _settle(tester);
    expect(find.text('Loved'), findsOneWidget);

    for (final label in [
      'Shuffle library',
      'Listening statistics',
      'Network storage',
      'Loved',
    ]) {
      await tester.ensureVisible(find.text(label));
      await _settle(tester);
      await tester.longPress(find.text(label));
      await _settle(tester);
      await tester.tap(find.text('Remove shortcut'));
      await _settle(tester);
    }
    // With nothing left the section leaves Home.
    expect(find.byKey(const ValueKey('home-shortcut-pills')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a right-click opens the shortcut menu on desktop', (
    tester,
  ) async {
    await _open(tester, desktop: true, width: 2200);
    await _settle(tester);
    final click = await tester.startGesture(
      tester.getCenter(find.text('Network storage')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await click.up();
    await _settle(tester);
    expect(find.text('Change shortcut'), findsOneWidget);
    expect(find.text('Reset shortcuts'), findsOneWidget);
  });

  testWidgets('opening a new release keeps the Home artwork', (tester) async {
    await checkOpeningCover(
      tester,
      // A phone's 148dp shelf cover, rounded up to the next 64 pixels.
      cacheWidth: 192,
      open: (cover) async {
        await _open(
          tester,
          desktop: false,
          width: 400,
          saved: false,
          releases: [
            WeeklyRelease(
              id: 'release-1',
              name: 'Example release',
              artist: 'Example artist',
              providerId: 'example',
              coverUrl: cover,
              date: DateTime(2026, 10, 2),
            ),
          ],
        );
        await _settle(tester);
        await tester.ensureVisible(find.text('Example release'));
        await tester.pump();
        await tester.tap(find.text('Example release'));
      },
    );
  });

  testWidgets('new releases show as a shelf that opens the full list', (
    tester,
  ) async {
    await _open(
      tester,
      desktop: false,
      width: 400,
      releases: [
        WeeklyRelease(
          id: 'release-1',
          name: 'Example release',
          artist: 'Example artist',
          providerId: 'example',
          date: DateTime(2026, 10, 2),
        ),
      ],
    );
    await tester.pump();
    expect(find.text('Example release'), findsOneWidget);
    expect(find.text('Example artist'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.ensureVisible(find.text('New releases'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('New releases'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(WeeklyReleasesScreen), findsOneWidget);
  });

  testWidgets('no releases leave no heading', (tester) async {
    await _open(tester, desktop: false, width: 400);
    expect(find.text('New releases'), findsNothing);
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

/// An idle queue. The real one restores itself and, on a Linux desktop,
/// runs xdg-user-dir to find the Music folder.
class _Queue extends DownloadQueueNotifier {
  @override
  DownloadQueueState build() => const DownloadQueueState();
}

class _Recent extends RecentAccessNotifier {
  @override
  RecentAccessState build() => const RecentAccessState(isLoaded: true);
}

/// The saved session, cleared once a resume finds none of its songs.
class _GoneSession {
  bool cleared = false;
}

class _RefusingController extends MusicPlayerController {
  _RefusingController(this.session);

  final _GoneSession session;

  @override
  Future<bool> resumeSavedSession() async {
    session.cleared = true;
    return false;
  }
}
