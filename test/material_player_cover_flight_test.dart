import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/routes/now_playing_route.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/material_player_layout.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/empty_lyrics_sidecar.dart';
import 'support/painted_objects.dart';

// A phone on its side: held upright, the cover grows in place instead
// (player_parts_morph_test.dart).
const _card = Rect.fromLTWH(212, 324, 376, 64);
const _slot = Rect.fromLTWH(222, 334, 44, 44);
const _flight = ValueKey('player-cover-flight');
const _morph = AppMotionSpec(Duration(milliseconds: 500), Curves.linear);

const _item = MediaItem(
  id: 'song',
  title: 'Song',
  artist: 'Artist',
  album: 'Album',
  duration: Duration(minutes: 3),
  extras: {'source': '/music/song.flac'},
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// The floating card's cover Hero under a player whose page is the
  /// Material player with its square cover.
  Future<(GlobalKey<NavigatorState>, NowPlayingRoute)> pumpPlayer(
    WidgetTester tester, {
    required bool playing,
    double dragged = 0,
    bool lyrics = false,
    Size size = const Size(800, 400),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final metadata = PlayerMetadataController(
      sidecar: const EmptyLyricsSidecar(),
      lrcFile: const EmptyLyricsSidecar(),
      readMetadata: (_) async => const {},
    );
    final seekPreview = PlaybackSeekPreview();
    addTearDown(metadata.dispose);
    addTearDown(seekPreview.dispose);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackStateProvider.overrideWith((ref) => const Stream.empty()),
          playbackPlayingProvider.overrideWithValue(playing),
          playbackLoadingProvider.overrideWithValue(false),
          playerCollectionTrackProvider.overrideWith(
            (ref, item) async => Track(
              id: item.id,
              name: item.title,
              artistName: item.artist ?? '',
              albumName: item.album ?? '',
              duration: 180,
              source: 'local',
            ),
          ),
        ],
        child: MaterialApp(
          navigatorKey: navigator,
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Stack(
            children: [
              Positioned.fromRect(
                rect: _slot,
                child: const Hero(
                  tag: kNowPlayingArtworkHeroTag,
                  createRectTween: NowPlayingRoute.landingFlight,
                  flightShuttleBuilder: NowPlayingRoute.coverShuttle,
                  transitionOnUserGestures: true,
                  child: ColoredBox(color: Colors.red),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final player = NowPlayingRoute(
      miniPlayerGeometry: () => (surface: _card, artwork: _slot),
      morph: _morph,
      initialOpenProgress: dragged,
      miniPlayerCard: () => (radius: 20, fill: Colors.grey, coverRadius: 10),
      child: Builder(
        builder: (context) => Scaffold(
          body: MaterialPlayerLayout(
            mediaItem: _item,
            metadata: metadata,
            seekPreview: seekPreview,
            colorScheme: Theme.of(context).colorScheme,
            showLyrics: lyrics,
            lyricsBuilder: (_) => const SizedBox.expand(),
            onOpenQueue: () {},
          ),
        ),
      ),
    );
    return (navigator, player);
  }

  /// How large the flying cover is drawn in its flight's box.
  double? flyingFill(WidgetTester tester) {
    final flight = find.byKey(_flight);
    if (flight.evaluate().isEmpty) return null;
    // Nothing is under a square cover: it flies whole to the end.
    for (final fade in tester.widgetList<FadeTransition>(
      find.ancestor(of: flight, matching: find.byType(FadeTransition)),
    )) {
      expect(fade.opacity.value, 1);
    }
    final cover = find.descendant(
      of: flight,
      matching: find.byType(PlayerArtwork),
    );
    return tester.getRect(cover).width / tester.getRect(flight).width;
  }

  /// The fills of every flight frame until the flight ends.
  Future<List<double>> fly(WidgetTester tester) async {
    final fills = <double>[];
    for (var i = 0; i < 120; i++) {
      final fill = flyingFill(tester);
      if (fill != null) fills.add(fill);
      if (fill == null && fills.isNotEmpty) break;
      await tester.pump(const Duration(milliseconds: 16));
    }
    return fills;
  }

  /// The page's own cover, drawn in its box at rest.
  double pageFill(WidgetTester tester) {
    final hero = find.byWidgetPredicate(
      (widget) => widget is Hero && widget.child is! ColoredBox,
    );
    final cover = find.descendant(
      of: hero,
      matching: find.byType(PlayerArtwork),
    );
    return tester.getRect(cover).width / tester.getRect(hero).width;
  }

  testWidgets('a paused square cover leaves and lands at the slot\'s size, '
      'and rests smaller on the page', (tester) async {
    final (navigator, player) = await pumpPlayer(tester, playing: false);
    navigator.currentState!.push(player);
    await tester.pump();
    final opening = await fly(tester);
    expect(opening.length, greaterThan(5));
    // It leaves the slot filling it and draws in to its resting size.
    expect(opening.first, greaterThan(0.99));
    expect(opening.last, closeTo(0.9, 0.01));
    for (var i = 1; i < opening.length; i++) {
      expect(opening[i], lessThanOrEqualTo(opening[i - 1] + 1e-6));
    }
    await tester.pumpAndSettle();
    expect(pageFill(tester), closeTo(0.9, 1e-6));
    // On the page a pause still eases the cover, only a flight does not.
    final scale = tester.widget<AnimatedScale>(
      find.descendant(
        of: find.byType(MaterialPlayerLayout),
        matching: find.byType(AnimatedScale),
      ),
    );
    expect(scale.duration, greaterThan(Duration.zero));

    navigator.currentState!.pop();
    await tester.pump();
    final closing = await fly(tester);
    expect(closing.length, greaterThan(5));
    expect(closing.first, closeTo(0.9, 0.01));
    expect(closing.last, greaterThan(0.99));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('after a drag up the cover fades in where the bar\'s has left', (
    tester,
  ) async {
    final (navigator, player) = await pumpPlayer(
      tester,
      playing: false,
      dragged: 0.6,
    );
    navigator.currentState!.push(player);
    await tester.pump();
    await tester.pump();
    final fade = find
        .ancestor(
          of: find.byKey(_flight),
          matching: find.byType(FadeTransition),
        )
        .first;
    double opacity() => tester.widget<FadeTransition>(fade).opacity.value;
    expect(opacity(), lessThan(0.2));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a paused cover dragged down lands at the slot\'s size', (
    tester,
  ) async {
    final (navigator, player) = await pumpPlayer(tester, playing: false);
    navigator.currentState!.push(player);
    await tester.pumpAndSettle();
    player.startDrag();
    player.updateDrag(
      DragUpdateDetails(
        globalPosition: const Offset(0, 300),
        delta: const Offset(0, 300),
        primaryDelta: 300,
      ),
      800,
    );
    await tester.pump();
    player.endDrag(
      DragEndDetails(
        velocity: const Velocity(pixelsPerSecond: Offset(0, 1200)),
        primaryVelocity: 1200,
      ),
      800,
    );
    await tester.pump();
    final closing = await fly(tester);
    expect(closing.length, greaterThan(3));
    expect(closing.first, lessThan(0.95));
    expect(closing.last, greaterThan(0.99));
    await tester.pumpAndSettle();
    expect(navigator.currentState!.canPop(), isFalse);
    expect(tester.takeException(), isNull);
  });

  for (final playing in [true, false]) {
    testWidgets('a moving square cover keeps its artwork and corners '
        '(playing: $playing)', (tester) async {
      final (navigator, player) = await pumpPlayer(tester, playing: playing);
      Future<void> checkFlight() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 16));
        final slot = find.byKey(_flight);
        final image = find.descendant(
          of: slot,
          matching: find.byType(PlayerArtwork),
        );
        final artwork = tester.renderObject(image);
        final corners = find
            .descendant(of: slot, matching: find.byType(ClipRRect))
            .first;
        final clip = tester.widget(corners);
        final frame = tester.widget(slot);
        final before = tester.getRect(image);
        final painted = await paintedObjects(() async {
          for (var i = 0; i < 5; i++) {
            await tester.pump(const Duration(milliseconds: 16));
            expect(tester.widget(corners), same(clip));
            expect(tester.widget(slot), same(frame));
          }
        });
        expect(tester.getRect(image), isNot(before));
        expect(painted, isNotEmpty);
        expect(painted, isNot(contains(artwork)));
        await tester.pumpAndSettle();
      }

      navigator.currentState!.push(player);
      await checkFlight();
      navigator.currentState!.pop();
      await checkFlight();
    });
  }

  for (final playing in [true, false]) {
    testWidgets('a tablet\'s cover beside the lyrics flies from its place '
        'over the title (playing: $playing)', (tester) async {
      final (navigator, player) = await pumpPlayer(
        tester,
        playing: playing,
        lyrics: true,
        size: const Size(1067, 667),
      );
      navigator.currentState!.push(player);
      await tester.pump();
      expect(await fly(tester), isNotEmpty);
      await tester.pumpAndSettle();
      final cover = find.descendant(
        of: find.byKey(const ValueKey('material-player-cover')),
        matching: find.byType(PlayerArtwork),
      );
      final rest = tester.getRect(cover);
      expect(rest.left, moreOrLessEquals(1067 / 2 + 28));

      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      final flying = tester.getRect(
        find.descendant(
          of: find.byKey(_flight),
          matching: find.byType(PlayerArtwork),
        ),
      );
      expect(flying, rectMoreOrLessEquals(rest, epsilon: 3));
      expect(await fly(tester), isNotEmpty);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a playing cover fills its box all the way', (tester) async {
    final (navigator, player) = await pumpPlayer(tester, playing: true);
    navigator.currentState!.push(player);
    await tester.pump();
    for (final fill in await fly(tester)) {
      expect(fill, closeTo(1, 0.005));
    }
    await tester.pumpAndSettle();
    expect(pageFill(tester), closeTo(1, 1e-6));
    navigator.currentState!.pop();
    await tester.pump();
    for (final fill in await fly(tester)) {
      expect(fill, closeTo(1, 0.005));
    }
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
