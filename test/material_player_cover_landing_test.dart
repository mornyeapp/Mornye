import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/routes/now_playing_route.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/material_player_backdrop.dart';
import 'package:mornye/widgets/player_artwork.dart';

const _size = Size(820, 1180);
const _card = Rect.fromLTWH(12, 1086, 796, 64);
const _slot = Rect.fromLTWH(22, 1096, 44, 44);
const _flight = ValueKey('player-cover-flight');

/// An upright tablet: its full-screen cover flies above the page.
void main() {
  final frame = GlobalKey();

  Future<GlobalKey<NavigatorState>> pump(WidgetTester tester) async {
    tester.view
      ..physicalSize = _size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackPlayingProvider.overrideWithValue(false),
          playbackLoadingProvider.overrideWithValue(false),
        ],
        child: RepaintBoundary(
          key: frame,
          child: MaterialApp(
            navigatorKey: navigator,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Stack(
              children: [
                const Positioned.fill(child: ColoredBox(color: Colors.black)),
                Positioned.fromRect(
                  rect: _slot,
                  child: const Hero(
                    tag: kNowPlayingArtworkHeroTag,
                    createRectTween: NowPlayingRoute.landingFlight,
                    flightShuttleBuilder: NowPlayingRoute.coverShuttle,
                    child: ColoredBox(color: Colors.red),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    navigator.currentState!.push(
      NowPlayingRoute(
        miniPlayerGeometry: () => (surface: _card, artwork: _slot),
        morph: const AppMotionSpec(
          Duration(milliseconds: 500),
          Curves.easeOutQuint,
        ),
        miniPlayerCard: () => (radius: 20, fill: Colors.grey, coverRadius: 10),
        child: const Scaffold(
          body: Stack(
            children: [
              Positioned.fill(
                child: MaterialPlayerBackdrop(
                  mediaItem: MediaItem(id: 'song', title: 'Song'),
                  colorScheme: ColorScheme.light(
                    surface: Colors.black,
                    surfaceContainerHighest: Colors.white,
                  ),
                  showArtwork: true,
                ),
              ),
              Positioned(
                left: 100,
                top: 20,
                width: 40,
                height: 40,
                child: ColoredBox(color: Color(0xFFFF0000)),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    return navigator;
  }

  Future<Color Function(Offset)> pixels(WidgetTester tester) async {
    late ByteData data;
    await tester.runAsync(() async {
      final boundary =
          frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      image.dispose();
    });
    Color pixel(Offset at) {
      final i = (at.dy.floor() * _size.width.toInt() + at.dx.floor()) * 4;
      return Color.fromARGB(
        255,
        data.getUint8(i),
        data.getUint8(i + 1),
        data.getUint8(i + 2),
      );
    }

    return pixel;
  }

  testWidgets('the bar shows through the cover before it lands', (
    tester,
  ) async {
    await pump(tester);
    var red = 0.0;
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (find.byKey(_flight).evaluate().isEmpty) break;
      red = (await pixels(tester))(const Offset(120, 40)).g;
    }
    // The button's own colour, with no white cover left over it.
    expect(red, lessThan(0.05));
    // The page's own cover is under it by then.
    expect((await pixels(tester))(const Offset(300, 300)).g, greaterThan(0.5));
    await tester.pumpAndSettle();
    expect(find.byType(PlayerArtwork), findsWidgets);
  });

  testWidgets('the cover is whole again as it reaches the mini player', (
    tester,
  ) async {
    final navigator = await pump(tester);
    await tester.pumpAndSettle();
    navigator.currentState!.pop();
    await tester.pump();
    Color? middle, foot;
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final flight = find.byKey(_flight);
      if (flight.evaluate().isEmpty) break;
      final cover = tester.getRect(flight);
      if (cover.width > 80) continue;
      final at = await pixels(tester);
      middle = at(cover.centerLeft + const Offset(4, 0));
      foot = at(cover.bottomCenter - const Offset(0, 4));
    }
    expect(middle, isNotNull);
    expect(foot!.g, closeTo(middle!.g, 0.1));
    await tester.pumpAndSettle();
  });
}
