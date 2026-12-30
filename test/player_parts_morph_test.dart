import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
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
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart';
import 'package:mornye/widgets/expressive_playback_transport.dart';
import 'package:mornye/widgets/material_player_layout.dart';
import 'package:mornye/widgets/mini_player.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_underlay.dart';

import 'support/fixed_settings.dart';
import 'support/painted_objects.dart';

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
  bool underlay = false,
  bool reduceMotion = false,
  double? interfaceScale,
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
    // The Interface size setting scales what is under the app's own query.
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: switch (interfaceScale) {
        final scale? => AdaptiveUiScaler(userScale: scale, child: child!),
        null => child!,
      },
    ),
    home: Builder(
      builder: (context) {
        final chrome = Align(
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
        );
        if (!underlay) return Scaffold(body: chrome);
        return PlayerUnderlay(
          enabled: false,
          motionFilterQuality: FilterQuality.low,
          child: Scaffold(body: Stack(children: [const _Page(), chrome])),
        );
      },
    ),
  ),
);

const _pageKey = ValueKey('page-behind');
var _pageBuilds = 0;

/// The page behind the player, which counts its builds.
class _Page extends StatelessWidget {
  const _Page();

  @override
  Widget build(BuildContext context) {
    _pageBuilds++;
    return ListView(
      key: _pageKey,
      children: [for (var i = 0; i < 12; i++) ListTile(title: Text('Row $i'))],
    );
  }
}

/// How far the page behind has shrunk: its drawn width over the screen's.
/// Under a player at rest the page is offstage, but keeps its place.
double _pageScale(WidgetTester tester) {
  final box = tester.renderObject<RenderBox>(
    find.byKey(_pageKey, skipOffstage: false),
  );
  final rect = MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );
  return rect.width / box.size.width;
}

/// The boxed transport buttons under [scope]: previous, play and next on the
/// page, play and next on the mini player and its copy.
Finder _transportButtons(Finder scope) => find.descendant(
  of: find.descendant(
    of: scope,
    matching: find.byType(ExpressivePlaybackTransport),
  ),
  matching: find.byType(Tooltip),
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

/// Waits for the mini player the first song brings in to be in place.
Future<void> _arrive(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
}

/// The width of the player's cover as drawn.
double _coverWidth(WidgetTester tester) => _drawnCover(tester).width;

/// Whether the page draws its own cover yet, not the mini player's copy.
bool _coverShows(WidgetTester tester) => tester.allRenderObjects
    .whereType<RenderPlayerMorphPart>()
    .any((part) => part.role == PlayerMorphRole.cover && part.shown > 0);

/// The player's cover as drawn, in the window's pixels.
Rect _drawnCover(WidgetTester tester) {
  // A cover across the page is drawn by the backdrop, behind an empty slot.
  final cover = tester.allRenderObjects
      .whereType<RenderPlayerMorphPart>()
      .where((part) => part.role == PlayerMorphRole.cover && part.shown > 0)
      .reduce((a, b) => a.size.width >= b.size.width ? a : b);
  final child = cover.child!;
  return MatrixUtils.transformRect(
    child.getTransformTo(null),
    Offset.zero & child.size,
  );
}

/// The top of each part of the open player, and of its surface, as drawn.
Map<String, double> _partTops(WidgetTester tester) {
  final page = find.byType(NowPlayingScreen);
  final title = find.descendant(of: page, matching: find.text(_title));
  return {
    'cover': _drawnCover(tester).top,
    'title': tester.getRect(title).top,
    'play': tester.getRect(_transportButtons(page).at(1)).top,
    'surface': tester.getRect(find.byKey(_surface)).top,
  };
}

/// The rows of controls that show, but are cut by a clip of their own inside
/// the surface.
List<Rect> _cutControls(WidgetTester tester) {
  final surface = tester.renderObject(find.byKey(_surface));
  Rect drawn(RenderBox box) => MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );
  return [
    for (final part
        in tester.allRenderObjects.whereType<RenderPlayerMorphPart>())
      if (part.role == PlayerMorphRole.band && part.shown > 0)
        for (
          RenderObject? node = part.parent;
          node != null && node != surface;
          node = node.parent
        )
          if (node is RenderClipRect &&
              node.clipBehavior != Clip.none &&
              drawn(node).inflate(0.5).intersect(drawn(part.child!)) !=
                  drawn(part.child!))
            drawn(part.child!),
  ];
}

/// Opens the player from the mini player by a tap, or by a drag let go a
/// third of the way up.
Future<void> _openPlayer(WidgetTester tester, {required bool dragged}) async {
  final mini = tester.getRect(find.byType(FloatingChromeSurface).first);
  final from = Offset(mini.left + 120, mini.center.dy);
  if (!dragged) return tester.tapAt(from);
  final gesture = await tester.startGesture(from);
  for (var step = 0; step < 12; step++) {
    await gesture.moveBy(const Offset(0, -20));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await gesture.up();
}

/// Where the first line of [finder]'s text starts and sits, as drawn.
Offset _firstBaseline(WidgetTester tester, Finder finder) {
  final text = tester.renderObject<RenderParagraph>(finder.first);
  final painter = TextPainter(
    text: text.text,
    textDirection: text.textDirection,
    textScaler: text.textScaler,
    maxLines: 1,
    strutStyle: text.strutStyle,
    textHeightBehavior: text.textHeightBehavior,
    locale: text.locale,
  )..layout();
  final baseline = painter.computeDistanceToActualBaseline(
    TextBaseline.alphabetic,
  );
  painter.dispose();
  return MatrixUtils.transformPoint(
    text.getTransformTo(null),
    Offset(0, baseline),
  );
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
  testWidgets('a portrait player moves its square cover and buttons without '
      'repainting them', (tester) async {
    tester.view.physicalSize = const Size(1080, 2424);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final routes = _Routes();
    await tester.pumpWidget(_app(routes, square: true));
    await _arrive(tester);
    final mini = tester.getRect(find.byType(MiniPlayer));
    await tester.tapAt(Offset(mini.left + 120, mini.center.dy));

    Future<void> follow({required int leadFrames}) async {
      await tester.pump();
      for (var i = 0; i < leadFrames; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final cover = tester.renderObject(
        find.descendant(
          of: find.byType(MaterialPlayerLayout),
          matching: find.byType(PlayerArtwork),
        ),
      );
      final still = {
        cover,
        for (final button
            in find
                .descendant(
                  of: find.byType(NowPlayingScreen),
                  matching: find.byType(IconButton),
                )
                .evaluate())
          button.renderObject,
      };
      expect(still.length, greaterThan(5));
      final width = _coverWidth(tester);
      final painted = await paintedObjects(() async {
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
      });
      expect(_coverWidth(tester), isNot(width));
      expect(painted, isNotEmpty);
      expect(painted, isNot(contains(cover)));
      // A button may appear in these frames, but is then only moved.
      final once = painted.where(still.contains).toList();
      expect(once, hasLength(once.toSet().length));
      await tester.pumpAndSettle();
    }

    // After the handover on opening, before it on the faster return.
    await follow(leadFrames: 5);
    routes.last!.navigator!.pop();
    await follow(leadFrames: 2);
  });

  for (final square in [false, true]) {
    testWidgets('a phone player opens and closes with its title and play '
        'button in view (square cover: $square)', (tester) async {
      tester.view.physicalSize = const Size(1080, 2424);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final routes = _Routes();
      await tester.pumpWidget(_app(routes, square: square));
      await _arrive(tester);
      final screen = Offset.zero & tester.view.physicalSize / 3;

      final page = find.byType(NowPlayingScreen);
      final pageTitle = find.descendant(of: page, matching: find.text(_title));
      final copyTitle = find.descendant(
        of: find.byKey(_copy),
        matching: find.text(_title),
      );
      final pagePlay = _transportButtons(page);
      final copyPlay = _transportButtons(find.byKey(_copy));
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
      // The cover's width as drawn, by how far open.
      final widths = <(double, double)>[];
      // Closing, a row of controls fades before the edge reaches it.
      var closing = false;
      Future<void> follow() async {
        for (var frame = 0; frame < 40; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          final morph = route.morphFrame;
          if (morph == null || page.evaluate().isEmpty) break;
          final open = morph.open;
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
          final play = pagePlay.at(1);
          if (morph.handedOver) {
            // The controls follow just under the title as it is drawn.
            expect(
              tester.getRect(play).top,
              greaterThan(tester.getRect(pageTitle).bottom),
              reason: '$open',
            );
            if (morph.grown > 0 && morph.grown < 0.98) {
              widths.add((open, _coverWidth(tester)));
            }
          }
          if (open > 0.62) {
            if (!closing) {
              expect(_shown(tester, play), greaterThan(0.9), reason: '$open');
            }
            expect(
              _inside(tester, play, screen),
              greaterThan(0.9),
              reason: 'play button at $open',
            );
          }
        }
      }

      /// The cover grows in step with the surface, all the way.
      void evenly() {
        expect(widths.length, greaterThan(4));
        final (firstOpen, firstWidth) = widths.first;
        final (lastOpen, lastWidth) = widths.last;
        final rate = (lastWidth - firstWidth) / (lastOpen - firstOpen);
        expect(rate, greaterThan(200));
        for (final (open, width) in widths) {
          expect(
            width,
            moreOrLessEquals(
              firstWidth + rate * (open - firstOpen),
              epsilon: 1.5,
            ),
            reason: 'cover at $open',
          );
        }
        widths.clear();
      }

      await follow();
      evenly();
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
      closing = true;
      route.navigator!.pop();
      await tester.pump();
      await follow();
      evenly();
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
    await _arrive(tester);
    final screen = Offset.zero & tester.view.physicalSize / 3;
    final mini = tester.getRect(find.byType(FloatingChromeSurface).first);

    final page = find.byType(NowPlayingScreen);
    final pageTitle = find.descendant(of: page, matching: find.text(_title));
    final copyTitle = find.descendant(
      of: find.byKey(_copy),
      matching: find.text(_title),
    );
    final pagePlay = _transportButtons(page);
    final built = Expando<bool>();
    final builds = <Type, int>{};
    final copyParts = <Element>{};
    final copyRebuilds = <Type, int>{};
    debugOnRebuildDirtyWidget = (element, _) {
      if (copyParts.contains(element)) {
        final type = element.widget.runtimeType;
        copyRebuilds[type] = (copyRebuilds[type] ?? 0) + 1;
      }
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
    final copyPlay = _transportButtons(find.byKey(_copy));
    State? held;
    var last = Rect.zero;
    var copyPlayShows = 1.0;
    var copyPlaySeen = false;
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
        if (!copyPlaySeen) {
          for (final type in [PlayerArtwork, ExpressivePlaybackTransport]) {
            final part = find.descendant(
              of: find.byKey(_copy),
              matching: find.byType(type),
            );
            copyParts.add(tester.element(part));
          }
        }
        copyPlaySeen = true;
        final shows = _shown(tester, copyPlay);
        expect(shows, lessThanOrEqualTo(copyPlayShows + 0.001));
        copyPlayShows = shows;
        if (open > 0.12) expect(shows, lessThan(0.5), reason: '$open');
      }
      // The controls follow just under the title as it is drawn.
      if (open > playerMorphHandOver) {
        expect(
          tester.getRect(pagePlay.at(1)).top,
          greaterThan(tester.getRect(pageTitle).bottom),
          reason: '$open',
        );
      }
    }
    expect(seen.any((open) => open > 0.4), isTrue);
    expect(copyPlaySeen, isTrue);
    // Only the opacity changes while the copy rides the surface.
    expect(copyRebuilds, isEmpty);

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
      // It goes on from where the finger left it, upward until its spring
      // has passed the top edge.
      if (previous.top > 0) {
        expect(surface.top, lessThanOrEqualTo(previous.top + 0.5));
      }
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

  for (final title in ['Short Title', _title]) {
    testWidgets('"$title" and its artist stay whole as the player opens and '
        'closes', (tester) async {
      tester.view.physicalSize = const Size(1080, 2424);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final routes = _Routes();
      await tester.pumpWidget(
        _app(
          routes,
          square: true,
          songs: Stream.value(_song.copyWith(title: title)),
        ),
      );
      await _arrive(tester);
      final mini = tester.getRect(find.byType(FloatingChromeSurface).first);
      final page = find.byType(NowPlayingScreen);
      Finder on(Finder scope, String text) =>
          find.descendant(of: scope, matching: find.text(text));

      /// The line of [text] that shows: its place, size and style, as drawn.
      ({Offset at, double size, TextStyle style})? line(String text) {
        for (final scope in [page, find.byKey(_copy)]) {
          final finder = on(scope, text);
          if (finder.evaluate().isEmpty) continue;
          // Next to the cut the card's fill still tints the page a little.
          if (_shown(tester, finder) < 0.9) continue;
          final box = tester.renderObject<RenderParagraph>(finder.first);
          var style = box.text.style!;
          if (style.fontSize == null) {
            style = ((box.text as TextSpan).children!.first as TextSpan).style!;
          }
          return (
            at: _firstBaseline(tester, finder),
            size: box.getTransformTo(null).entry(0, 0) * style.fontSize!,
            style: style,
          );
        }
        return null;
      }

      var cuts = 0;
      bool? pageShows;
      ({Offset at, double size, TextStyle style})? before;
      void check(double open) {
        final artist = line('Artist Name');
        expect(artist, isNotNull, reason: 'artist at $open');
        final shows = _shown(tester, on(page, title)) > 0;
        if (pageShows != null && shows != pageShows) {
          cuts++;
          // The finger moves a pixel a frame around the cut.
          expect((artist!.at - before!.at).distance, lessThan(2.5));
          expect(artist.size, closeTo(before!.size, 0.4));
        }
        // A second line only shows clear of the artist.
        final lines = tester
            .renderObjectList<RenderPlayerMorphPart>(
              find.descendant(of: page, matching: find.byType(PlayerMorphPart)),
            )
            .where((part) => part.role == PlayerMorphRole.titleLines)
            .single;
        if (shows && lines.rest > 0) {
          final foot = tester.getRect(on(page, title)).bottom;
          expect(artist!.at.dy - artist.size * 0.75, greaterThan(foot - 6));
        }
        pageShows = shows;
        before = artist;
      }

      final gesture = await tester.startGesture(
        Offset(mini.left + 120, mini.center.dy),
      );
      Future<void> drag(double step, bool Function(double open) until) async {
        for (var i = 0; i < 900; i++) {
          final near = (NowPlayingRoute.growth.value - 0.18).abs() < 0.05;
          await gesture.moveBy(Offset(0, near ? step.sign : step));
          await tester.pump(const Duration(milliseconds: 16));
          if (page.evaluate().isEmpty) continue;
          final open = NowPlayingRoute.growth.value;
          check(open);
          if (until(open)) return;
        }
        fail('never got there');
      }

      await drag(-8, (open) => open > 0.7);
      await drag(8, (open) => open < 0.1);
      expect(cuts, 2);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a finger resting on the card has the player built before it '
      'opens, and leaves nothing behind when it slides away', (tester) async {
    tester.view.physicalSize = const Size(1080, 2424);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final routes = _Routes();
    await tester.pumpWidget(_app(routes, square: true));
    await _arrive(tester);
    final mini = tester.getRect(find.byType(FloatingChromeSurface).first);
    final at = Offset(mini.left + 120, mini.center.dy);
    final page = find.byType(NowPlayingScreen);
    final ahead = find.byType(NowPlayingScreen, skipOffstage: false);

    var finger = await tester.startGesture(at);
    await tester.pump();
    expect(page, findsNothing);
    expect(ahead, findsOneWidget);
    expect(NowPlayingRoute.moving.value, isFalse);
    await finger.moveBy(const Offset(-60, 0));
    await tester.pump();
    expect(ahead, findsNothing);
    await finger.up();
    await tester.pumpAndSettle();

    finger = await tester.startGesture(at);
    await tester.pump();
    final built = tester.state(ahead);
    var builds = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is MaterialPlayerLayout) builds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    await finger.up();
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    debugOnRebuildDirtyWidget = null;
    expect((routes.last! as NowPlayingRoute).morphFrame, isNotNull);
    expect(tester.state(page), same(built));
    expect(builds, 0);
    await tester.pumpAndSettle();
    expect(tester.state(page), same(built));
  });

  for (final interrupt in ['back', 'drag down']) {
    testWidgets('a phone player let go after a drag up takes its page back '
        'when $interrupt cuts the opening short', (tester) async {
      tester.view.physicalSize = const Size(1080, 2424);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final routes = _Routes();
      await tester.pumpWidget(_app(routes, square: true, underlay: true));
      await _arrive(tester);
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
      expect(route.morphFrame!.from.card.top, closeTo(mini.top, 0.5));
      if (interrupt == 'back') {
        route.navigator!.pop();
        await tester.pump();
        expect(route.morphFrame!.from.card.top, closeTo(mini.top, 0.5));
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

  for (final square in [false, true]) {
    for (final dragged in [false, true]) {
      testWidgets('a phone player opened by ${dragged ? 'a drag' : 'a tap'} '
          'carries its parts past their places and back '
          '(square cover: $square)', (tester) async {
        tester.view.physicalSize = const Size(1080, 2424);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(_app(_Routes(), square: square));
        await _arrive(tester);
        final screen = Offset.zero & tester.view.physicalSize / 3;
        await _openPlayer(tester, dragged: dragged);

        final page = find.byType(NowPlayingScreen);
        final highest = <String, double>{};
        for (var frame = 0; frame < 60; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          if (page.evaluate().isEmpty || !_coverShows(tester)) continue;
          _partTops(tester).forEach((part, top) {
            highest[part] = math.min(highest[part] ?? double.infinity, top);
          });
          expect(_cutControls(tester), isEmpty, reason: 'frame $frame');
          // What is behind the parts stays, so no gap opens under them.
          expect(tester.getRect(page), screen);
          final surface = tester.getRect(find.byKey(_surface));
          if (surface.top < 0) {
            expect(surface.bottom, greaterThanOrEqualTo(screen.bottom));
          }
        }
        await tester.pumpAndSettle();
        expect(tester.getRect(find.byKey(_surface)), screen);
        _partTops(tester).forEach((part, rest) {
          final passed = rest - highest[part]!;
          expect(passed, greaterThan(5), reason: part);
          expect(passed, lessThan(24), reason: part);
        });
      });
    }
  }

  for (final dragged in [false, true]) {
    testWidgets('Back while a phone player opened by '
        '${dragged ? 'a drag' : 'a tap'} is past its place shrinks it from '
        'there', (tester) async {
      tester.view.physicalSize = const Size(1080, 2424);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final routes = _Routes();
      await tester.pumpWidget(_app(routes, square: true));
      await _arrive(tester);
      await _openPlayer(tester, dragged: dragged);

      final surface = find.byKey(_surface);
      var frames = 0;
      do {
        await tester.pump(const Duration(milliseconds: 16));
        expect(frames++, lessThan(60));
      } while (surface.evaluate().isEmpty || tester.getRect(surface).top > -5);
      final lifted = _partTops(tester);
      final route = routes.last! as NowPlayingRoute;
      route.navigator!.pop();
      await tester.pump();
      _partTops(tester).forEach((part, top) {
        expect(top, closeTo(lifted[part]!, 1), reason: part);
      });
      await tester.pumpAndSettle();
      expect(route.isActive, isFalse);
      expect(find.byType(NowPlayingScreen), findsNothing);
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
    await _arrive(tester);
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

  testWidgets('the title turns smoothly around the cover on a slow drag', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2424);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final routes = _Routes();
    await tester.pumpWidget(_app(routes, square: false));
    await _arrive(tester);
    final mini = tester.getRect(find.byType(MiniPlayer));
    await tester.tapAt(Offset(mini.left + 120, mini.center.dy));
    await tester.pumpAndSettle();
    final route = routes.last! as NowPlayingRoute;
    final title = find.descendant(
      of: find.byType(NowPlayingScreen),
      matching: find.text(_title),
    );
    final gesture = await tester.startGesture(const Offset(180, 180));
    const step = Duration(microseconds: 8333);
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump(step);

    // Move by one physical pixel at a time through both bends in the path.
    for (final start in [.18, .085]) {
      final frame = route.morphFrame!;
      final open = playerMorphHandOver + start * (1 - playerMorphHandOver);
      await gesture.moveBy(
        Offset(0, (frame.open - open) * frame.from.card.top),
      );
      await tester.pump(step);
      final first = _firstBaseline(tester, title);
      var before = first;
      final steps = <Offset>[];
      for (var i = 0; i < 36; i++) {
        await gesture.moveBy(const Offset(0, 1 / 3));
        await tester.pump(step);
        final at = _firstBaseline(tester, title);
        steps.add(at - before);
        before = at;
      }
      expect((before - first).distance, greaterThan(5));
      for (var i = 1; i < steps.length; i++) {
        expect((steps[i] - steps[i - 1]).distance, lessThan(.05));
      }
      await gesture.moveBy(const Offset(0, -12));
      await tester.pump(step);
      expect(
        _firstBaseline(tester, title),
        offsetMoreOrLessEquals(first, epsilon: .01),
      );
    }
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(route.isCurrent, isTrue);
  });

  testWidgets('a phone player dragged down shrinks part by part under the '
      'finger, as it grew, and carries on from where it is let go', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2424);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final routes = _Routes();
    await tester.pumpWidget(_app(routes, square: false, underlay: true));
    await _arrive(tester);
    final screen = Offset.zero & tester.view.physicalSize / 3;
    final mini = tester.getRect(find.byType(MiniPlayer));
    await tester.tapAt(Offset(mini.left + 120, mini.center.dy));
    await tester.pumpAndSettle();
    final route = routes.last! as NowPlayingRoute;
    final page = find.byType(NowPlayingScreen);
    final held = tester.state(page);
    final pageTitle = find.descendant(of: page, matching: find.text(_title));
    final copyTitle = find.descendant(
      of: find.byKey(_copy),
      matching: find.text(_title),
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

    /// The surface where the opening draws it at [frame]'s progress.
    void sameAsOpening(PlayerMorphFrame frame) {
      final drawn = tester.getRect(find.byKey(_surface));
      final opening = Rect.lerp(frame.from.card, screen, frame.open)!;
      for (final (a, b) in [
        (drawn.left, opening.left),
        (drawn.top, opening.top),
        (drawn.right, opening.right),
        (drawn.bottom, opening.bottom),
      ]) {
        expect(a, moreOrLessEquals(b, epsilon: 0.5), reason: '${frame.open}');
      }
    }

    final gesture = await tester.startGesture(const Offset(180, 300));
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump(const Duration(milliseconds: 16));
    var last = route.morphFrame!;
    // The touch slop takes the first move; the edge then follows the finger.
    final start = tester.getRect(find.byKey(_surface)).top;
    expect(start, lessThan(30));
    for (var step = 0; step < 12; step++) {
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump(const Duration(milliseconds: 16));
      final frame = route.morphFrame!;
      expect(frame.open, lessThan(last.open));
      sameAsOpening(frame);
      expect(
        tester.getRect(find.byKey(_surface)).top,
        moreOrLessEquals(start + 30 * (step + 1), epsilon: 0.5),
      );
      final title = _oneTitle(tester, copyTitle, pageTitle, frame.open);
      expect(_inside(tester, title, screen), greaterThan(0.6));
      last = frame;
    }
    expect(last.open, inInclusiveRange(0.3, 0.6));
    // Nothing on the page is built again while the finger moves it.
    expect(builds, isEmpty);

    // Let go while still, it goes on from there to the mini player.
    await tester.pump(const Duration(milliseconds: 200));
    final cover = _drawnCover(tester);
    final title = _firstBaseline(tester, pageTitle);
    await gesture.up();
    await tester.pump();
    // The page underneath has receded. Handing the drag to the spring
    // must not move the cover or the title before the first tick.
    expect(_pageScale(tester), lessThan(1));
    expect(
      _firstBaseline(tester, pageTitle),
      offsetMoreOrLessEquals(title, epsilon: 0.5),
    );
    expect(
      _drawnCover(tester).topLeft,
      offsetMoreOrLessEquals(cover.topLeft, epsilon: 0.5),
    );
    expect(_drawnCover(tester).width, closeTo(cover.width, 0.5));
    var previous = last.open;
    final seen = <double>[];
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final morph = route.morphFrame;
      if (morph == null || page.evaluate().isEmpty) break;
      if (seen.isEmpty) {
        expect(morph.open, moreOrLessEquals(last.open, epsilon: 0.05));
      }
      expect(morph.open, lessThanOrEqualTo(previous + 0.001));
      sameAsOpening(morph);
      _oneTitle(tester, copyTitle, pageTitle, morph.open);
      seen.add(previous = morph.open);
    }
    expect(seen.length, greaterThan(5));
    expect(seen.last, lessThan(0.1));
    expect(builds[NowPlayingScreen] ?? 0, lessThanOrEqualTo(1));
    await tester.pumpAndSettle();
    expect(route.isActive, isFalse);
    expect(held.mounted, isFalse);
  });

  testWidgets('a phone player shrinking shows no control cut by its edge', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2424);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final routes = _Routes();
    await tester.pumpWidget(_app(routes, square: false));
    await _arrive(tester);
    final mini = tester.getRect(find.byType(MiniPlayer));
    await tester.tapAt(Offset(mini.left + 120, mini.center.dy));
    await tester.pumpAndSettle();
    final route = routes.last! as NowPlayingRoute;
    final bands = tester
        .renderObjectList<RenderPlayerMorphPart>(find.byType(PlayerMorphPart))
        .where((part) => part.role == PlayerMorphRole.band)
        .toList();
    expect(bands, isNotEmpty);

    /// Every row of controls still showing is whole above the edge.
    void noneCut() {
      final surface = find.byKey(_surface);
      if (surface.evaluate().isEmpty) return;
      final edge = tester.getRect(surface).bottom;
      for (final part in bands) {
        final row = part.child;
        if (row == null || !part.attached || part.shown < 0.02) continue;
        final foot = row.localToGlobal(Offset(0, row.size.height)).dy;
        expect(
          foot,
          lessThanOrEqualTo(edge + 0.5),
          reason:
              '${route.morphFrame?.closing} ${route.morphFrame?.open} '
              '${part.shown} ${row.size.height}',
        );
      }
    }

    final gesture = await tester.startGesture(const Offset(180, 300));
    var faded = false;
    for (var step = 0; step < 14; step++) {
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump(const Duration(milliseconds: 16));
      noneCut();
    }
    await gesture.up();
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (route.morphFrame == null) break;
      noneCut();
      faded |= bands.any((part) => part.shown == 0);
    }
    expect(faded, isTrue);
    await tester.pumpAndSettle();
  });

  for (final scale in [0.8, 1.0, 1.3]) {
    testWidgets('at interface size $scale a phone player stays under the '
        'finger and hands over on the mini player\'s own parts', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1236, 2745);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final routes = _Routes();
      await tester.pumpWidget(
        // A square cover is drawn whole, so its box is the one it lands in.
        _app(routes, square: true, interfaceScale: scale, underlay: true),
      );
      await _arrive(tester);
      final mini = tester.getRect(find.byType(FloatingChromeSurface).first);
      final page = find.byType(NowPlayingScreen);
      final pageTitle = find.descendant(of: page, matching: find.text(_title));
      final copyTitle = find.descendant(
        of: find.byKey(_copy),
        matching: find.text(_title),
      );
      final surface = find.byKey(_surface);
      final bar = find.byType(MiniPlayer);
      final barCover = tester.getRect(
        find.descendant(of: bar, matching: find.byType(PlayerArtwork)).first,
      );
      final barTitleText = find
          .descendant(of: bar, matching: find.text(_title))
          .first;
      final barTitle = tester.getTopLeft(barTitleText);
      final barBaseline = _firstBaseline(tester, barTitleText);

      /// How far the copy riding the surface's top corner has moved the bar's
      /// lines; the copy is gone once the page's own take over.
      Offset copyMoved() => tester.getTopLeft(surface) - mini.topLeft;

      /// At the cut the page's cover and title sit where the copy draws the
      /// bar's, in the window's pixels as the finger is.
      void onTheCopy(double open) {
        final cover = _drawnCover(tester);
        final mine = barCover.shift(copyMoved());
        expect(cover.center.dx, moreOrLessEquals(mine.center.dx, epsilon: 3));
        expect(cover.center.dy, moreOrLessEquals(mine.center.dy, epsilon: 3));
        expect(cover.width, moreOrLessEquals(mine.width, epsilon: 3));
        final title = _firstBaseline(tester, pageTitle);
        final theirs = barBaseline + copyMoved();
        expect(title.dx, moreOrLessEquals(theirs.dx, epsilon: 3));
        expect(title.dy, moreOrLessEquals(theirs.dy, epsilon: 3));
      }

      // Up out of the mini player: the surface's top stays under the finger.
      var finger = Offset(mini.left + 120, mini.center.dy);
      final up = await tester.startGesture(finger);
      (double, double)? held;
      var cut = false;
      for (var step = 0; step < 200; step++) {
        final open = NowPlayingRoute.growth.value;
        final dy = open < 0.15 || cut ? -12.0 : -1.0;
        await up.moveBy(Offset(0, dy));
        finger = finger.translate(0, dy);
        await tester.pump(const Duration(milliseconds: 16));
        if (surface.evaluate().isEmpty) continue;
        final top = tester.getRect(surface).top;
        held ??= (finger.dy, top);
        expect(
          top - held.$2,
          moreOrLessEquals(finger.dy - held.$1, epsilon: 1),
        );
        final now = NowPlayingRoute.growth.value;
        if (now < playerMorphHandOver - 0.02 &&
            copyTitle.evaluate().isNotEmpty) {
          final rides = barTitle + copyMoved();
          expect(tester.getTopLeft(copyTitle.first).dx, closeTo(rides.dx, 1));
          expect(tester.getTopLeft(copyTitle.first).dy, closeTo(rides.dy, 1));
        }
        if (!cut && now >= playerMorphHandOver) {
          cut = true;
          onTheCopy(now);
        }
        if (now > 0.5) break;
      }
      expect(cut, isTrue);
      await up.up();
      await tester.pumpAndSettle();
      final route = routes.last! as NowPlayingRoute;
      expect(route.isCurrent, isTrue);

      // A swipe down turned back and let go short springs open again, under
      // the finger both ways, its parts back where they rest.
      final rest = _drawnCover(tester);
      finger = const Offset(180, 300);
      final back = await tester.startGesture(finger);
      await back.moveBy(const Offset(0, 30));
      finger = finger.translate(0, 30);
      await tester.pump(const Duration(milliseconds: 16));
      final from = (finger.dy, tester.getRect(surface).top);
      for (final dy in [for (var i = 0; i < 8; i++) 12.0, -12.0, -12.0]) {
        await back.moveBy(Offset(0, dy));
        finger = finger.translate(0, dy);
        await tester.pump(const Duration(milliseconds: 16));
        expect(route.morphFrame!.open, lessThan(1));
        expect(
          tester.getRect(surface).top - from.$2,
          moreOrLessEquals(finger.dy - from.$1, epsilon: 1),
        );
      }
      await tester.pump(const Duration(milliseconds: 200));
      await back.up();
      await tester.pumpAndSettle();
      expect(route.isCurrent, isTrue);
      expect(route.morphFrame, isNull);
      final again = _drawnCover(tester);
      expect(again.topLeft, offsetMoreOrLessEquals(rest.topLeft, epsilon: 0.5));
      expect(again.width, moreOrLessEquals(rest.width, epsilon: 0.5));

      // Down again: the same under the finger, to the cut on the way back.
      finger = const Offset(180, 300);
      final down = await tester.startGesture(finger);
      await down.moveBy(const Offset(0, 30));
      finger = finger.translate(0, 30);
      await tester.pump(const Duration(milliseconds: 16));
      final start = (finger.dy, tester.getRect(surface).top);
      var last = route.morphFrame!;
      for (var step = 0; step < 400; step++) {
        final dy = last.open > 0.22 ? 12.0 : 1.0;
        await down.moveBy(Offset(0, dy));
        finger = finger.translate(0, dy);
        await tester.pump(const Duration(milliseconds: 16));
        final frame = route.morphFrame!;
        expect(
          tester.getRect(surface).top - start.$2,
          moreOrLessEquals(finger.dy - start.$1, epsilon: 1),
        );
        if (!frame.handedOver) {
          // The last frame the page drew its own parts was on the copy's.
          expect(last.handedOver, isTrue);
          break;
        }
        last = frame;
        if (frame.open < playerMorphHandOver + 0.004) onTheCopy(frame.open);
      }
      expect(route.morphFrame!.handedOver, isFalse);
      await down.up();
      await tester.pump();
      expect(route.morphFrame!.from.card.top * scale, closeTo(mini.top, 0.5));
      await tester.pumpAndSettle();
      expect(route.isActive, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a short drag down on a phone springs back open', (tester) async {
    tester.view.physicalSize = const Size(1080, 2424);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final routes = _Routes();
    await tester.pumpWidget(_app(routes, square: true));
    await _arrive(tester);
    final mini = tester.getRect(find.byType(MiniPlayer));
    await tester.tapAt(Offset(mini.left + 120, mini.center.dy));
    await tester.pumpAndSettle();
    final route = routes.last! as NowPlayingRoute;
    final held = tester.state(find.byType(NowPlayingScreen));

    // The drag moves the controls and fades the footer while their contents
    // stay still. Track those contents, excluding the advancing timeline.
    final transport = tester.renderObject(
      find.descendant(
        of: find.byType(NowPlayingScreen),
        matching: find.byType(ExpressivePlaybackTransport),
      ),
    );
    final lyrics = tester.renderObject(
      find.byKey(const ValueKey('material-lyrics-toggle')),
    );
    var paints = 0;
    final oldPaint = debugOnProfilePaint;
    debugOnProfilePaint = (object) {
      oldPaint?.call(object);
      if (object == transport || object == lyrics) paints++;
    };
    addTearDown(() => debugOnProfilePaint = oldPaint);

    final gesture = await tester.startGesture(const Offset(180, 300));
    for (var step = 0; step < 5; step++) {
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final open = route.morphFrame!.open;
    expect(open, inInclusiveRange(0.8, 0.98));
    await tester.pump(const Duration(milliseconds: 200));
    final bands = tester
        .renderObjectList<RenderPlayerMorphPart>(find.byType(PlayerMorphPart))
        .where((part) => part.role == PlayerMorphRole.band)
        .toList();
    final before = [for (final band in bands) band.shown];
    expect(before, contains(lessThan(1.0)));
    await gesture.up();
    await tester.pump();
    // At the same position, returning to open must not flash a control
    // that was already fading out under the finger.
    expect([for (final band in bands) band.shown], before);
    var previous = open;
    for (var frame = 0; frame < 60 && route.morphFrame != null; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final now = route.morphFrame?.open ?? 1;
      expect(now, greaterThanOrEqualTo(previous - 0.001));
      previous = now;
    }
    await tester.pumpAndSettle();
    expect(route.isCurrent, isTrue);
    expect(route.morphFrame, isNull);
    expect(tester.state(find.byType(NowPlayingScreen)), same(held));
    expect(transport.attached && lyrics.attached, isTrue);
    expect(paints, 0);
    expect(
      tester.getRect(find.byKey(_surface)),
      Offset.zero & tester.view.physicalSize / 3,
    );

    // Carried back past the top and let go there, it is open at rest.
    final again = await tester.startGesture(const Offset(180, 300));
    for (final dy in <double>[30, 30, -40, -40, -40]) {
      await again.moveBy(Offset(0, dy));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 200));
    await again.up();
    await tester.pumpAndSettle();
    expect(route.isCurrent, isTrue);
    expect(route.morphFrame, isNull);
    expect(
      tester.getRect(find.byKey(_surface)),
      Offset.zero & tester.view.physicalSize / 3,
    );
  });

  testWidgets('a footer at the bottom edge fades back in before a short '
      'drag settles open', (tester) async {
    tester.view.physicalSize = const Size(1080, 2424);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final routes = _Routes();
    await tester.pumpWidget(_app(routes, square: true));
    await _arrive(tester);
    final mini = tester.getRect(find.byType(MiniPlayer));
    await tester.tapAt(Offset(mini.left + 120, mini.center.dy));
    await tester.pumpAndSettle();
    final route = routes.last! as NowPlayingRoute;
    final footer = tester.renderObject<RenderPlayerMorphPart>(
      find.ancestor(
        of: find.byKey(const ValueKey('material-lyrics-toggle')),
        matching: find.byType(PlayerMorphPart),
      ),
    );
    final row = footer.child!;
    final top = row.localToGlobal(Offset.zero).dy;
    double foot() => row.localToGlobal(Offset(0, row.size.height)).dy;
    final surface = find.byKey(_surface);
    expect(foot(), tester.getRect(surface).bottom);

    route.startDrag();
    await tester.pump();
    expect(footer.shown, 1);
    route.updateDrag(
      DragUpdateDetails(
        globalPosition: Offset.zero,
        delta: const Offset(0, 100),
        primaryDelta: 100,
      ),
      tester.getRect(surface).height,
    );
    await tester.pump();
    expect(footer.shown, 0);
    route.cancelDrag();
    await tester.pump();
    var previous = footer.shown;
    var fading = 0;
    for (var frame = 0; frame < 60 && route.morphFrame != null; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(footer.shown, greaterThanOrEqualTo(previous));
      previous = footer.shown;
      if (footer.shown > 0 && footer.shown < 1) {
        // The row clears both its own clip and the moving bottom edge.
        expect(row.localToGlobal(Offset.zero).dy, greaterThanOrEqualTo(top));
        expect(
          foot(),
          lessThanOrEqualTo(tester.getRect(surface).bottom + 0.01),
        );
        fading++;
      }
    }
    expect(fading, greaterThan(1));
    await tester.pumpAndSettle();
    expect(footer.shown, 1);
  });

  testWidgets('a short flick down on a phone shuts the player from where '
      'the finger left it', (tester) async {
    tester.view.physicalSize = const Size(1080, 2424);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final routes = _Routes();
    await tester.pumpWidget(_app(routes, square: false));
    await _arrive(tester);
    final mini = tester.getRect(find.byType(MiniPlayer));
    await tester.tapAt(Offset(mini.left + 120, mini.center.dy));
    await tester.pumpAndSettle();
    final route = routes.last! as NowPlayingRoute;

    await tester.flingFrom(const Offset(180, 300), const Offset(0, 90), 500);
    final left = route.morphFrame!.open;
    expect(left, inInclusiveRange(0.85, 0.99));
    var previous = left;
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final open = route.morphFrame?.open;
      if (open == null) break;
      expect(open, lessThanOrEqualTo(previous + 0.001));
      // On at the finger's speed: no step back to where it started.
      expect(previous - open, lessThan(0.2));
      previous = open;
    }
    await tester.pumpAndSettle();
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
      extras: {'explicit': true},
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
    await _arrive(tester);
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

    final nextTitle = find.textContaining(next.title);
    final title = find.descendant(
      of: find.byType(NowPlayingScreen),
      matching: nextTitle,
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

    // The copy that takes over on the way down belongs to the new song.
    route.navigator!.pop();
    await tester.pump();
    final copy = find.byKey(_copy);
    for (var frame = 0; frame < 40 && copy.evaluate().isEmpty; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(copy, findsOneWidget);
    expect(
      find.descendant(of: copy, matching: find.text(_title)),
      findsNothing,
    );
    expect(find.descendant(of: copy, matching: nextTitle), findsWidgets);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the page behind a phone player recedes with it on every '
      'driver, without building again', (tester) async {
    tester.view.physicalSize = const Size(1080, 2424);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final routes = _Routes();
    await tester.pumpWidget(_app(routes, square: false, underlay: true));
    await _arrive(tester);
    final mini = tester.getRect(find.byType(FloatingChromeSurface).first);
    final bar = Offset(mini.left + 120, mini.center.dy);
    expect(_pageScale(tester), 1);
    _pageBuilds = 0;
    var frames = 0;

    // The page is 6% smaller under a full player, in step with it.
    void inStep() {
      final route = routes.last as NowPlayingRoute?;
      final open = route?.morphFrame?.open;
      // A player gone leaves the page whole, whatever it drew last.
      if (open == null || route!.navigator == null) return;
      frames++;
      // Receding the page does not move the mini player's landing slot.
      expect(route.morphFrame!.from.card.top, closeTo(mini.top, 0.5));
      final shell = tester.renderObject<RenderTransform>(
        find.byType(PlayerUnderlay, skipOffstage: false),
      );
      expect(shell.filterQuality, open > 0 ? FilterQuality.low : null);
      expect(
        _pageScale(tester),
        closeTo(1 - 0.06 * open.clamp(0.0, 1.0), 1e-6),
        reason: 'at $open',
      );
    }

    Future<void> follow(Future<void> Function() step) async {
      for (var frame = 0; frame < 80; frame++) {
        await step();
        inStep();
      }
      await tester.pumpAndSettle();
      inStep();
    }

    Future<void> tick() => tester.pump(const Duration(milliseconds: 16));

    await tester.tapAt(bar);
    await follow(tick);
    final route = routes.last! as NowPlayingRoute;
    route.navigator!.pop();
    await follow(tick);
    expect(_pageScale(tester), 1);

    // Back, held part way and let go.
    await tester.tapAt(bar);
    await tester.pumpAndSettle();
    Future<void> back(String method, [double? progress]) =>
        tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          'flutter/backgesture',
          const StandardMethodCodec().encodeMethodCall(
            MethodCall(
              method,
              progress == null
                  ? null
                  : {
                      'touchOffset': [5.0, 400.0],
                      'progress': progress,
                      'swipeEdge': 0,
                    },
            ),
          ),
          (_) {},
        );
    await back('startBackGesture', 0);
    for (var step = 1; step <= 10; step++) {
      await back('updateBackGestureProgress', step / 20);
      await tick();
      inStep();
    }
    await back('commitBackGesture');
    await follow(tick);
    expect(_pageScale(tester), 1);

    // A short drag up let go settles back, the page with it.
    final short = await tester.startGesture(bar);
    for (var step = 0; step < 4; step++) {
      await short.moveBy(const Offset(0, -8));
      await tick();
      inStep();
    }
    await tester.pump(const Duration(milliseconds: 300));
    await short.up();
    await tester.pumpAndSettle();
    expect(NowPlayingRoute.growth.value, 0);
    expect(_pageScale(tester), 1);

    // A drag up out of the card, and a drag down on the player.
    final up = await tester.startGesture(bar);
    await follow(() async {
      await up.moveBy(const Offset(0, -12));
      await tick();
    });
    await up.up();
    await follow(tick);
    final down = await tester.startGesture(const Offset(180, 300));
    for (var step = 0; step < 50; step++) {
      await down.moveBy(const Offset(0, 12));
      await tick();
      inStep();
    }
    await down.up();
    await follow(tick);
    expect(routes.last!.isActive, isFalse);
    expect(_pageScale(tester), 1);
    expect(frames, greaterThan(60));
    expect(_pageBuilds, 0);
  });

  testWidgets('reduced motion leaves the page behind the player as it is', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2424);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final routes = _Routes();
    await tester.pumpWidget(
      _app(routes, square: false, underlay: true, reduceMotion: true),
    );
    await _arrive(tester);
    final mini = tester.getRect(find.byType(FloatingChromeSurface).first);
    await tester.tapAt(Offset(mini.left + 120, mini.center.dy));
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(NowPlayingRoute.growth.value, 0);
    }
    (routes.last! as NowPlayingRoute).navigator!.pop();
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(NowPlayingRoute.growth.value, 0);
    }
    await tester.pumpAndSettle();
    expect(_pageScale(tester), 1);
  });
}
