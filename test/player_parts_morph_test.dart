import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/routes/player_morph.dart';
import 'package:mornye/screens/now_playing_screen.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart';
import 'package:mornye/widgets/expressive_playback_transport.dart';
import 'package:mornye/widgets/material_player_layout.dart';
import 'package:mornye/widgets/mini_player.dart';

import 'support/fixed_settings.dart';

const _title = 'A Long Song Title That Takes Two Lines Here';
const _surface = ValueKey('player-surface');
const _copy = ValueKey('player-mini-handover');

class _Player extends MusicPlayerController {
  @override
  Future<void> togglePlayPause(bool isPlaying) async {}

  @override
  Future<void> next() async {}
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);
}

class _Routes extends NavigatorObserver {
  Route<dynamic>? last;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      last = route;
}

const _song = MediaItem(
  id: 'song',
  title: _title,
  artist: 'Artist Name',
  duration: Duration(minutes: 3),
);

Widget _app(
  _Routes routes, {
  required bool square,
  Stream<MediaItem?>? songs,
  List<MediaItem> queue = const [],
}) => ProviderScope(
  overrides: [
    currentMediaItemProvider.overrideWithBuild(
      (ref, notifier) => songs ?? Stream.value(_song),
    ),
    playQueueProvider.overrideWith((ref) => Stream.value(queue)),
    currentQueueIndexProvider.overrideWith(
      (ref) => queue.indexWhere(
        (song) =>
            song.id ==
            ref.watch(currentMediaItemProvider.select((s) => s.value?.id)),
      ),
    ),
    playbackStateProvider.overrideWith((ref) => const Stream.empty()),
    playbackPlayingProvider.overrideWithValue(false),
    playbackLoadingProvider.overrideWithValue(false),
    playbackPositionProvider.overrideWithValue(const Duration(seconds: 42)),
    activeRemotePlaybackProvider.overrideWithValue(null),
    musicPlayerControllerProvider.overrideWithValue(_Player()),
    mornyeLiquidGlassProvider.overrideWithValue(false),
    backdropBlurEnabledProvider.overrideWithValue(false),
    downloadHistoryProvider.overrideWith(_History.new),
    libraryCollectionsProvider.overrideWith(_Collections.new),
    settingsProvider.overrideWith(
      () => FixedSettingsNotifier(
        AppSettings(playerCoverStyle: square ? 'default' : 'fullscreen'),
      ),
    ),
  ],
  child: MaterialApp(
    theme: AppTheme.dark(),
    navigatorObservers: [routes],
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: Align(
        alignment: Alignment.bottomCenter,
        child: FloatingChrome(
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(height: FloatingChrome.gap),
              MiniPlayer(floating: true, bottomPadding: FloatingChrome.gap),
            ],
          ),
        ),
      ),
    ),
  ),
);

/// How much of what [finder] paints shows: the fades above it, under the
/// card's fill where the page still wears it.
double _shown(WidgetTester tester, Finder finder) {
  var shown = 1.0;
  for (
    RenderObject? node = tester.renderObject(finder.first);
    node != null;
    node = node.parent
  ) {
    if (node is RenderOpacity) shown *= node.opacity;
    if (node is RenderAnimatedOpacity) shown *= node.opacity.value;
    if (node is RenderPlayerMorphPart) shown *= node.shown;
  }
  final fill = find.byKey(const ValueKey('player-card-fill'));
  final page = find.byType(NowPlayingScreen);
  if (fill.evaluate().isNotEmpty &&
      find.descendant(of: page, matching: finder).evaluate().isNotEmpty) {
    final decoration =
        tester.widget<DecoratedBox>(fill).decoration as BoxDecoration;
    shown *= 1 - (decoration.color?.a ?? 0);
  }
  return shown;
}

/// The title that shows at [open]: the mini player's [copy] or the [page]'s
/// own, never both at once and never neither.
Finder _oneTitle(WidgetTester tester, Finder copy, Finder page, double open) {
  final copyShows = copy.evaluate().isEmpty ? 0.0 : _shown(tester, copy);
  final pageShows = _shown(tester, page);
  expect(math.min(copyShows, pageShows), 0, reason: 'two titles at $open');
  expect(
    math.max(copyShows, pageShows),
    greaterThan(0.5),
    reason: 'title at $open',
  );
  return copyShows > pageShows ? copy : page;
}

/// The share of the start of [finder]'s box inside the surface and the
/// screen. A scrolling line runs past its clip, so only its start counts.
double _inside(WidgetTester tester, Finder finder, Rect screen) {
  final whole = tester.getRect(finder.first);
  final box = Rect.fromLTWH(
    whole.left,
    whole.top,
    whole.width < 80 ? whole.width : 80,
    whole.height,
  );
  final seen = box
      .intersect(tester.getRect(find.byKey(_surface)))
      .intersect(screen);
  if (seen.width <= 0 || seen.height <= 0) return 0;
  return seen.width * seen.height / (box.width * box.height);
}

void main() {
  for (final square in [false, true]) {
    testWidgets('a phone player opens and closes with its title and play '
        'button in view (square cover: $square)', (tester) async {
      tester.view.physicalSize = const Size(1080, 2424);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final routes = _Routes();
      await tester.pumpWidget(_app(routes, square: square));
      await tester.pump(const Duration(milliseconds: 500));
      final screen = Offset.zero & tester.view.physicalSize / 3;

      final page = find.byType(NowPlayingScreen);
      final pageTitle = find.descendant(of: page, matching: find.text(_title));
      final copyTitle = find.descendant(
        of: find.byKey(_copy),
        matching: find.text(_title),
      );
      final pagePlay = find.descendant(
        of: find.byType(ExpressivePlaybackTransport),
        matching: find.byType(Tooltip),
      );
      final copyPlay = find.descendant(
        of: find.byKey(_copy),
        matching: find.byType(AppIconButton),
      );
      // Builds after an element's first one.
      final built = Expando<bool>();
      final builds = <Type, int>{};
      var anyBuilds = 0;
      debugOnRebuildDirtyWidget = (element, _) {
        if (built[element] == null) {
          built[element] = true;
          return;
        }
        anyBuilds++;
        final type = element.widget.runtimeType;
        if (type == NowPlayingScreen || type == MaterialPlayerLayout) {
          builds[type] = (builds[type] ?? 0) + 1;
        }
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);

      final mini = tester.getRect(find.byType(MiniPlayer));
      await tester.tapAt(Offset(mini.left + 120, mini.center.dy));
      await tester.pump();
      final route = routes.last! as NowPlayingRoute;

      final seen = <double>[];
      Future<void> follow() async {
        for (var frame = 0; frame < 40; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          final open = route.morphFrame?.open;
          if (open == null || page.evaluate().isEmpty) break;
          seen.add(open);
          final title = _oneTitle(tester, copyTitle, pageTitle, open);
          expect(
            _inside(tester, title, screen),
            greaterThan(0.6),
            reason: 'title at $open',
          );
          if (open < 0.06) {
            expect(_shown(tester, copyPlay), greaterThan(0.5));
            expect(_inside(tester, copyPlay.first, screen), greaterThan(0.9));
          }
          // The controls are in by a third of the way.
          if (open > 0.33) {
            final play = pagePlay.at(1);
            expect(_shown(tester, play), greaterThan(0.9), reason: '$open');
            expect(
              _inside(tester, play, screen),
              greaterThan(0.9),
              reason: 'play button at $open',
            );
          }
        }
      }

      await follow();
      expect(seen.any((open) => open > 0.15 && open < 0.5), isTrue);
      expect(seen.any((open) => open > 0.5 && open < 0.95), isTrue);
      await tester.pumpAndSettle();
      expect(route.morphFrame, isNull);
      // The count sees the route's own frames.
      expect(anyBuilds, greaterThan(seen.length));
      // The page paints each frame of the motion; it is not built again for
      // each one.
      expect(builds[NowPlayingScreen] ?? 0, lessThanOrEqualTo(2));
      expect(builds[MaterialPlayerLayout] ?? 0, lessThanOrEqualTo(2));

      builds.clear();
      seen.clear();
      route.navigator!.pop();
      await tester.pump();
      await follow();
      expect(seen.any((open) => open > 0.15 && open < 0.5), isTrue);
      expect(seen.last, lessThan(0.1));
      expect(builds[NowPlayingScreen] ?? 0, lessThanOrEqualTo(2));
      expect(builds[MaterialPlayerLayout] ?? 0, lessThanOrEqualTo(2));
      await tester.pumpAndSettle();
      debugOnRebuildDirtyWidget = null;
    });
  }

  testWidgets('a phone player dragged up out of the mini player shows its '
      'parts under the finger and carries on from them', (tester) async {
    tester.view.physicalSize = const Size(1080, 2424);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final routes = _Routes();
    await tester.pumpWidget(_app(routes, square: false));
    await tester.pump(const Duration(milliseconds: 500));
    final screen = Offset.zero & tester.view.physicalSize / 3;
    final mini = tester.getRect(find.byType(FloatingChromeSurface).first);

    final page = find.byType(NowPlayingScreen);
    final pageTitle = find.descendant(of: page, matching: find.text(_title));
    final copyTitle = find.descendant(
      of: find.byKey(_copy),
      matching: find.text(_title),
    );
    final pagePlay = find.descendant(
      of: find.byType(ExpressivePlaybackTransport),
      matching: find.byType(Tooltip),
    );
    final built = Expando<bool>();
    final builds = <Type, int>{};
    debugOnRebuildDirtyWidget = (element, _) {
      if (built[element] == null) {
        built[element] = true;
        return;
      }
      final type = element.widget.runtimeType;
      if (type == NowPlayingScreen || type == MaterialPlayerLayout) {
        builds[type] = (builds[type] ?? 0) + 1;
      }
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);

    final gesture = await tester.startGesture(
      Offset(mini.left + 120, mini.center.dy),
    );
    final copyPlay = find.descendant(
      of: find.byKey(_copy),
      matching: find.byType(AppIconButton),
    );
    State? held;
    var last = Rect.zero;
    var copyPlayShows = 1.0;
    final seen = <double>[];
    for (var step = 0; step < 24; step++) {
      await gesture.moveBy(const Offset(0, -16));
      await tester.pump(const Duration(milliseconds: 16));
      if (page.evaluate().isEmpty) continue;
      held ??= tester.state(page);
      last = tester.getRect(find.byKey(_surface));
      final open = (mini.top - last.top) / mini.top;
      seen.add(open);
      final title = _oneTitle(tester, copyTitle, pageTitle, open);
      expect(
        _inside(tester, title, screen),
        greaterThan(0.6),
        reason: 'title at $open',
      );
      // The copy's buttons fade out under the finger.
      if (copyPlay.evaluate().isNotEmpty) {
        final shows = _shown(tester, copyPlay);
        expect(shows, lessThanOrEqualTo(copyPlayShows + 0.001));
        copyPlayShows = shows;
        if (open > 0.12) expect(shows, lessThan(0.5), reason: '$open');
      }
      if (open > 0.33) {
        final play = pagePlay.at(1);
        expect(_shown(tester, play), greaterThan(0.9), reason: '$open');
        expect(_inside(tester, play, screen), greaterThan(0.9));
      }
    }
    expect(seen.any((open) => open > 0.4), isTrue);

    await gesture.up();
    await tester.pump();
    final route = routes.last! as NowPlayingRoute;
    var previous = last;
    var lastOpen = 0.0;
    var frames = 0;
    while (frames++ < 60) {
      await tester.pump(const Duration(milliseconds: 16));
      final open = route.morphFrame?.open;
      if (open == null) break;
      // Nothing on the page is built again while it moves.
      expect(builds, isEmpty, reason: 'at $open');
      final surface = tester.getRect(find.byKey(_surface));
      // It goes on from where the finger left it, upward only.
      expect(surface.top, lessThanOrEqualTo(previous.top + 0.5));
      expect(previous.top - surface.top, lessThan(80));
      expect(_shown(tester, pageTitle), greaterThan(0.9));
      expect(page, findsOneWidget);
      previous = surface;
      lastOpen = open;
    }
    expect(frames, lessThan(60));
    // The route takes the page over only once it is open and still.
    expect(lastOpen, 1);
    await tester.pumpAndSettle();
    expect(route.isCurrent, isTrue);
    // The page the finger grew is the one the player keeps, built once more
    // as it moves into the route, at rest.
    expect(tester.state(page), same(held));
    expect(tester.getRect(find.byKey(_surface)), screen);
    expect(builds[NowPlayingScreen] ?? 0, lessThanOrEqualTo(1));
    expect(builds[MaterialPlayerLayout] ?? 0, lessThanOrEqualTo(1));
    expect(tester.takeException(), isNull);
  });

  for (final interrupt in ['back', 'drag down']) {
    testWidgets('a phone player let go after a drag up takes its page back '
        'when $interrupt cuts the opening short', (tester) async {
      tester.view.physicalSize = const Size(1080, 2424);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final routes = _Routes();
      await tester.pumpWidget(_app(routes, square: true));
      await tester.pump(const Duration(milliseconds: 500));
      final mini = tester.getRect(find.byType(FloatingChromeSurface).first);
      final page = find.byType(NowPlayingScreen);

      final gesture = await tester.startGesture(
        Offset(mini.left + 120, mini.center.dy),
      );
      for (var step = 0; step < 12; step++) {
        await gesture.moveBy(const Offset(0, -20));
        await tester.pump(const Duration(milliseconds: 16));
      }
      final held = tester.state(page);
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 48));
      final route = routes.last! as NowPlayingRoute;
      expect(route.morphFrame!.open, lessThan(1));
      if (interrupt == 'back') {
        route.navigator!.pop();
      } else {
        final down = await tester.startGesture(const Offset(180, 300));
        for (var step = 0; step < 8; step++) {
          await down.moveBy(const Offset(0, 60));
          await tester.pump(const Duration(milliseconds: 16));
        }
        // The route holds the page the finger grew.
        expect(tester.state(page), same(held));
        await down.up();
      }
      await tester.pumpAndSettle();
      expect(route.isActive, isFalse);
      expect(page, findsNothing);
      expect(find.text(_title), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a short drag up on a phone settles back into the mini player, '
      'and one caught while it settles goes on from where it is', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2424);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final routes = _Routes();
    await tester.pumpWidget(_app(routes, square: true));
    await tester.pump(const Duration(milliseconds: 500));
    final mini = tester.getRect(find.byType(FloatingChromeSurface).first);
    final bar = Offset(mini.left + 120, mini.center.dy);
    final page = find.byType(NowPlayingScreen);

    final first = await tester.startGesture(bar);
    await first.moveBy(const Offset(0, -20));
    await tester.pump();
    await first.moveBy(const Offset(0, -20));
    await tester.pump();
    expect(page, findsOneWidget);
    final held = tester.state(page);
    await first.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final caught = tester.getRect(find.byKey(_surface)).top;

    final second = await tester.startGesture(bar);
    await second.moveBy(const Offset(0, -25));
    await tester.pump();
    expect(tester.getRect(find.byKey(_surface)).top, lessThan(caught));
    // The same page, still growing out of the bar.
    expect(tester.state(page), same(held));
    await second.moveBy(const Offset(0, 120));
    await tester.pump();
    await second.up();
    await tester.pumpAndSettle();
    expect(page, findsNothing);
    expect(routes.last, isNot(isA<NowPlayingRoute>()));
    expect(NowPlayingRoute.moving.value, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a phone player let go after a drag down shrinks with its '
      'title in view', (tester) async {
    tester.view.physicalSize = const Size(1080, 2424);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final routes = _Routes();
    await tester.pumpWidget(_app(routes, square: false));
    await tester.pump(const Duration(milliseconds: 500));
    final screen = Offset.zero & tester.view.physicalSize / 3;
    final mini = tester.getRect(find.byType(MiniPlayer));
    await tester.tapAt(Offset(mini.left + 120, mini.center.dy));
    await tester.pumpAndSettle();
    final route = routes.last! as NowPlayingRoute;

    final gesture = await tester.startGesture(const Offset(180, 300));
    for (var step = 0; step < 8; step++) {
      await gesture.moveBy(const Offset(0, 60));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump();

    final page = find.byType(NowPlayingScreen);
    final pageTitle = find.descendant(of: page, matching: find.text(_title));
    final copyTitle = find.descendant(
      of: find.byKey(_copy),
      matching: find.text(_title),
    );
    final seen = <double>[];
    for (var frame = 0; frame < 40; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final open = route.morphFrame?.open;
      if (open == null || page.evaluate().isEmpty) break;
      seen.add(open);
      final title = _oneTitle(tester, copyTitle, pageTitle, open);
      // It starts where the finger left the page, below the screen's edge.
      final surface = tester.getRect(find.byKey(_surface));
      expect(
        _inside(
          tester,
          title,
          surface.bottom <= screen.bottom ? screen : surface,
        ),
        greaterThan(0.6),
        reason: 'title at $open',
      );
    }
    expect(seen.first, greaterThan(0.5));
    expect(seen.last, lessThan(0.1));
    await tester.pumpAndSettle();
    expect(routes.last, route);
    expect(route.isActive, isFalse);
  });

  testWidgets('a song changed while the player opens steps its title inside '
      'the growing player', (tester) async {
    tester.view.physicalSize = const Size(1080, 2424);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    const next = MediaItem(
      id: 'next',
      title: 'The Next Song Along',
      artist: 'Artist Name',
      duration: Duration(minutes: 3),
    );
    final songs = StreamController<MediaItem?>();
    addTearDown(songs.close);
    songs.add(_song);
    final routes = _Routes();
    await tester.pumpWidget(
      _app(
        routes,
        square: false,
        songs: songs.stream,
        queue: const [_song, next],
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    final screen = Offset.zero & tester.view.physicalSize / 3;
    final mini = tester.getRect(find.byType(MiniPlayer));
    await tester.tapAt(Offset(mini.left + 120, mini.center.dy));
    await tester.pump();
    final route = routes.last! as NowPlayingRoute;
    for (var frame = 0; frame < 3; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    songs.add(next);
    await tester.pump();

    final title = find.descendant(
      of: find.byType(NowPlayingScreen),
      matching: find.text(next.title),
    );
    final seen = <double>[];
    for (var frame = 0; frame < 40; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final open = route.morphFrame?.open;
      if (open == null) break;
      seen.add(open);
      // Past the mini player's copy, the new title is on the page.
      if (open > 0.2) {
        expect(
          _inside(tester, title, screen),
          greaterThan(0.6),
          reason: 'title at $open',
        );
      }
    }
    expect(seen.any((open) => open > 0.2 && open < 0.9), isTrue);
    await tester.pumpAndSettle();
    expect(tester.getRect(title).top, lessThan(screen.height * 0.8));
    expect(tester.takeException(), isNull);
  });
}
