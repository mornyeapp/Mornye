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
import 'package:mornye/widgets/player_artwork.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/album_cover.dart';
import 'support/fixed_settings.dart';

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
    await tester.pump();
    await tester.pump();

    final card = find.ancestor(
      of: find.text('Saved song'),
      matching: find.byType(InkWell),
    );
    final artwork = find.descendant(
      of: card.first,
      matching: find.byType(PlayerArtwork),
    );
    expect(tester.widget<PlayerArtwork>(artwork).artUri, cover);
  });

  testWidgets('desktop Home sets the shortcuts beside Continue listening', (
    tester,
  ) async {
    await _open(tester, desktop: true);
    expect(tester.takeException(), isNull);

    final continueHeader = tester.getRect(find.text('Continue listening'));
    final shortcutsHeader = tester.getRect(find.text('Shortcuts'));
    expect(shortcutsHeader.top, continueHeader.top);
    expect(shortcutsHeader.left, greaterThan(continueHeader.left + 400));

    // The shortcuts stack in one list as tall as the card beside it.
    final card = tester.getRect(
      find
          .ancestor(of: find.text('Saved song'), matching: find.byType(InkWell))
          .first,
    );
    final first = tester.getRect(
      find
          .ancestor(
            of: find.text('Shuffle library'),
            matching: find.byType(InkWell),
          )
          .first,
    );
    final last = tester.getRect(
      find
          .ancestor(
            of: find.text('Network storage'),
            matching: find.byType(InkWell),
          )
          .first,
    );
    expect(first.left, last.left);
    expect(first.top, card.top);
    expect(last.bottom, card.bottom);
    expect(first.height, greaterThanOrEqualTo(48));

    // A tonal card beside one quiet connected list, glyphs in the accent;
    // no shortcut stands out in its own color.
    Material materialOf(String text) => tester.widget<Material>(
      find.ancestor(of: find.text(text), matching: find.byType(Material)).first,
    );
    final scheme = Theme.of(
      tester.element(find.text('Saved song')),
    ).colorScheme;
    expect(materialOf('Saved song').color, scheme.secondaryContainer);
    for (final label in [
      'Shuffle library',
      'Equalizer',
      'Listening statistics',
      'Network storage',
    ]) {
      expect(materialOf(label).color, scheme.surfaceContainerLow);
    }
    expect(
      (materialOf('Shuffle library').shape! as RoundedRectangleBorder)
          .borderRadius,
      const BorderRadius.vertical(
        top: Radius.circular(20),
        bottom: Radius.circular(4),
      ),
    );
    expect(
      tester.widget<Icon>(find.byIcon(Icons.shuffle)).color,
      scheme.primary,
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Material && widget.color == scheme.primaryContainer,
      ),
      findsNothing,
    );
  });

  testWidgets('desktop Home sets the quiet card over the pills in a narrow '
      'pane', (tester) async {
    await _open(tester, desktop: true, width: 700);
    expect(tester.takeException(), isNull);
    expect(find.text('Shortcuts'), findsNothing);
    final card = find
        .ancestor(of: find.text('Saved song'), matching: find.byType(Material))
        .first;
    final scheme = Theme.of(tester.element(card)).colorScheme;
    expect(tester.widget<Material>(card).color, scheme.surfaceContainerLow);
    expect(
      tester.getRect(find.text('Shuffle library')).top,
      greaterThan(tester.getRect(card).bottom),
    );
    // The pills wrap inside the pane rather than run past its edge.
    for (final label in [
      'Shuffle library',
      'Equalizer',
      'Listening statistics',
      'Network storage',
    ]) {
      expect(tester.getRect(find.text(label)).right, lessThan(700 - 24));
    }
  });

  testWidgets('desktop Home without a session wraps the shortcuts as pills', (
    tester,
  ) async {
    await _open(tester, desktop: true, saved: false);
    expect(tester.takeException(), isNull);
    expect(find.text('Continue listening'), findsNothing);
    expect(find.text('Shortcuts'), findsNothing);
    // A pointer has no sideways swipe: the pills wrap from the margin.
    final row = find.byKey(const ValueKey('home-shortcut-pills'));
    expect(find.descendant(of: row, matching: find.byType(Wrap)), findsOne);
    final pills = [
      for (final label in [
        'Shuffle library',
        'Equalizer',
        'Listening statistics',
        'Network storage',
      ])
        find
            .ancestor(of: find.text(label), matching: find.byType(Material))
            .first,
    ];
    final scheme = Theme.of(tester.element(pills.first)).colorScheme;
    expect({
      for (final pill in pills)
        (tester.getRect(pill).top, tester.getRect(pill).height),
    }, hasLength(1));
    expect(tester.getRect(pills.first).left, 24);
    for (final pill in pills) {
      final material = tester.widget<Material>(pill);
      expect(material.color, scheme.surfaceContainerLow);
      expect(material.shape, isA<StadiumBorder>());
    }
  });

  testWidgets('a landscape tablet sets the shortcuts beside Continue '
      'listening at touch sizes', (tester) async {
    await _open(tester, desktop: false, width: 1100);
    expect(tester.takeException(), isNull);

    final continueHeader = tester.getRect(find.text('Continue listening'));
    final shortcutsHeader = tester.getRect(find.text('Shortcuts'));
    expect(shortcutsHeader.top, continueHeader.top);
    expect(shortcutsHeader.left, greaterThan(continueHeader.left + 400));
    expect(find.byKey(const ValueKey('home-shortcut-pills')), findsNothing);

    Rect inkOf(String text) => tester.getRect(
      find.ancestor(of: find.text(text), matching: find.byType(InkWell)).first,
    );
    final card = inkOf('Saved song');
    expect(inkOf('Shuffle library').top, card.top);
    expect(inkOf('Network storage').bottom, card.bottom);
    for (final label in [
      'Shuffle library',
      'Equalizer',
      'Listening statistics',
      'Network storage',
    ]) {
      expect(inkOf(label).height, greaterThanOrEqualTo(56));
    }
    // The hero's Play keeps at least a touch target.
    final play = tester.getSize(
      find
          .ancestor(
            of: find
                .descendant(
                  of: find
                      .ancestor(
                        of: find.text('Saved song'),
                        matching: find.byType(Material),
                      )
                      .first,
                  matching: find.byIcon(Icons.play_arrow),
                )
                .first,
            matching: find.byType(InkWell),
          )
          .first,
    );
    expect(play.shortestSide, greaterThanOrEqualTo(48));
    final scheme = Theme.of(
      tester.element(find.text('Saved song')),
    ).colorScheme;
    expect(
      tester
          .widget<Material>(
            find
                .ancestor(
                  of: find.text('Saved song'),
                  matching: find.byType(Material),
                )
                .first,
          )
          .color,
      scheme.secondaryContainer,
    );
  });

  testWidgets('a portrait tablet sets the quiet card over the pills and keeps '
      'a loaded song on it', (tester) async {
    await _open(
      tester,
      desktop: false,
      width: 800,
      playing: const MediaItem(id: 'loaded', title: 'Loaded song'),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Shortcuts'), findsNothing);
    final card = find
        .ancestor(of: find.text('Loaded song'), matching: find.byType(Material))
        .first;
    final scheme = Theme.of(tester.element(card)).colorScheme;
    final material = tester.widget<Material>(card);
    expect(material.color, scheme.surfaceContainerLow);
    expect(
      (material.shape! as RoundedRectangleBorder).borderRadius,
      BorderRadius.circular(24),
    );
    final row = find.byKey(const ValueKey('home-shortcut-pills'));
    expect(
      tester.widget<SingleChildScrollView>(row).scrollDirection,
      Axis.horizontal,
    );
    expect(
      tester.getRect(find.text('Shuffle library')).top,
      greaterThan(tester.getRect(card).bottom),
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Material && widget.color == scheme.primaryContainer,
      ),
      findsNothing,
    );
  });

  testWidgets('phones set the shortcuts in one row of pills under the card', (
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

  testWidgets('a phone resumes from one quiet card with one Play', (
    tester,
  ) async {
    await _open(tester, desktop: false, width: 400);
    expect(tester.takeException(), isNull);
    final card = find
        .ancestor(of: find.text('Saved song'), matching: find.byType(Material))
        .first;
    final scheme = Theme.of(tester.element(card)).colorScheme;
    final material = tester.widget<Material>(card);
    expect(material.color, scheme.surfaceContainerLow);
    expect(
      (material.shape! as RoundedRectangleBorder).borderRadius,
      BorderRadius.circular(24),
    );
    expect(
      tester.getSize(
        find.descendant(of: card, matching: find.byType(PlayerArtwork)),
      ),
      const Size(64, 64),
    );
    expect(
      tester.getSize(
        find.descendant(of: card, matching: find.byTooltip('Play')),
      ),
      const Size(48, 48),
    );
    // No strong container fill is left on Home.
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Material && widget.color == scheme.primaryContainer,
      ),
      findsNothing,
    );
  });

  // A 360 and a 393 dp phone at the largest Interface size.
  for (final (width, room) in [(277.0, 90.0), (302.0, 110.0)]) {
    testWidgets('a phone ${width.round()} wide shrinks the card cover for '
        'the title', (tester) async {
      await _open(tester, desktop: false, width: width);
      expect(tester.takeException(), isNull);
      final card = find
          .ancestor(
            of: find.text('Saved song'),
            matching: find.byType(Material),
          )
          .first;
      final cover = tester.getSize(
        find.descendant(of: card, matching: find.byType(PlayerArtwork)),
      );
      expect(cover.width, inInclusiveRange(48, 63));
      final title = find
          .ancestor(of: find.text('Saved song'), matching: find.byType(Column))
          .first;
      expect(tester.getSize(title).width, greaterThanOrEqualTo(room));
      expect(
        tester.getSize(
          find.descendant(of: card, matching: find.byTooltip('Play')),
        ),
        const Size(48, 48),
      );
    });
  }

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

  testWidgets('a phone folds the card away as a song loads and back as the '
      'player is cleared, moving what is under it', (tester) async {
    final items = StreamController<MediaItem?>();
    addTearDown(items.close);
    items.add(null);
    await _open(tester, desktop: false, width: 400, items: items.stream);
    final heading = find.text('Continue listening');
    final pill = find.text('Shuffle library');
    final card = find.byKey(const ValueKey(HomeSection.continueListening));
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

  testWidgets('a folding card keeps the song it offered', (tester) async {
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
      // A folding card takes no touch.
      final ignore = tester.widget<IgnorePointer>(
        find
            .descendant(
              of: find.byKey(const ValueKey(HomeSection.continueListening)),
              matching: find.byType(IgnorePointer),
            )
            .first,
      );
      expect(ignore.ignoring, isTrue);
    }
  });

  testWidgets('the desktop keeps a loaded song on Continue listening', (
    tester,
  ) async {
    await _open(
      tester,
      desktop: true,
      playing: const MediaItem(id: 'loaded', title: 'Loaded song'),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Continue listening'), findsOneWidget);
    expect(find.text('Loaded song'), findsOneWidget);
  });

  for (final desktop in [false, true]) {
    testWidgets('Continue listening can be left off Home '
        '(${desktop ? 'desktop' : 'phone'})', (tester) async {
      await _open(
        tester,
        desktop: desktop,
        width: desktop ? 1280 : 400,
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

    await tester.tap(find.text('Saved song'));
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
    await _open(tester, desktop: true);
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
