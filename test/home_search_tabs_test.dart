import 'dart:async';
import 'dart:collection';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kDoubleTapTimeout, kSecondaryMouseButton;
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, MethodChannel, SystemChannels;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_search_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/track_provider.dart';
import 'package:mornye/screens/album_screen.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/screens/settings/extensions_page.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/services/desktop_deep_links.dart';
import 'package:mornye/services/library_search.dart';
import 'package:mornye/services/music_player_service.dart'
    show PlayableMedia, PlaybackResumePreview;
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/utils/adaptive_layout.dart'
    show searchDesktopRecentHeight;
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';
import 'package:mornye/widgets/downloadable_cover.dart';
import 'package:mornye/widgets/home_feed/feed_art.dart';
import 'package:mornye/widgets/home_feed/feed_skeleton.dart';
import 'package:mornye/widgets/home_feed/feed_songs.dart';
import 'package:mornye/widgets/lazy_tab_view.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/progress_wave.dart';
import 'package:mornye/widgets/track_collection_quick_actions.dart';

import 'support/album_cover.dart';
import 'support/empty_library_lyrics.dart';
import 'support/pump_frames.dart';
import 'support/search_results_fixture.dart';
import 'support/tooltip_finder.dart';

void main() {
  for (final desktop in [false, true]) {
    for (final mornye in [false, true]) {
      testWidgets('Home keeps Resume without a player '
          '(desktop: $desktop, Mornye: $mornye)', (tester) async {
        debugDesktopPlatformOverride = desktop;
        addTearDown(() => debugDesktopPlatformOverride = null);
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        tester.view.physicalSize = desktop
            ? const Size(1280, 800)
            : const Size(430, 932);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final controller = _ResumeController();
        await _pumpStartupHome(
          tester,
          _StartupExtensions(),
          _StartupExplore(),
          mornye: mornye,
          feedDisabled: true,
          resume: const (
            media: PlayableMedia(
              id: 'saved-song',
              source: '/saved.flac',
              title: 'Last session',
              artist: 'Saved artist',
              duration: Duration(minutes: 3),
            ),
            position: Duration(seconds: 23),
          ),
          controller: controller,
          recentlyPlayed: Future.value(const <HomeRepeatTrack>[]),
        );
        await tester.pumpAndSettle();
        // Mornye waits this long for a Library that does not answer.
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expect(find.text('Last session'), findsOneWidget);
        if (mornye) {
          expect(find.text('Continue listening'), findsOneWidget);
          expect(find.text('Saved artist'), findsOneWidget);
          expect(
            tester
                .widget<LinearProgressIndicator>(
                  find.byType(LinearProgressIndicator),
                )
                .value,
            closeTo(23 / 180, 0.001),
          );
        } else {
          expect(find.text('Saved artist, 2:37 left'), findsOneWidget);
          expect(
            tester.widget<ProgressWave>(find.byType(ProgressWave)).at,
            const Duration(seconds: 23),
          );
        }
        // A Mornye computer labels the button instead of giving it a tooltip.
        await tester.tap(
          desktop && mornye ? find.text('Play') : findByTooltip('Play'),
        );
        await tester.pumpAndSettle();
        expect(controller.resumes, 1);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      });
    }
  }

  for (final result in ['nothing played', 'load error']) {
    testWidgets('Mornye Home holds the card until Recently Played settles '
        '($result)', (tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final recentlyPlayed = Completer<List<HomeRepeatTrack>>();
      await _pumpStartupHome(
        tester,
        _StartupExtensions(),
        _StartupExplore(),
        feedDisabled: true,
        resume: const (
          media: PlayableMedia(
            id: 'saved-song',
            source: '/saved.flac',
            title: 'Last session',
            artist: 'Saved artist',
            duration: Duration(minutes: 3),
          ),
          position: Duration(seconds: 23),
        ),
        recentlyPlayed: recentlyPlayed.future,
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Continue listening'), findsNothing);

      if (result == 'load error') {
        recentlyPlayed.completeError(StateError('Unavailable'));
      } else {
        recentlyPlayed.complete(const <HomeRepeatTrack>[]);
      }
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Continue listening'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('Home sections stay in place while the last session leaves', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final showPlayer = ValueNotifier(true);
    addTearDown(showPlayer.dispose);
    await _pumpStartupHome(
      tester,
      _StartupExtensions(),
      _StartupExplore(),
      mornye: false,
      feedDisabled: true,
      resume: const (
        media: PlayableMedia(
          id: 'saved-song',
          source: '/saved.flac',
          title: 'Last session',
          artist: 'Saved artist',
          duration: Duration(minutes: 3),
        ),
        position: Duration(seconds: 23),
      ),
      showPlayer: showPlayer,
    );
    // Home keeps looping animations, so time passes in fixed steps. Longer
    // ones count as a stall, and the card would still be opening.
    await pumpFrames(tester, 40);
    expect(find.text('Last session'), findsOneWidget);

    showPlayer.value = false;
    await tester.pump();
    final shown = tester.getTopLeft(find.text('Network storage')).dy;
    // As the card folds away the sections under it rise, never sinking.
    var previous = shown;
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final top = tester.getTopLeft(find.text('Network storage')).dy;
      expect(top, lessThanOrEqualTo(previous + 0.5));
      previous = top;
    }
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Last session'), findsNothing);
    final resting = tester.getTopLeft(find.text('Network storage')).dy;
    expect(resting, lessThan(shown - 50));
    expect(previous, moreOrLessEquals(resting, epsilon: 0.5));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  for (final (desktop, mornye) in [
    (false, false),
    (false, true),
    // The Mornye desktop Search shows the feed as Browse tiles instead.
    (true, false),
  ]) {
    testWidgets('Search keeps its feed layout through slow startup '
        '(desktop: $desktop, Mornye: $mornye)', (tester) async {
      debugDesktopPlatformOverride = desktop;
      addTearDown(() => debugDesktopPlatformOverride = null);
      tester.view.physicalSize = desktop
          ? const Size(1280, 800)
          : const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final extensions = _StartupExtensions();
      final explore = _StartupExplore();
      await _pumpStartupHome(
        tester,
        extensions,
        explore,
        mornye: mornye,
        mode: HomeTabMode.search,
      );

      expect(find.text('Recently visited artist'), findsNothing);
      expect(find.byType(ShimmerLoading), findsOneWidget);
      expect(find.byType(FeedSkeleton), mornye ? findsNothing : findsOneWidget);
      // Artwork placeholders stay square: a card's side padding narrows
      // them, so their height must shrink with it.
      final artwork = find
          .byType(SkeletonBox)
          .evaluate()
          .map((element) => element.size!)
          .where((size) => size.height > 40)
          .toList();
      if (mornye) expect(artwork, isNotEmpty);
      for (final size in artwork.where((_) => mornye)) {
        expect(size.width, size.height);
      }
      final searchRect = tester.getRect(find.byType(TextField));
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Recently visited artist'), findsNothing);

      extensions.update(
        const ExtensionState(extensions: [_feedExtension], isInitialized: true),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(explore._fetches, 1);
      expect(find.text('Recently visited artist'), findsNothing);
      expect(find.byType(ShimmerLoading), findsOneWidget);

      explore.update(
        const ExploreState(
          sections: [
            ExploreSection(
              uri: 'example:featured',
              title: 'Featured albums',
              items: [
                ExploreItem(
                  id: 'album-1',
                  uri: 'example:album:1',
                  type: 'album',
                  name: 'Feed album',
                  artists: 'Feed artist',
                ),
              ],
            ),
          ],
        ),
      );
      await tester.pump();
      expect(find.text('Featured albums'), findsOneWidget);
      expect(find.text('Recently visited artist'), findsNothing);
      // The Material feed dissolves out of its skeleton.
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(find.byType(ShimmerLoading), findsNothing);
      expect(tester.getRect(find.byType(TextField)), searchRect);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in const [Size(430, 932), Size(834, 1194)]) {
    testWidgets('large text fits under the feed covers at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 1.8;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final explore = _StartupExplore();
      await _pumpStartupHome(
        tester,
        _StartupExtensions(),
        explore,
        mode: HomeTabMode.search,
      );
      explore.update(
        const ExploreState(
          sections: [
            ExploreSection(
              uri: 'example:new',
              title: 'New albums',
              items: [
                ExploreItem(
                  id: 'album-1',
                  uri: 'example:album:1',
                  type: 'album',
                  name: 'Feed album',
                  artists: 'Feed artist',
                ),
              ],
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Feed artist'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('large text fits in the songs of a whole feed section', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final explore = _StartupExplore();
    await _pumpStartupHome(
      tester,
      _StartupExtensions(),
      explore,
      mode: HomeTabMode.search,
    );
    explore.update(
      const ExploreState(
        sections: [
          ExploreSection(
            uri: 'example:songs',
            title: 'New songs',
            items: [
              ExploreItem(
                id: 'track-1',
                uri: 'example:track:1',
                type: 'track',
                name: 'Feed song',
                artists: 'Feed artist',
              ),
            ],
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('New songs'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.byKey(const ValueKey('section-song-example:track:1')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  for (final desktop in [true, false]) {
    testWidgets('a Material ${desktop ? 'computer' : 'tablet'} feed tile '
        'offers what its click and cover long press do on a right click', (
      tester,
    ) async {
      debugDesktopPlatformOverride = desktop;
      addTearDown(() => debugDesktopPlatformOverride = null);
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final explore = _StartupExplore();
      await _pumpStartupHome(
        tester,
        _StartupExtensions(),
        explore,
        mornye: false,
        mode: HomeTabMode.search,
      );
      explore.update(
        const ExploreState(
          sections: [
            ExploreSection(
              uri: 'example:featured',
              title: 'Featured albums',
              items: [
                ExploreItem(
                  id: 'album-1',
                  uri: 'example:album:1',
                  type: 'album',
                  name: 'Feed album',
                  artists: 'Feed artist',
                  coverUrl: 'https://example.com/album.jpg',
                ),
                ExploreItem(
                  id: 'track-1',
                  uri: 'example:track:1',
                  type: 'track',
                  name: 'Feed song',
                  artists: 'Feed artist',
                  coverUrl: 'https://example.com/track.jpg',
                ),
              ],
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      Future<void> rightClick(String text) async {
        final gesture = await tester.startGesture(
          tester.getCenter(find.text(text)),
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await gesture.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }

      await rightClick('Feed album');
      if (!desktop) {
        expect(find.text('Open'), findsNothing);
        expect(find.text('Save Cover Art'), findsNothing);
        return;
      }
      expect(find.text('Open'), findsOneWidget);
      expect(find.text('Save Cover Art'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 400));

      // A song's menu is the one its click opens, with the cover's save.
      await rightClick('Feed song');
      expect(find.text('Go to Album'), findsOneWidget);
      await tester.tap(find.text('Save Cover Art'));
      // The chosen row blinks before it acts.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump();
      expect(find.text('Downloading...'), findsOneWidget);
      // The menu gives up on its cover's colors.
      await tester.pump(const Duration(seconds: 6));
      expect(tester.takeException(), isNull);
      // The menu's cover cannot be read here; let its colors time out.
      await tester.pump(const Duration(seconds: 5));
    });
  }

  for (final mornye in [false, true]) {
    testWidgets('Home shows its own sections whatever the feed does '
        '(Mornye=$mornye)', (tester) async {
      final extensions = _StartupExtensions();
      final explore = _StartupExplore();
      await _pumpStartupHome(tester, extensions, explore, mornye: mornye);
      expect(find.byType(ShimmerLoading), findsNothing);
      expect(find.byType(TextField), findsNothing);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomeTab)),
        listen: false,
      );
      expect(container.read(trackProvider.exists), isFalse);
      expect(container.read(exploreProvider.exists), isFalse);
      // Material's shortcut pills, which name themselves only to a reader.
      expect(find.text('Equalizer'), mornye ? findsNothing : findsOneWidget);

      container.read(extensionProvider);
      extensions.update(
        const ExtensionState(extensions: [_feedExtension], isInitialized: true),
      );
      await tester.pump();
      expect(container.read(trackProvider.exists), isFalse);
      expect(container.read(exploreProvider.exists), isFalse);
      container.read(exploreProvider);
      explore.update(
        const ExploreState(
          sections: [
            ExploreSection(
              uri: 'example:featured',
              title: 'Featured albums',
              items: [],
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Featured albums'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Equalizer'), mornye ? findsNothing : findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('Search subscribes only while the same page hosts Search', (
    tester,
  ) async {
    final mode = ValueNotifier(HomeTabMode.browse);
    addTearDown(mode.dispose);
    final extensions = _StartupExtensions();
    final explore = _StartupExplore();
    await _pumpStartupHome(tester, extensions, explore, modeChanges: mode);
    final page = tester.element(find.byType(HomeTab));
    final container = ProviderScope.containerOf(page, listen: false);
    expect(container.read(trackProvider.exists), isFalse);

    mode.value = HomeTabMode.search;
    await tester.pump();
    expect(container.read(trackProvider.exists), isTrue);
    // Discovery and initialization may also arrive in separate updates
    // before the same frame.
    extensions.update(const ExtensionState(isInitialized: true));
    extensions.update(
      const ExtensionState(extensions: [_feedExtension], isInitialized: true),
    );
    await tester.pump();
    expect(explore._fetches, 1);

    mode.value = HomeTabMode.browse;
    await tester.pump();
    extensions.update(const ExtensionState());
    extensions.update(
      const ExtensionState(extensions: [_feedExtension], isInitialized: true),
    );
    await tester.pump();
    expect(explore._fetches, 1);
    mode.value = HomeTabMode.search;
    await tester.pump();
    expect(tester.element(find.byType(HomeTab)), same(page));
    expect(explore._fetches, 2);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  for (final (mornye, result) in [
    for (final mornye in [false, true])
      for (final result in [
        'no extensions',
        'initialization error',
        'feed error',
        'empty feed',
      ])
        (mornye, result),
  ]) {
    testWidgets('Search leaves startup loading after $result '
        '(Mornye=$mornye)', (tester) async {
      final extensions = _StartupExtensions();
      final explore = _StartupExplore();
      await _pumpStartupHome(
        tester,
        extensions,
        explore,
        mornye: mornye,
        mode: HomeTabMode.search,
      );
      expect(find.byType(ShimmerLoading), findsOneWidget);
      extensions.update(
        ExtensionState(
          isInitialized: result != 'initialization error',
          error: result == 'initialization error'
              ? 'Unable to initialize'
              : null,
          extensions: result == 'feed error' || result == 'empty feed'
              ? const [_feedExtension]
              : const [],
        ),
      );
      explore.update(
        ExploreState(
          error: result == 'feed error' ? 'Offline' : null,
          lastFetched: result == 'empty feed' ? DateTime(2026, 10, 22) : null,
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byType(ShimmerLoading), findsNothing);
      // Nothing to search with: the page says so. With a provider but no
      // feed, it opens on recent searches.
      final showsSetupPrompt =
          result == 'no extensions' || result == 'initialization error';
      expect(
        find.text('No search providers yet'),
        showsSetupPrompt ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('Recently visited artist'),
        showsSetupPrompt ? findsNothing : findsOneWidget,
      );
      // A failed feed says so above the recents and can be fetched again.
      final feedError = find.text("Couldn't load the feed");
      expect(feedError, result == 'feed error' ? findsOneWidget : findsNothing);
      if (result == 'feed error') {
        final fetches = explore._fetches;
        await tester.tap(find.text('Retry'));
        await tester.pump();
        expect(explore._fetches, fetches + 1);
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final mornye in [false, true]) {
    testWidgets(
      'Search with its feed disabled skips startup loading (Mornye=$mornye)',
      (tester) async {
        final extensions = _StartupExtensions();
        final explore = _StartupExplore();
        await _pumpStartupHome(
          tester,
          extensions,
          explore,
          mornye: mornye,
          mode: HomeTabMode.search,
          feedDisabled: true,
        );
        extensions.update(
          const ExtensionState(
            extensions: [_feedExtension],
            isInitialized: true,
          ),
        );
        await tester.pump();
        expect(explore._fetches, 0);
        expect(find.text('Recently visited artist'), findsOneWidget);
        expect(find.byType(ShimmerLoading), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final mornye in [false, true]) {
    testWidgets('recent searches on a phone (Mornye=$mornye)', (tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pumpStartupHome(
        tester,
        _StartupExtensions(),
        _StartupExplore(),
        mornye: mornye,
        mode: HomeTabMode.search,
        feedDisabled: true,
      );
      expect(tester.takeException(), isNull);
      final theme = Theme.of(tester.element(find.text('Recent')));
      final scheme = theme.colorScheme;
      final heading = tester.widget<Text>(find.text('Recent')).style!;
      final clear = tester.widget<Text>(find.text('Clear All')).style!;
      final cover = tester.getRect(find.byType(DownloadableCover));
      final row = tester.getRect(
        find
            .ancestor(
              of: find.text('Recently visited artist'),
              matching: find.byType(InkWell),
            )
            .first,
      );
      if (mornye) {
        // Mornye keeps its rows as they were.
        expect(heading.fontSize, theme.textTheme.titleSmall!.fontSize);
        expect(clear.color, scheme.primary);
        expect(cover.width, isNot(52));
        expect(row.left, 16);
        // The heading and the covers start under the page title.
        expect(cover.left, 20);
        expect(tester.getTopLeft(find.text('Recent')).dx, cover.left);
      } else {
        // Boxed rows in one connected run, as the Search results.
        expect(heading.fontSize, theme.textTheme.titleLarge!.fontSize);
        expect(heading.color, scheme.onSurface);
        expect(clear.color, scheme.onSurfaceVariant);
        expect(cover.size, const Size(52, 52));
        expect(cover.left, 28);
        expect(row.left, 16);
        expect(row.right, 414);
        // One trailing control, a plain icon at the box's end.
        final controls = find.descendant(
          of: find
              .ancestor(
                of: find.text('Recently visited artist'),
                matching: find.byType(InkWell),
              )
              .first,
          matching: find.byType(AppIconButton),
        );
        expect(controls, findsOneWidget);
        expect(tester.getRect(controls).right, moreOrLessEquals(410));
        expect(tester.widget<AppIconButton>(controls).tooltip, 'Dismiss');
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }

  for (final artist in ['Example Artist', '']) {
    testWidgets('a recent album opens with its artist ("$artist")', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pumpStartupHome(
        tester,
        _StartupExtensions(),
        _StartupExplore(),
        mornye: false,
        mode: HomeTabMode.search,
        feedDisabled: true,
        recents: () => _RecentAlbum(artist),
      );
      await tester.pump(const Duration(seconds: 1));
      // The cover over the name takes the press.
      await tester.tap(find.text('Example Album'), warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final page = tester.widget<AlbumScreen>(find.byType(AlbumScreen));
      // An unknown one is left for the songs to tell.
      expect(page.artistName, artist.isEmpty ? isNull : artist);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 6));
    });
  }

  // A 393 and a 360 dp phone at the largest Interface size, with the mini
  // player and the bar over the bottom 150 dp.
  for (final size in [const Size(302, 655), const Size(277, 600)]) {
    testWidgets('Material Search keeps its empty state above the floating '
        'chrome at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(bottom: 150);
      addTearDown(tester.view.reset);
      final extensions = _StartupExtensions();
      await _pumpStartupHome(
        tester,
        extensions,
        _StartupExplore(),
        mornye: false,
        mode: HomeTabMode.search,
      );
      extensions.update(const ExtensionState(isInitialized: true));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final action = find.text('Get extensions');
      expect(find.text('No search providers yet'), findsOneWidget);
      expect(tester.getRect(action).bottom, lessThan(size.height - 150));
      expect(action.hitTestable(), findsOneWidget);
    });
  }

  testWidgets('Search can show restored feed content before extensions '
      'finish', (tester) async {
    final explore = _StartupExplore();
    await _pumpStartupHome(
      tester,
      _StartupExtensions(),
      explore,
      mode: HomeTabMode.search,
    );
    explore.update(
      const ExploreState(
        sections: [
          ExploreSection(
            uri: 'example:cached',
            title: 'Cached albums',
            items: [],
          ),
        ],
      ),
    );
    await tester.pump();
    expect(find.text('Cached albums'), findsOneWidget);
    expect(find.byType(ShimmerLoading), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final desktop in [false, true]) {
    testWidgets('first search extension collapses the empty Search prompt '
        '(desktop: $desktop)', (tester) async {
      debugDesktopPlatformOverride = desktop;
      addTearDown(() => debugDesktopPlatformOverride = null);
      tester.view.physicalSize = desktop
          ? const Size(1280, 800)
          : const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final extensions = _StartupExtensions();
      final homeVisible = ValueNotifier(true);
      addTearDown(homeVisible.dispose);
      final pages = PageController();
      addTearDown(pages.dispose);
      await _pumpStartupHome(
        tester,
        extensions,
        _StartupExplore(),
        mornye: false,
        mode: HomeTabMode.search,
        homeVisible: homeVisible,
        pages: pages,
      );
      extensions.update(const ExtensionState(isInitialized: true));
      await tester.pumpAndSettle();
      expect(find.text('No search providers yet'), findsOneWidget);

      homeVisible.value = false;
      pages.jumpToPage(1);
      await tester.pump();
      extensions.update(
        const ExtensionState(
          isInitialized: true,
          extensions: [
            Extension(
              id: 'example',
              name: 'example',
              displayName: 'Example',
              version: '1.0.0',
              description: '',
              enabled: true,
              status: 'loaded',
              searchBehavior: SearchBehavior(enabled: true),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      homeVisible.value = true;
      pages.jumpToPage(0);
      await tester.pump();

      expect(find.text('No search providers yet'), findsNothing);
      expect(find.text('Recently visited artist'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Recently visited artist')).dy,
        lessThan(300),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  for (final (size, layout) in [
    for (final layout in ['shelf', 'featured', 'quick-pick', 'quick-pick-menu'])
      (const Size(430, 932), layout),
    (const Size(1024, 768), 'featured'),
  ]) {
    testWidgets(
      'feed $layout menu follows its source after scrolling at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsProvider.overrideWith(_Settings.new),
              extensionProvider.overrideWith(_Extensions.new),
              exploreProvider.overrideWith(
                () => _Explore(
                  sections: List.generate(
                    6,
                    (index) => ExploreSection(
                      uri: 'example:section:$index',
                      title: 'Section $index',
                      isFeatured: layout == 'featured',
                      isQuickPicks: layout.startsWith('quick-pick'),
                      items: [
                        ExploreItem(
                          id: 'track-$index',
                          uri: 'example:track:$index',
                          type: 'track',
                          name: 'Feed track $index',
                          artists: '',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              downloadHistoryProvider.overrideWith(_History.new),
              recentAccessProvider.overrideWith(_Recent.new),
              trackProvider.overrideWith(_Search.new),
            ],
            child: MaterialApp(
              theme: MornyeTheme.build(Brightness.dark),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const HomeTab(mode: HomeTabMode.search),
            ),
          ),
        );
        await tester.pumpAndSettle();

        for (final index in [0, 5]) {
          final title = find.text('Feed track $index');
          if (index > 0) {
            await tester.scrollUntilVisible(
              title,
              300,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.pumpAndSettle();
          }
          final card = find
              .ancestor(
                of: title,
                matching: layout.startsWith('quick-pick')
                    ? find.byType(InkWell)
                    : find.byType(GestureDetector),
              )
              .first;
          await Scrollable.ensureVisible(tester.element(card), alignment: 0.3);
          await tester.pumpAndSettle();
          final control = layout == 'quick-pick-menu'
              ? find.descendant(of: card, matching: find.byType(IconButton))
              : card;
          final anchor = tester.getRect(control);
          await tester.tap(control);
          await tester.pumpAndSettle();

          expect(find.text('Download'), findsOneWidget);
          expect(find.text('Go to Album'), findsOneWidget);
          final menu = tester.getRect(find.byType(MornyeContextMenu));
          if (anchor.bottom + 8 + menu.height > size.height - 16 &&
              anchor.top - menu.height - 8 < 16) {
            // A tall featured card can leave no room on either side. The menu
            // stays at the bottom safe margin instead of covering the viewport.
            expect(menu.bottom, closeTo(size.height - 16, 1));
          } else {
            expect(
              menu.top,
              anyOf(
                closeTo(anchor.bottom + 8, 1),
                closeTo(anchor.top - menu.height - 8, 1),
              ),
            );
          }
          expect(menu.left, greaterThanOrEqualTo(16));
          expect(menu.right, lessThanOrEqualTo(size.width - 16));
          expect(menu.top, greaterThanOrEqualTo(16));
          expect(menu.bottom, lessThanOrEqualTo(size.height - 16));
          await tester.tapAt(const Offset(5, 5));
          await tester.pumpAndSettle();
          expect(find.byType(MornyeContextMenu), findsNothing);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final mornye in [false, true]) {
    testWidgets('desktop Search keeps typing after clearing the query '
        '(Mornye: $mornye)', (tester) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pumpStartupHome(
        tester,
        _StartupExtensions(),
        _StartupExplore(),
        mode: HomeTabMode.search,
        mornye: mornye,
        feedDisabled: true,
      );
      final field = find.byType(EditableText);
      await tester.enterText(field, 'a');
      await tester.pump();
      final editor = tester.widget<EditableText>(field);
      tester.testTextInput.enterText('');
      await tester.pump();
      expect(editor.focusNode.hasPrimaryFocus, isTrue);
      tester.testTextInput.enterText('b');
      await tester.pump();
      expect(editor.controller.text, 'b');
      await tester.tap(findByTooltip('Clear'));
      await tester.pump();
      expect(editor.controller.text, isEmpty);
      expect(editor.focusNode.hasPrimaryFocus, isTrue);
      tester.testTextInput.enterText('c');
      await tester.pump();
      expect(editor.controller.text, 'c');
    });
  }

  for (final titleBarInContent in [true, false]) {
    testWidgets('Mornye search toolbar supports mouse selection '
        '(native title bar: $titleBarInContent)', (tester) async {
      debugDesktopPlatformOverride = true;
      debugDesktopTitleBarInContentOverride = titleBarInContent;
      addTearDown(() {
        debugDesktopPlatformOverride = null;
        debugDesktopTitleBarInContentOverride = null;
      });
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pumpStartupHome(
        tester,
        _StartupExtensions(),
        _StartupExplore(),
        mode: HomeTabMode.search,
        feedDisabled: true,
      );
      // The controls share the 52pt title bar row with the window controls.
      expect(
        tester.getRect(find.byType(AppSearchField)).center.dy,
        desktopTitleBarHeight / 2,
      );
      expect(
        tester.getCenter(find.byKey(const ValueKey('search-scope'))).dy,
        desktopTitleBarHeight / 2,
      );
      final field = find.byType(EditableText);
      const query = 'two words';
      await tester.enterText(field, query);
      await tester.pump();
      final controller = tester.widget<EditableText>(field).controller;
      final start = tester.getRect(field).centerLeft + const Offset(6, 0);
      for (var click = 0; click < 3; click++) {
        await tester.tapAt(start, kind: PointerDeviceKind.mouse);
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(controller.selection.textInside(query), query);
      await tester.pump(kDoubleTapTimeout);
      await tester.dragFrom(
        start,
        const Offset(32, 0),
        kind: PointerDeviceKind.mouse,
      );
      expect(
        controller.selection.textInside(query).length,
        inInclusiveRange(1, query.length - 1),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  }

  for (final (featured, fromSong) in [
    (false, false),
    (true, false),
    (false, true),
  ]) {
    testWidgets('opening a feed album keeps the artwork (featured: $featured, '
        'Go to Album: $fromSong)', (tester) async {
      tester.view.physicalSize = const Size(780, 1840);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await checkOpeningCover(
        tester,
        // At 390dp a Material phone sets an album on its own at 148dp and
        // opens the page with a featured one across its width. Both decode
        // in steps.
        cacheWidth: fromSong ? 96 : (featured ? 960 : 384),
        pendingTitle: fromSong,
        open: (cover) async {
          final extensions = _StartupExtensions();
          final explore = _StartupExplore();
          await _pumpStartupHome(
            tester,
            extensions,
            explore,
            mornye: fromSong,
            mode: HomeTabMode.search,
          );
          extensions.update(
            const ExtensionState(
              extensions: [_feedExtension],
              isInitialized: true,
            ),
          );
          await tester.pump();
          explore.update(
            ExploreState(
              sections: [
                ExploreSection(
                  uri: 'example:new',
                  title: 'New',
                  isFeatured: featured,
                  isQuickPicks: fromSong,
                  items: [
                    ExploreItem(
                      id: 'a',
                      uri: fromSong ? 'example:track:a' : 'example:album:a',
                      type: fromSong ? 'track' : 'album',
                      name: fromSong ? 'Example Song' : 'Example Album',
                      albumId: fromSong ? 'record' : null,
                      artists: 'Example artist',
                      providerId: 'example',
                      coverUrl: cover,
                    ),
                  ],
                ),
              ],
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          if (fromSong) {
            await tester.tap(find.text('Example Song'));
            await tester.pumpAndSettle();
            await tester.tap(find.text('Go to Album'));
          } else {
            // The card handles taps in a layer above its caption.
            await tester.tapAt(tester.getCenter(find.text('Example Album')));
          }
        },
      );
    });
  }

  testWidgets('Material desktop Search runs across a full screen window', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    const size = Size(2000, 1200);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    ExploreItem item(String section, int index) => ExploreItem(
      id: '$section-$index',
      uri: 'example:album:$section-$index',
      type: 'album',
      name: '$section album $index',
      artists: 'Example artist',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          extensionProvider.overrideWith(_Extensions.new),
          exploreProvider.overrideWith(
            () => _Explore(
              sections: [
                ExploreSection(
                  uri: 'example:new',
                  title: 'New',
                  isFeatured: true,
                  items: [for (var i = 0; i < 6; i++) item('new', i)],
                ),
                ExploreSection(
                  uri: 'example:songs',
                  title: 'Best New Songs',
                  items: [for (var i = 0; i < 20; i++) item('songs', i)],
                ),
              ],
            ),
          ),
          downloadHistoryProvider.overrideWith(_History.new),
          recentAccessProvider.overrideWith(_Recent.new),
          trackProvider.overrideWith(_Search.new),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const HomeTab(mode: HomeTabMode.search),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // M3's 24dp window margin, not the centered reading column.
    final search = tester.getRect(find.byType(AppSearchField));
    expect(search.left, 24);
    expect(search.right, size.width - 24, reason: 'the search runs full');
    final pageTitle = tester.getTopLeft(find.text('Search').first).dx;
    for (final title in ['New', 'Best New Songs']) {
      expect(tester.getTopLeft(find.text(title)).dx, pageTitle, reason: title);
    }

    expect(
      tester.getTopLeft(find.text('new album 0')).dx,
      24,
      reason: 'the first featured card starts under the field',
    );
    // Both shelves still scroll to the window's edge.
    for (final title in ['new album 0', 'songs album 0']) {
      final shelf = find
          .ancestor(of: find.text(title), matching: find.byType(ListView))
          .first;
      expect(tester.getRect(shelf).left, 0, reason: title);
      expect(tester.getRect(shelf).right, size.width, reason: title);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Home stays personal while Search keeps its feed, query and results',
    (tester) async {
      final search = _Search();
      await _pumpSearchTabs(tester, search, mornye: true);
      expect(find.text('Featured albums'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Recently visited artist'), findsNothing);

      // Search opens on the feed; recent searches wait for the field.
      await tester.tap(find.text('Open Search'));
      await tester.pumpAndSettle();
      expect(find.text('Search'), findsWidgets);
      expect(find.text('Featured albums'), findsOneWidget);
      expect(find.text('Recently visited artist'), findsNothing);
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(find.text('Featured albums'), findsNothing);
      expect(find.text('Recently visited artist'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Example');
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Example',
      );
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(search._requests, 1);
      expect(find.text('Found artist'), findsOneWidget);

      await tester.tap(find.text('Open Home'));
      await tester.pumpAndSettle();
      expect(find.text('Featured albums'), findsNothing);
      expect(find.byType(TextField).hitTestable(), findsNothing);
      expect(find.text('Found artist').hitTestable(), findsNothing);

      await tester.tap(find.text('Open Search'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Example',
      );
      expect(find.text('Found artist'), findsOneWidget);
      expect(search._requests, 1);
      await tester.tap(findByTooltip('Clear'));
      await tester.pumpAndSettle();
      // An emptied field that is not being typed in returns to the feed.
      expect(find.text('Found artist'), findsNothing);
      expect(find.text('Recently visited artist'), findsNothing);
      expect(find.text('Featured albums'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('failed verification search can retry the same query', (
    tester,
  ) async {
    final search = _Search(failFirst: true);
    await _pumpSearchTabs(tester, search, mornye: true);
    await tester.tap(find.text('Open Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Example');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(search._requests, 1);
    expect(find.text('Found artist'), findsNothing);
    // Typed words, not a link: the card speaks of the search.
    expect(
      find.text('Search failed. Check your connection and try again.'),
      findsOneWidget,
    );
    expect(find.textContaining('this link'), findsNothing);

    await tester.tap(find.byType(TextField));
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(search._requests, 2);
    expect(find.text('Found artist'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a search link waits for the field and submits text once', (
    tester,
  ) async {
    final search = _Search();
    final links = DesktopDeepLinks(
      queueCallback: (_) => fail('Unexpected auth callback'),
    );
    ShellNavigationService.registerTabSelectionHandler(
      owner: search,
      handler: (tab) {
        expect(tab, ShellTab.search);
        ShellNavigationService.syncState(
          currentTabIndex: 1,
          tabs: const [ShellTab.home, ShellTab.search],
        );
      },
    );
    addTearDown(
      () => ShellNavigationService.unregisterTabSelectionHandler(search),
    );
    await _pumpSearchTabs(tester, search);
    await links.handle(Uri.parse('mornye://search?q=Artist%20%26%20Title'));
    await tester.pumpAndSettle();
    expect(search._requests, 0);
    await tester.tap(find.text('Open Search'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(search._requests, 1);
    expect(search._lastQuery, 'Artist & Title');
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      search._lastQuery,
    );
    expect(find.text('Found artist'), findsOneWidget);
    var rebuilds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.widget case HomeTab(mode: HomeTabMode.search)) rebuilds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);
    await tester.tap(find.text('Open Home'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open Search'));
    await tester.pumpAndSettle();
    expect(rebuilds, 0);
    expect(find.text('Found artist'), findsOneWidget);
    expect(search._requests, 1);
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    final focus = tester
        .widget<EditableText>(find.byType(EditableText))
        .focusNode;
    expect(focus.hasPrimaryFocus, isTrue);
    focus.unfocus();
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isFalse);
    expect(rebuilds, 0);

    await links.handle(Uri.parse('mornye://search?q=Older'));
    await links.handle(Uri.parse('mornye://search?q=AB'));
    await tester.pumpAndSettle();
    expect(search._requests, 2);
    expect(search._lastQuery, 'AB');
    expect(ShellNavigationService.hasPendingSearchQuery, isFalse);

    // A request arriving while the retained page is hidden waits for it.
    await tester.tap(find.text('Open Home'));
    await tester.pumpAndSettle();
    await links.handle(Uri.parse('mornye://search?q=Next'));
    await tester.pumpAndSettle();
    expect(search._requests, 2);
    await tester.tap(find.text('Open Search'));
    await tester.pumpAndSettle();
    expect(search._requests, 3);
    expect(search._lastQuery, 'Next');
    expect(ShellNavigationService.hasPendingSearchQuery, isFalse);
  });

  for (final choice in <String?>[null, 'missing', 'example']) {
    testWidgets('filter aliases follow the active extension ($choice)', (
      tester,
    ) async {
      final results = SearchFixtureResults();
      await pumpSearchFixture(
        tester,
        size: const Size(430, 932),
        mornye: false,
        settings: AppSettings(
          hasSearchedBefore: true,
          searchProvider: choice,
          defaultSearchTab: 'track',
        ),
        filters: const [
          SearchFilter(id: 'songs', label: 'Audio'),
          SearchFilter(id: 'records', label: 'LPs', icon: 'album'),
        ],
        results: results,
      );
      Finder selectedChip(String label) => find.descendant(
        of: find.byWidgetPredicate(
          (widget) => widget is AppChoiceChip && widget.selected,
        ),
        matching: find.text(label),
      );
      expect(results.requestedFilters.single, 'songs');
      expect(selectedChip('Audio'), findsOneWidget);

      await tester.tap(find.text('LPs'));
      await tester.pumpAndSettle();
      expect(results.requestedFilters.last, 'records');
      expect(selectedChip('LPs'), findsOneWidget);
    });
  }

  testWidgets('typing reuses the search extension until the list changes', (
    tester,
  ) async {
    final extensions = _StartupExtensions();
    await _pumpStartupHome(
      tester,
      extensions,
      _StartupExplore(),
      mornye: false,
      mode: HomeTabMode.search,
      feedDisabled: true,
    );
    final available = _CountingExtensions([
      for (var i = 0; i < 15; i++) _feedExtension.copyWith(id: 'example.$i'),
      _feedExtension,
    ]);
    extensions.update(
      ExtensionState(isInitialized: true, extensions: available),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'E');
    await tester.pumpAndSettle();
    available.reads = 0;
    for (final text in ['Ex', 'Exa', 'Exam', 'Examp', 'Exampl', 'Example']) {
      tester.testTextInput.enterText(text);
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(available.reads, 0);
    // The chosen extension disappears while the debounce is still pending.
    extensions.update(
      ExtensionState(isInitialized: true, extensions: [available.first]),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomeTab)),
      listen: false,
    );
    expect(container.read(trackProvider).searchExtensionId, 'example.0');
    expect(find.text('Found artist'), findsOneWidget);
  });

  testWidgets('submitting a live search keeps the results through keyboard '
      'dismissal', (tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final extensions = _StartupExtensions();
    await _pumpStartupHome(
      tester,
      extensions,
      _StartupExplore(),
      mornye: false,
      mode: HomeTabMode.search,
      feedDisabled: true,
    );
    extensions.update(
      const ExtensionState(isInitialized: true, extensions: [_feedExtension]),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomeTab)),
      listen: false,
    );
    final search = container.read(trackProvider.notifier) as _Search;
    await tester.enterText(find.byType(TextField), 'Ex');
    await tester.pump(const Duration(seconds: 1));
    expect(search._requests, 0);
    expect(find.text('Recently visited artist'), findsOneWidget);
    tester.testTextInput.enterText('Example');
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(search._requests, 1);
    expect(find.text('Found artist'), findsOneWidget);
    expect(container.read(trackProvider).isShowingRecentAccess, isTrue);

    var pages = 0;
    var rows = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.widget is HomeTab) pages++;
      if (element.widget case Text(data: 'Found artist')) rows++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    for (final bottom in [200.0, 100.0, 0.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: bottom);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    expect(search._requests, 1);
    expect(container.read(trackProvider).isShowingRecentAccess, isFalse);
    expect(find.text('Found artist'), findsOneWidget);
    expect((pages, rows), (0, 0));
    await tester.tap(findByTooltip('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Found artist'), findsNothing);
    expect(find.text('Recently visited artist'), findsOneWidget);
  });

  testWidgets('a delayed feed leaves the active search results in place', (
    tester,
  ) async {
    final extensions = _StartupExtensions();
    final explore = _StartupExplore();
    await _pumpStartupHome(
      tester,
      extensions,
      explore,
      mornye: false,
      mode: HomeTabMode.search,
    );
    extensions.update(
      const ExtensionState(isInitialized: true, extensions: [_feedExtension]),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Example');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    final result = tester.widget<Text>(find.text('Found artist'));
    explore.update(
      const ExploreState(
        sections: [
          ExploreSection(
            uri: 'example:new',
            title: 'New releases',
            items: [
              ExploreItem(
                id: 'album-1',
                uri: 'example:album:1',
                type: 'album',
                name: 'Feed album',
                artists: 'Feed artist',
              ),
            ],
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.text('Found artist')), same(result));
    await tester.tap(findByTooltip('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('New releases'), findsOneWidget);
  });

  testWidgets('a two-letter search runs again from a filter chip', (
    tester,
  ) async {
    final search = _Search();
    await _pumpSearchTabs(tester, search);
    await tester.tap(find.text('Open Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Ab');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(search._requests, 1);
    expect(find.text('Found artist'), findsOneWidget);

    final albums = find.text('Albums').first;
    await tester.ensureVisible(albums);
    await tester.tap(albums);
    await tester.pumpAndSettle();
    expect(search._requests, 2);
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets('Paste with an empty clipboard says so (Mornye: $mornye)', (
      tester,
    ) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final search = _Search();
      await _pumpSearchTabs(tester, search, mornye: mornye);
      await tester.tap(find.text('Open Search'));
      await tester.pumpAndSettle();
      // Material shows Paste once the field has focus.
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      await tester.tap(findByTooltip('Paste'));
      await tester.pumpAndSettle();
      expect(
        find.text('Nothing to paste. Copy a link or a song name first.'),
        findsOneWidget,
      );
      expect(search._requests, 0);
      expect(tester.takeException(), isNull);
    });
  }

  for (final withSearchExtension in [true, false]) {
    testWidgets('an empty search names its cause '
        '(search extension: $withSearchExtension)', (tester) async {
      await _pumpSearchTabs(
        tester,
        _EmptySearch(),
        withSearchExtension: withSearchExtension,
      );
      await tester.tap(find.text('Open Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Example');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      if (withSearchExtension) {
        // A mixed search found nothing of any kind.
        expect(find.text('No results'), findsOneWidget);
        expect(find.text('No songs found'), findsNothing);
        expect(find.text('Get extensions'), findsNothing);
      } else {
        // Nothing could search: the keyword is not the cause.
        expect(find.text('No search providers yet'), findsOneWidget);
        expect(find.text('Try another keyword'), findsNothing);
        await tester.tap(find.text('Get extensions'));
        await tester.pumpAndSettle();
        expect(find.byType(ExtensionsPage), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Search lists collection sections and guards missing sources', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          extensionProvider.overrideWith(_Extensions.new),
          exploreProvider.overrideWith(_Explore.new),
          downloadHistoryProvider.overrideWith(_History.new),
          recentAccessProvider.overrideWith(_Recent.new),
          trackProvider.overrideWith(_CollectionSearch.new),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: HomeTab(mode: HomeTabMode.search)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Example');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    // The filter chips repeat these labels above the section headers.
    final headers = [
      for (final title in ['Artists', 'Albums', 'Playlists'])
        tester.getTopLeft(find.text(title).last).dy,
    ];
    expect(headers, orderedEquals([...headers]..sort()));
    expect(find.text('Sort'), findsOneWidget);
    expect(
      tester.getCenter(find.text('Sort')).dy,
      closeTo(tester.getCenter(find.text('Artists').last).dy, 24),
    );
    for (final kind in ['artist', 'album', 'playlist']) {
      expect(find.byKey(ValueKey('$kind-$kind-0')), findsOneWidget);
      await tester.tap(find.text('Found $kind'));
      await tester.pump();
      expect(
        find.text('Cannot load Found $kind: missing extension source'),
        findsOneWidget,
      );
      ScaffoldMessenger.of(
        tester.element(find.byType(HomeTab)),
      ).removeCurrentSnackBar();
      await tester.pumpAndSettle();
    }
    expect(find.byType(HomeTab), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (brightness, itemType) in [
    for (final brightness in Brightness.values)
      for (final itemType in ['artist', 'track']) (brightness, itemType),
  ]) {
    testWidgets(
      'Search keeps field glass and scrolls $itemType results without blur in $brightness',
      (tester) async {
        tester.view.physicalSize = const Size(430, 650);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final search = _Search(resultCount: 120, itemType: itemType);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsProvider.overrideWith(_Settings.new),
              extensionProvider.overrideWith(_Extensions.new),
              exploreProvider.overrideWith(_Explore.new),
              downloadHistoryProvider.overrideWith(_History.new),
              downloadHistoryBatchExistsProvider.overrideWith(
                (ref, request) async => <String>{},
              ),
              downloadQueueLookupProvider.overrideWith(
                (ref) => DownloadQueueState().lookup,
              ),
              currentMediaItemProvider.overrideWithBuild(
                (ref, notifier) => Stream.value(null),
              ),
              recentAccessProvider.overrideWith(_Recent.new),
              trackProvider.overrideWith(() => search),
            ],
            child: MaterialApp(
              theme: MornyeTheme.build(brightness),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const HomeTab(mode: HomeTabMode.search),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(AppSearchField),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );
        await tester.enterText(find.byType(TextField), 'Example');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(find.text('Found $itemType 0'), findsOneWidget);
        expect(find.text('Found $itemType 119'), findsNothing);
        expect(
          find.descendant(
            of: find.ancestor(
              of: find.text('Found $itemType 0'),
              matching: find.byType(MornyeGlassPanel),
            ),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );

        await tester.scrollUntilVisible(
          find.text('Found $itemType 119'),
          500,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('Found $itemType 119').hitTestable(), findsOneWidget);
        expect(search._requests, 1);
        expect(
          find.descendant(
            of: find.ancestor(
              of: find.text('Found $itemType 119'),
              matching: find.byType(MornyeGlassPanel),
            ),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final grid in [false, true]) {
    testWidgets('Search looks up song history near the viewport (grid=$grid)', (
      tester,
    ) async {
      final batches = <int>[];
      await pumpSearchFixture(
        tester,
        size: Size(grid ? 1200 : 430, 900),
        mornye: false,
        filters: searchFixtureAllFilters,
        results: SearchFixtureResults(count: 0, songCount: 4096),
        settings: AppSettings(
          searchProvider: 'example',
          hasSearchedBefore: true,
          defaultSearchTab: 'track',
          searchViewMode: grid ? 'grid' : 'list',
        ),
        overrides: [
          downloadHistoryVisibleBatchExistsProvider.overrideWith((
            ref,
            request,
          ) {
            batches.add(request.tracks.length);
            return {
              for (final track in request.tracks)
                if (track.trackName == 'Found track 68') track.lookupKey,
            };
          }),
        ],
      );
      expect(find.text('Found track 0'), findsOneWidget);
      expect(batches, [64]);
      await tester.scrollUntilVisible(
        find.text('Found track 68'),
        500,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Found track 68').hitTestable(), findsOneWidget);
      // A tall grid is already halfway to the third block.
      expect(batches, [64, 64, if (grid) 64]);
      if (!grid) {
        final actions = tester.widgetList<TrackCollectionQuickActions>(
          find.byType(TrackCollectionQuickActions),
        );
        expect(
          [
            for (final action in actions)
              if (action.hasLocalPlaybackCandidate) action.track.id,
          ],
          ['track-68'],
        );
      }
    });
  }

  testWidgets('Search builds recent items as they enter the viewport', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          extensionProvider.overrideWith(_Extensions.new),
          // Without a feed, Search opens on recent searches.
          exploreProvider.overrideWith(() => _Explore(sections: const [])),
          downloadHistoryProvider.overrideWith(_History.new),
          recentAccessProvider.overrideWith(() => _Recent(itemCount: 10)),
          trackProvider.overrideWith(_Search.new),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const HomeTab(mode: HomeTabMode.search),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Recent artist 0'), findsOneWidget);
    expect(find.text('Recent artist 9'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Recent artist 9'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Recent artist 9').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Quick Picks keeps the covers of both columns while it moves', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final extensions = _StartupExtensions();
    final explore = _StartupExplore();
    await _pumpStartupHome(
      tester,
      extensions,
      explore,
      mornye: false,
      mode: HomeTabMode.search,
    );
    extensions.update(
      const ExtensionState(extensions: [_feedExtension], isInitialized: true),
    );
    explore.update(
      ExploreState(
        sections: [
          ExploreSection(
            uri: 'example:songs',
            title: 'Quick songs',
            isQuickPicks: true,
            items: [
              for (var i = 0; i < 10; i++)
                ExploreItem(
                  id: 'track-$i',
                  uri: 'example:track:$i',
                  type: 'track',
                  name: 'Feed track $i',
                  artists: 'Feed artist',
                ),
            ],
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final drag = await tester.startGesture(
      tester.getCenter(find.byType(FeedSongs)),
    );
    await drag.moveBy(const Offset(-100, 0));
    await tester.pump();
    await drag.moveBy(const Offset(-60, 0));
    await tester.pump();
    expect(find.byType(FeedCover), findsNWidgets(10));
    var covers = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.widget is FeedCover) covers++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);
    await drag.moveBy(const Offset(-190, 0));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.text('Feed track 5').hitTestable(), findsOneWidget);
    expect(covers, 0);

    // Both columns now fit beside each other, so the old place is too far.
    tester.view.physicalSize = const Size(1200, 932);
    await tester.pumpAndSettle();
    expect(find.text('Feed track 0').hitTestable(), findsOneWidget);
    expect(find.text('Feed track 5').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets('Quick Picks line up with the other feed sections on a '
        'tablet (Mornye=$mornye)', (tester) async {
      // Past both styles' centering widths, so the feed takes a side inset.
      tester.view.physicalSize = const Size(1800, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      ExploreItem item(String type, int index) => ExploreItem(
        id: '$type-$index',
        uri: 'example:$type:$index',
        type: type,
        name: 'Feed $type $index',
        artists: 'Feed artist',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_Settings.new),
            extensionProvider.overrideWith(_Extensions.new),
            exploreProvider.overrideWith(
              () => _Explore(
                sections: [
                  ExploreSection(
                    uri: 'example:albums',
                    title: 'New albums',
                    items: [for (var i = 0; i < 3; i++) item('album', i)],
                  ),
                  ExploreSection(
                    uri: 'example:songs',
                    title: 'Quick songs',
                    isQuickPicks: true,
                    items: [for (var i = 0; i < 10; i++) item('track', i)],
                  ),
                ],
              ),
            ),
            downloadHistoryProvider.overrideWith(_History.new),
            recentAccessProvider.overrideWith(_Recent.new),
            trackProvider.overrideWith(_Search.new),
          ],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const HomeTab(mode: HomeTabMode.search),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final shelf = tester.getTopLeft(find.text('New albums'));
      expect(shelf.dx, greaterThan(16));
      expect(tester.getTopLeft(find.text('Quick songs')).dx, shelf.dx);
      expect(shelf.dx, tester.getTopLeft(find.text('Search').first).dx);
      // The first card stands under its heading; Material's heading is set
      // 8 in, on the page title's edge.
      expect(
        tester
            .getTopLeft(
              find.byType(mornye ? DownloadableCover : FeedCover).first,
            )
            .dx,
        shelf.dx - (mornye ? 0 : 8),
      );

      if (!mornye) {
        // Material sets columns of four side by side.
        final first = tester.getTopLeft(find.text('Feed track 0'));
        final fifth = tester.getTopLeft(find.text('Feed track 4'));
        expect(fifth.dy, first.dy);
        expect(fifth.dx, greaterThan(first.dx + 400));
      }
      expect(tester.takeException(), isNull);
    });
  }

  Future<void> pumpDownloadedRecent(
    WidgetTester tester,
    _FileHistory history,
  ) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          extensionProvider.overrideWith(_Extensions.new),
          exploreProvider.overrideWith(() => _Explore(sections: const [])),
          downloadHistoryProvider.overrideWith(() => history),
          recentAccessProvider.overrideWith(() => _Recent(itemCount: 0)),
          trackProvider.overrideWith(_Search.new),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const HomeTab(mode: HomeTabMode.search),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a downloaded recent without a source id is found by its file', (
    tester,
  ) async {
    final history = _FileHistory();
    await pumpDownloadedRecent(tester, history);
    await tester.tap(find.text('Sent song'));
    await tester.pump();
    expect(history.pathLookups, ['/music/sent.flac']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a late recent lookup leaves a new search in focus', (
    tester,
  ) async {
    final lookup = Completer<void>();
    final history = _FileHistory(lookup: lookup);
    await pumpDownloadedRecent(tester, history);
    await tester.tap(find.text('Sent song'));
    await tester.pump();
    final field = find.byType(EditableText);
    await tester.enterText(field, 'ab');
    lookup.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(history.pathLookups, hasLength(1));
    expect(find.byType(TrackMetadataScreen), findsNothing);
    expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
    expect(find.text('ab'), findsOneWidget);
  });

  testWidgets(
    'a recent opens once while file details are pending and can close early',
    (tester) async {
      const channel = MethodChannel('com.zarz.mornye/backend');
      final messenger = tester.binding.defaultBinaryMessenger;
      final modified = Completer<String>();
      var reads = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getSafFileModTimes') {
          reads++;
          return modified.future;
        }
        return '{}';
      });
      addTearDown(() {
        if (!modified.isCompleted) modified.complete('{}');
        messenger.setMockMethodCallHandler(channel, null);
      });
      final lookup = Completer<void>();
      final history = _FileHistory(lookup: lookup);
      await pumpDownloadedRecent(tester, history);
      await tester.tap(find.text('Sent song'));
      await tester.tap(find.text('Sent song'));
      lookup.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 96));
      await tester.pump();
      expect(reads, greaterThan(0));
      final details = find.byType(TrackMetadataScreen, skipOffstage: false);
      expect(details, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 60));
      Navigator.of(tester.element(details)).pop();
      await tester.pumpAndSettle();
      modified.complete('{}');
      await tester.pumpAndSettle();
      expect(details, findsNothing);
      await tester.enterText(find.byType(EditableText), 'xy');
      await tester.pumpAndSettle();
      expect(find.text('xy'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Mornye desktop Search centers the field over a row of recent '
      'cards and can search the library instead', (tester) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final libraryQueries = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          extensionProvider.overrideWith(_Extensions.new),
          exploreProvider.overrideWith(
            () => _Explore(
              sections: [
                for (final title in ['New releases', 'Empty section'])
                  ExploreSection(
                    uri: 'example:$title',
                    title: title,
                    items: [
                      if (title == 'New releases')
                        for (var index = 0; index < 3; index++)
                          ExploreItem(
                            id: 'album-$index',
                            uri: 'example:album:$index',
                            type: 'album',
                            name: 'Browse album $index',
                            artists: '',
                            coverUrl: 'https://example.com/cover-$index.jpg',
                          ),
                    ],
                  ),
              ],
            ),
          ),
          downloadHistoryProvider.overrideWith(_History.new),
          recentAccessProvider.overrideWith(() => _Recent(itemCount: 6)),
          trackProvider.overrideWith(_Search.new),
          ...emptyLibraryLyrics,
          librarySearchProvider.overrideWith((ref, request) async {
            libraryQueries.add(request.query);
            return switch (request.kind) {
              LibrarySearchKind.songs || LibrarySearchKind.artists => [
                LibrarySearchHit(
                  kind: request.kind,
                  id: 'owned',
                  title: 'Owned ${request.kind.name} ${request.query}',
                ),
              ],
              _ => [],
            };
          }),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const HomeTab(mode: HomeTabMode.search),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Search'), findsNothing);
    final field = tester.getRect(find.byType(AppSearchField));
    expect(field.center.dx, closeTo(640, 1));
    expect(find.text('Recently Searched'), findsOneWidget);

    final cards = find.byKey(const ValueKey('recent-access-cards'));
    expect(cards, findsOneWidget);
    final first = tester.getRect(find.text('Recent artist 0'));
    final second = tester.getRect(find.text('Recent artist 1'));
    expect(second.top, closeTo(first.top, 1));
    expect(second.left, greaterThan(first.right));
    // Recents are 70 pt filled tiles in one row under a 15 pt heading.
    expect(
      tester.getSize(find.byKey(const ValueKey('artist:recent-0'))).height,
      searchDesktopRecentHeight,
    );
    expect(
      tester
          .widget<ListView>(
            find.descendant(of: cards, matching: find.byType(ListView)),
          )
          .scrollDirection,
      Axis.horizontal,
    );
    expect(
      find.ancestor(
        of: find.text('Recent artist 0'),
        matching: find.byType(Card),
      ),
      findsNothing,
    );
    expect(
      tester.widget<Text>(find.text('Recently Searched')).style?.fontSize,
      15,
    );
    expect(tester.widget<Text>(find.text('Clear All')).style?.fontSize, 13);

    expect(find.text('Browse'), findsOneWidget);
    expect(find.text('Empty section'), findsNothing);
    expect(find.text('New releases'), findsOneWidget);
    final tile = find.byKey(const ValueKey('browse-example:New releases'));
    final layers = find.descendant(
      of: tile,
      matching: find.byType(CachedNetworkImage),
    );
    expect(layers, findsNWidgets(2));
    final size = tester.getSize(tile);
    expect(tester.getSize(layers.first), size);
    expect(tester.getSize(layers.last), Size.square(size.height));
    for (final image in tester.widgetList<CachedNetworkImage>(layers)) {
      expect(image.imageUrl, 'https://example.com/cover-0.jpg');
      expect(image.memCacheWidth, size.height.round());
    }
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('Browse album 2'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('search-scope')),
        matching: find.text('Library'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Search Your Library'), findsOneWidget);
    expect(find.text('Recently Searched'), findsNothing);
    expect(find.text('Browse'), findsNothing);

    await tester.enterText(find.byType(TextField), 'song');
    await tester.pumpAndSettle(const Duration(seconds: 1));

    expect(libraryQueries, contains('song'));
    expect(find.text('Search Your Library'), findsNothing);
    // Artists lead as artwork; songs follow as rows, with no filter chips.
    final artist = tester.getRect(find.text('Owned artists song'));
    final song = tester.getRect(find.text('Owned songs song'));
    expect(artist.top, lessThan(song.top));
    expect(find.text('All'), findsNothing);

    await tester.tap(find.text('Artists'));
    await tester.pumpAndSettle();
    expect(find.text('All'), findsOneWidget);
    expect(find.text('Owned songs song'), findsNothing);
    expect(find.text('Found artist'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Mornye desktop Search says when its feed failed', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final extensions = _StartupExtensions();
    final explore = _StartupExplore();
    await _pumpStartupHome(
      tester,
      extensions,
      explore,
      mode: HomeTabMode.search,
    );
    extensions.update(
      const ExtensionState(extensions: [_feedExtension], isInitialized: true),
    );
    explore.update(const ExploreState(error: 'Offline'));
    await tester.pumpAndSettle();
    expect(find.text('Recently Searched'), findsOneWidget);
    expect(find.text("Couldn't load the feed"), findsOneWidget);
    final fetches = explore._fetches;
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(explore._fetches, fetches + 1);

    // A feed that arrives replaces the message with its tiles.
    explore.update(
      const ExploreState(
        sections: [
          ExploreSection(
            uri: 'example:new',
            title: 'New releases',
            items: [
              ExploreItem(
                id: 'album-0',
                uri: 'example:album:0',
                type: 'album',
                name: 'Browse album 0',
                artists: '',
              ),
            ],
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text("Couldn't load the feed"), findsNothing);
    expect(find.text('New releases'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final withSearchExtension in [false, true]) {
    testWidgets('Mornye Home without a feed still shows local playback '
        '(search extension: $withSearchExtension)', (tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(_Settings.new),
            extensionProvider.overrideWith(
              withSearchExtension ? _Extensions.new : _NoExtensions.new,
            ),
            exploreProvider.overrideWith(() => _Explore(sections: const [])),
            downloadHistoryProvider.overrideWith(_History.new),
            recentAccessProvider.overrideWith(_Recent.new),
            trackProvider.overrideWith(_Search.new),
            homeRecentlyPlayedProvider.overrideWith((ref) async => const []),
            currentMediaItemProvider.overrideWithBuild(
              (ref, notifier) => Stream.value(null),
            ),
            playbackResumeProvider.overrideWith(
              (ref) async => const (
                media: PlayableMedia(
                  id: 'local-song',
                  source: '/local.flac',
                  title: 'Local song',
                  artist: 'Local artist',
                ),
                position: Duration(seconds: 10),
              ),
            ),
          ],
          child: MaterialApp(
            theme: MornyeTheme.build(Brightness.dark),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const HomeTab(mode: HomeTabMode.browse),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Home waits this long for a Library that does not answer.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(find.text('Continue listening'), findsOneWidget);
      expect(find.text('Local song'), findsOneWidget);
      expect(find.text('Shortcuts'), findsNothing);
      expect(find.text('No search providers yet'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}

class _Tabs extends StatefulWidget {
  const _Tabs();

  @override
  State<_Tabs> createState() => _TabsState();
}

class _TabsState extends State<_Tabs> {
  int _index = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: LazyTabView(
      index: _index,
      children: [
        TickerMode(
          key: const ValueKey('home'),
          enabled: _index == 0,
          child: const HomeTab(mode: HomeTabMode.browse),
        ),
        TickerMode(
          key: const ValueKey('search'),
          enabled: _index == 1,
          child: const HomeTab(mode: HomeTabMode.search),
        ),
      ],
    ),
    bottomNavigationBar: Row(
      children: [
        for (final (index, label) in [(0, 'Open Home'), (1, 'Open Search')])
          TextButton(
            onPressed: () {
              FocusManager.instance.primaryFocus?.unfocus();
              setState(() => _index = index);
            },
            child: Text(label),
          ),
      ],
    ),
  );
}

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() =>
      const AppSettings(searchProvider: 'example', hasSearchedBefore: true);
}

const _feedExtension = Extension(
  id: 'example',
  name: 'example',
  displayName: 'Example',
  version: '1.0.0',
  description: '',
  enabled: true,
  status: 'loaded',
  capabilities: {'homeFeed': true},
  searchBehavior: SearchBehavior(enabled: true),
);

Future<void> _pumpSearchTabs(
  WidgetTester tester,
  TrackNotifier search, {
  bool mornye = false,
  bool withSearchExtension = true,
}) async {
  tester.view.physicalSize = const Size(430, 932);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(_Settings.new),
        extensionProvider.overrideWith(
          withSearchExtension ? _Extensions.new : _NoExtensions.new,
        ),
        exploreProvider.overrideWith(_Explore.new),
        downloadHistoryProvider.overrideWith(_History.new),
        recentAccessProvider.overrideWith(_Recent.new),
        trackProvider.overrideWith(() => search),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const _Tabs(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpStartupHome(
  WidgetTester tester,
  _StartupExtensions extensions,
  _StartupExplore explore, {
  bool mornye = true,
  HomeTabMode mode = HomeTabMode.browse,
  ValueNotifier<HomeTabMode>? modeChanges,
  bool feedDisabled = false,
  ValueNotifier<bool>? homeVisible,
  PageController? pages,
  PlaybackResumePreview? resume,
  MusicPlayerController? controller,
  ValueNotifier<bool>? showPlayer,
  Future<List<HomeRepeatTrack>>? recentlyPlayed,
  RecentAccessNotifier Function()? recents,
}) => tester.pumpWidget(
  ProviderScope(
    overrides: [
      settingsProvider.overrideWith(() => _StartupSettings(feedDisabled)),
      if (recentlyPlayed != null)
        homeRecentlyPlayedProvider.overrideWith((ref) => recentlyPlayed),
      extensionProvider.overrideWith(() => extensions),
      exploreProvider.overrideWith(() => explore),
      downloadHistoryProvider.overrideWith(_History.new),
      recentAccessProvider.overrideWith(recents ?? _Recent.new),
      trackProvider.overrideWith(_Search.new),
      if (resume != null) ...[
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream.value(null),
        ),
        playbackResumeProvider.overrideWith((ref) async => resume),
      ],
      if (controller != null)
        musicPlayerControllerProvider.overrideWithValue(controller),
      if (showPlayer != null)
        playerUiEnabledProvider.overrideWith((ref) {
          void changed() => ref.invalidateSelf();
          showPlayer.addListener(changed);
          ref.onDispose(() => showPlayer.removeListener(changed));
          return showPlayer.value;
        }),
    ],
    child: MaterialApp(
      theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: modeChanges != null
          ? ValueListenableBuilder(
              valueListenable: modeChanges,
              builder: (context, value, _) => HomeTab(mode: value),
            )
          : homeVisible == null
          ? HomeTab(mode: mode)
          : ValueListenableBuilder(
              valueListenable: homeVisible,
              builder: (context, visible, _) => PageView(
                controller: pages,
                children: [
                  TickerMode(
                    enabled: visible,
                    child: HomeTab(key: const ValueKey('home'), mode: mode),
                  ),
                  const Scaffold(key: ValueKey('other')),
                ],
              ),
            ),
    ),
  ),
);

class _StartupSettings extends _Settings {
  _StartupSettings(this.feedDisabled);

  final bool feedDisabled;

  @override
  AppSettings build() => super.build().copyWith(
    homeFeedProvider: feedDisabled ? AppSettings.homeFeedProviderOff : null,
  );
}

class _ResumeController extends MusicPlayerController {
  int resumes = 0;

  @override
  Future<bool> resumeSavedSession() async {
    resumes++;
    return true;
  }
}

class _CountingExtensions extends ListBase<Extension> {
  _CountingExtensions(this.items);
  final List<Extension> items;
  int reads = 0;

  @override
  int get length => items.length;
  @override
  Extension operator [](int index) {
    reads++;
    return items[index];
  }

  @override
  set length(int value) => throw UnsupportedError('read only');
  @override
  void operator []=(int index, Extension value) =>
      throw UnsupportedError('read only');
}

class _StartupExtensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState();

  void update(ExtensionState next) => state = next;
}

class _StartupExplore extends ExploreNotifier {
  @override
  ExploreState build() => const ExploreState();

  void update(ExploreState next) => state = next;

  int _fetches = 0;

  @override
  Future<void> fetchHomeFeed({bool forceRefresh = false}) async {
    _fetches++;
  }
}

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(
    isInitialized: true,
    extensions: [
      Extension(
        id: 'example',
        name: 'example',
        displayName: 'Example',
        version: '1.0.0',
        description: '',
        enabled: true,
        status: 'loaded',
        hasMetadataProvider: true,
        searchBehavior: SearchBehavior(enabled: true),
      ),
    ],
  );
}

class _NoExtensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(isInitialized: true);
}

class _Explore extends ExploreNotifier {
  _Explore({List<ExploreSection>? sections})
    : _sections =
          sections ??
          const [
            ExploreSection(
              uri: 'example:featured',
              title: 'Featured albums',
              items: [],
            ),
          ];

  final List<ExploreSection> _sections;

  @override
  ExploreState build() => ExploreState(sections: _sections);
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

/// One song with no source id, as songs sent over Link arrive.
class _FileHistory extends DownloadHistoryNotifier {
  _FileHistory({this.lookup});

  final Completer<void>? lookup;
  final pathLookups = <String>[];

  @override
  DownloadHistoryState build() => DownloadHistoryState(
    items: [
      DownloadHistoryItem(
        id: 'history-1',
        trackName: 'Sent song',
        artistName: 'Sent artist',
        albumName: 'Sent album',
        filePath: lookup == null
            ? '/music/sent.flac'
            : 'content://library/document/sent.flac',
        service: 'example-provider',
        downloadedAt: DateTime(2026, 1, 2),
      ),
    ],
  );

  @override
  Future<DownloadHistoryItem?> getByFilePathAsync(String filePath) async {
    pathLookups.add(filePath);
    if (lookup == null) return null;
    await lookup!.future;
    return state.items.single;
  }

  @override
  Future<DownloadHistoryItem?> getBySpotifyIdAsync(String spotifyId) async =>
      null;
}

class _Recent extends RecentAccessNotifier {
  _Recent({this.itemCount = 1});

  final int itemCount;

  @override
  RecentAccessState build() => RecentAccessState(
    isLoaded: true,
    items: List.generate(
      itemCount,
      (index) => RecentAccessItem(
        id: 'recent-$index',
        name: itemCount == 1
            ? 'Recently visited artist'
            : 'Recent artist $index',
        type: RecentAccessType.artist,
        accessedAt: DateTime(2026, 1, itemCount - index),
        providerId: 'example',
      ),
    ),
  );
}

class _RecentAlbum extends RecentAccessNotifier {
  _RecentAlbum(this.artist);

  final String artist;

  @override
  RecentAccessState build() => RecentAccessState(
    isLoaded: true,
    items: [
      RecentAccessItem(
        id: 'recent-album',
        name: 'Example Album',
        subtitle: artist,
        type: RecentAccessType.album,
        accessedAt: DateTime(2026),
      ),
    ],
  );
}

class _CollectionSearch extends TrackNotifier {
  @override
  Future<void> customSearch(
    String extensionId,
    String query, {
    Map<String, dynamic>? options,
    String? selectedFilter,
    bool allowVerificationRetry = true,
  }) async {
    state = TrackState(
      hasSearchText: true,
      searchExtensionId: 'example',
      tracks: [
        for (final kind in ['playlist', 'album', 'artist'])
          Track(
            id: '$kind-0',
            name: 'Found $kind',
            artistName: '',
            albumName: '',
            duration: 0,
            itemType: kind,
          ),
      ],
    );
  }
}

class _EmptySearch extends TrackNotifier {
  @override
  Future<void> search(String query, {String? filterOverride}) async {
    state = const TrackState(hasSearchText: true);
  }

  @override
  Future<void> customSearch(
    String extensionId,
    String query, {
    Map<String, dynamic>? options,
    String? selectedFilter,
    bool allowVerificationRetry = true,
  }) async {
    state = const TrackState(hasSearchText: true);
  }
}

class _Search extends TrackNotifier {
  _Search({
    bool failFirst = false,
    this.resultCount = 1,
    this.itemType = 'artist',
  }) : _failFirst = failFirst;

  final bool _failFirst;
  final int resultCount;
  final String itemType;
  int _requests = 0;
  String? _lastQuery;

  @override
  Future<void> customSearch(
    String extensionId,
    String query, {
    Map<String, dynamic>? options,
    String? selectedFilter,
    bool allowVerificationRetry = true,
  }) async {
    _lastQuery = query;
    _requests++;
    if (_failFirst && _requests == 1) {
      state = const TrackState(
        hasSearchText: true,
        error: 'verification_required',
      );
      return;
    }
    state = TrackState(
      hasSearchText: true,
      isShowingRecentAccess: state.isShowingRecentAccess,
      searchExtensionId: extensionId,
      tracks: List.generate(
        resultCount,
        (index) => Track(
          id: '$itemType-$index',
          name: resultCount == 1 ? 'Found $itemType' : 'Found $itemType $index',
          artistName: '',
          albumName: '',
          duration: 0,
          itemType: itemType,
          source: 'example',
        ),
      ),
    );
  }
}
