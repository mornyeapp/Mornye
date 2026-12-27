import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/player_motion_artwork_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/routes/now_playing_route.dart';
import 'package:mornye/services/link/features/link_phone_client.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/motion_artwork_store.dart';
import 'package:mornye/services/remote_playback.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart';
import 'package:mornye/widgets/expressive_playback_transport.dart';
import 'package:mornye/widgets/link/link_devices_sheet.dart';
import 'package:mornye/widgets/mini_player.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/mornye_glass_press.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_track_swipe.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/link_fakes.dart';
import 'support/tooltip_finder.dart';

class _Controller implements MusicPlayerController {
  _Controller({this.onDismiss});

  final VoidCallback? onDismiss;
  final calls = <String>[];

  @override
  Future<void> dismiss() async {
    calls.add('dismiss');
    onDismiss?.call();
  }

  @override
  Future<void> next() async => calls.add('next');

  @override
  Future<void> previous() async => calls.add('previous');

  @override
  Future<void> togglePlayPause(bool isPlaying) async =>
      calls.add(isPlaying ? 'pause' : 'play');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RemotePlayback implements RemotePlayback {
  @override
  String get name => 'Desktop';

  @override
  Stream<RemoteTransfer?> get transfers => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PushObserver extends NavigatorObserver {
  final pushed = <Route<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      pushed.add(route);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final configuration in [
    (name: 'Material', mornye: false, compact: false, floating: false),
    (name: 'Material floating', mornye: false, compact: false, floating: true),
    (name: 'Mornye', mornye: true, compact: false, floating: false),
    (name: 'Mornye compact', mornye: true, compact: true, floating: false),
  ]) {
    Future<_Controller> pumpPlayer(
      WidgetTester tester, {
      ScrollController? carousel,
      Stream<MediaItem?>? mediaItems,
      bool playing = false,
      bool loading = false,
      RemotePlayback? remote,
      VoidCallback? onDismiss,
      NavigatorObserver? observer,
      MotionArtwork? motion,
      LinkClientApi? link,
      bool settle = true,
    }) async {
      final controller = _Controller(onDismiss: onDismiss);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            if (link != null) linkPhoneClientProvider.overrideWithValue(link),
            if (motion != null)
              playerMotionArtworkProvider.overrideWith(
                (ref, album) async => motion,
              ),
            currentMediaItemProvider.overrideWithBuild(
              (ref, notifier) =>
                  mediaItems ??
                  Stream.value(
                    const MediaItem(
                      id: 'song',
                      title: 'Song',
                      artist: 'Artist',
                    ),
                  ),
            ),
            playbackStateProvider.overrideWith((ref) => const Stream.empty()),
            playbackPlayingProvider.overrideWithValue(playing),
            playbackLoadingProvider.overrideWithValue(loading),
            activeRemotePlaybackProvider.overrideWithValue(remote),
            musicPlayerControllerProvider.overrideWithValue(controller),
            mornyeLiquidGlassProvider.overrideWithValue(false),
            backdropBlurEnabledProvider.overrideWithValue(false),
          ],
          child: MaterialApp(
            navigatorObservers: [?observer],
            theme: configuration.mornye
                ? MornyeTheme.build(Brightness.light)
                : AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: carousel == null
                  ? null
                  : SizedBox(
                      height: 100,
                      child: ListView.builder(
                        controller: carousel,
                        scrollDirection: Axis.horizontal,
                        itemExtent: 120,
                        itemCount: 20,
                        itemBuilder: (_, index) => Text('Album $index'),
                      ),
                    ),
              bottomNavigationBar: Align(
                heightFactor: 1,
                child: SizedBox(
                  width: configuration.compact ? 260 : 360,
                  child: MiniPlayer(
                    compact: configuration.compact,
                    floating: configuration.floating,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      if (!settle) {
        await tester.pump();
      } else if (loading) {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
      } else {
        await tester.pumpAndSettle();
      }
      return controller;
    }

    final fades = !configuration.mornye;
    testWidgets(
      '${configuration.name}: ${fades ? 'fades' : 'swaps'} between the '
      'artist and where the desktop plays',
      (tester) async {
        await pumpPlayer(tester);
        await pumpPlayer(tester, remote: _RemotePlayback(), settle: false);
        await tester.pump(const Duration(milliseconds: 32));
        expect(find.text('Playing on Desktop'), findsOneWidget);
        expect(find.text('Artist'), fades ? findsOneWidget : findsNothing);
        await tester.pumpAndSettle();
        expect(find.text('Artist'), findsNothing);

        await pumpPlayer(tester, settle: false);
        await tester.pump(const Duration(milliseconds: 32));
        expect(find.text('Artist'), findsOneWidget);
        // The line leaving still names the desktop, not an empty line.
        expect(
          find.text('Playing on Desktop'),
          fades ? findsOneWidget : findsNothing,
        );
        await tester.pumpAndSettle();
        expect(find.text('Playing on Desktop'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '${configuration.name}: mounted player follows track and metadata changes',
      (tester) async {
        final mediaItems = StreamController<MediaItem?>();
        addTearDown(mediaItems.close);
        await pumpPlayer(tester, mediaItems: mediaItems.stream);
        final playerState = tester.state(find.byType(MiniPlayer));
        const first = MediaItem(
          id: 'first',
          title: 'First',
          artist: 'Artist A',
        );
        const second = MediaItem(
          id: 'second',
          title: 'Second',
          artist: 'Artist B',
        );
        String? previousTitle;
        String? previousArtist;
        for (final item in [
          first,
          second,
          second.copyWith(title: 'Revised', artist: 'Artist C'),
          first,
        ]) {
          mediaItems.add(item);
          await tester.pumpAndSettle();
          expect(find.text(item.title), findsOneWidget);
          expect(find.text(item.artist!), findsOneWidget);
          if (previousTitle != null) {
            expect(find.text(previousTitle), findsNothing);
            expect(find.text(previousArtist!), findsNothing);
          }
          expect(tester.state(find.byType(MiniPlayer)), same(playerState));
          expect(tester.takeException(), isNull);
          previousTitle = item.title;
          previousArtist = item.artist;
        }
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      '${configuration.name}: returning to the mini player shows the latest song',
      (tester) async {
        final mediaItems = StreamController<MediaItem?>();
        addTearDown(mediaItems.close);
        await pumpPlayer(tester, mediaItems: mediaItems.stream);
        mediaItems.add(
          const MediaItem(id: 'first', title: 'First', artist: 'Artist A'),
        );
        await tester.pumpAndSettle();
        final playerState = tester.state(find.byType(MiniPlayer));
        final navigator = tester.state<NavigatorState>(find.byType(Navigator));
        unawaited(
          navigator.push<void>(
            MaterialPageRoute(
              builder: (_) => const Scaffold(body: Text('Another screen')),
            ),
          ),
        );
        await tester.pumpAndSettle();
        mediaItems.add(
          const MediaItem(id: 'second', title: 'Second', artist: 'Artist B'),
        );
        await tester.pumpAndSettle();
        mediaItems.add(
          const MediaItem(id: 'third', title: 'Third', artist: 'Artist C'),
        );
        await tester.pumpAndSettle();
        navigator.pop();
        await tester.pumpAndSettle();
        expect(find.text('Third'), findsOneWidget);
        expect(find.text('Artist C'), findsOneWidget);
        expect(find.text('First'), findsNothing);
        expect(find.text('Second'), findsNothing);
        expect(tester.state(find.byType(MiniPlayer)), same(playerState));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('${configuration.name}: sideways swipes navigate and keep '
        'the playing mini player visible', (tester) async {
      final controller = await pumpPlayer(tester, playing: true);
      final title = find.text('Song');
      final playerState = tester.state(find.byType(MiniPlayer));
      final bounds = tester.getRect(find.byType(MiniPlayer));
      final origin = tester.getCenter(title);

      await tester.timedDragFrom(
        origin,
        const Offset(-100, 0),
        const Duration(milliseconds: 600),
      );
      await tester.pumpAndSettle();
      expect(controller.calls, ['next']);
      expect(title, findsOneWidget);
      expect(tester.getRect(find.byType(MiniPlayer)), bounds);

      // The controller has not supplied a new title yet. Swipe the same
      // place on the bar while the outgoing text is still held to the side.
      await tester.timedDragFrom(
        origin,
        const Offset(100, 0),
        const Duration(milliseconds: 600),
      );
      await tester.pumpAndSettle();
      expect(controller.calls, ['next', 'previous']);
      expect(tester.state(find.byType(MiniPlayer)), same(playerState));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      '${configuration.name}: a touch before the drag threshold belongs to the old song',
      (tester) async {
        final songs = StreamController<MediaItem?>();
        addTearDown(songs.close);
        final controller = await pumpPlayer(tester, mediaItems: songs.stream);
        songs.add(const MediaItem(id: 'a', title: 'First'));
        await tester.pumpAndSettle();
        final finger = await tester.startGesture(
          tester.getCenter(find.text('First')),
        );
        await finger.moveBy(const Offset(-4, 0));
        songs.add(const MediaItem(id: 'b', title: 'Next'));
        // Cross the threshold before a long press opens the song menu.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 240));
        final next = find.text('Next');
        // Measure inside the bar so lifting its press effect does not
        // count as a horizontal swipe of the title.
        Offset titleOffset() => tester
            .renderObject<RenderBox>(next)
            .localToGlobal(
              Offset.zero,
              ancestor: tester.renderObject(
                find.ancestor(
                  of: next,
                  matching: find.byType(PlayerTrackSwipeTitles),
                ),
              ),
            );
        final rest = titleOffset();
        await finger.moveBy(const Offset(-45, 0));
        await tester.pump();
        expect(titleOffset(), rest);
        await finger.up();
        await tester.pumpAndSettle();
        expect(controller.calls, isEmpty);
        // On the floating bar the card receives the gesture. The title
        // supplies its position, but its marquee ignores pointers.
        await tester.dragFrom(tester.getCenter(next), const Offset(-90, 0));
        await tester.pumpAndSettle();
        expect(controller.calls, ['dismiss']);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    for (final playing in [true, false]) {
      testWidgets(
        '${configuration.name}: a sideways hold cannot act on a new song (playing: $playing)',
        (tester) async {
          final songs = StreamController<MediaItem?>();
          addTearDown(songs.close);
          final controller = await pumpPlayer(
            tester,
            playing: playing,
            mediaItems: songs.stream,
          );
          songs.add(const MediaItem(id: 'a', title: 'First'));
          await tester.pumpAndSettle();
          final finger = await tester.startGesture(
            tester.getCenter(find.text('First')),
          );
          await finger.moveBy(const Offset(-90, 0));
          await tester.pump();
          songs.add(const MediaItem(id: 'b', title: 'Next'));
          await tester.pumpAndSettle();
          expect(find.text('First'), findsNothing);
          final next = find.text('Next');
          final rest = tester.getTopLeft(next);
          await finger.moveBy(const Offset(-85, 0));
          await tester.pump();
          expect(tester.getTopLeft(next), rest);
          await finger.up();
          await tester.pumpAndSettle();
          expect(controller.calls, isEmpty);
          await tester.dragFrom(tester.getCenter(next), const Offset(-90, 0));
          await tester.pumpAndSettle();
          expect(controller.calls, [playing ? 'next' : 'dismiss']);
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }

    {
      for (final dx in [-100.0, 100.0]) {
        testWidgets('${configuration.name}: paused swipe $dx closes the '
            'player and a new song shows it again', (tester) async {
          final mediaItems = StreamController<MediaItem?>();
          addTearDown(mediaItems.close);
          final controller = await pumpPlayer(
            tester,
            mediaItems: mediaItems.stream,
            onDismiss: () => mediaItems.add(null),
          );
          mediaItems.add(const MediaItem(id: 'song', title: 'Song'));
          await tester.pumpAndSettle();

          expect(findByTooltip('Dismiss'), findsNothing);
          await tester.timedDragFrom(
            tester.getCenter(find.text('Song')),
            Offset(dx, 0),
            const Duration(milliseconds: 600),
          );
          await tester.pumpAndSettle();
          expect(controller.calls, ['dismiss']);
          expect(find.text('Song'), findsNothing);
          expect(tester.getSize(find.byType(MiniPlayer)).height, 0);

          // A title short enough to fit beside the buttons in the test font.
          mediaItems.add(const MediaItem(id: 'next', title: 'Next'));
          await tester.pumpAndSettle();
          expect(find.text('Next'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }

      testWidgets('${configuration.name}: loading swipes leave the player '
          'open', (tester) async {
        final controller = await pumpPlayer(tester, loading: true);
        for (final dx in [-100.0, 100.0]) {
          await tester.timedDragFrom(
            tester.getCenter(find.text('Song')),
            Offset(dx, 0),
            const Duration(milliseconds: 600),
          );
          await tester.pump(const Duration(milliseconds: 300));
        }
        expect(controller.calls, isEmpty);
        expect(find.text('Song'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('${configuration.name}: paused remote swipes keep track '
          'navigation', (tester) async {
        final controller = await pumpPlayer(tester, remote: _RemotePlayback());
        final origin = tester.getCenter(find.text('Song'));
        for (final dx in [-100.0, 100.0]) {
          await tester.timedDragFrom(
            origin,
            Offset(dx, 0),
            const Duration(milliseconds: 600),
          );
          await tester.pumpAndSettle();
        }
        expect(controller.calls, ['next', 'previous']);
        expect(find.text('Song'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    for (final reducedMotion in [false, true]) {
      testWidgets('${configuration.name}: the title lines follow a sideways '
          'drag while the cover stays (reduced motion: $reducedMotion)', (
        tester,
      ) async {
        if (reducedMotion) {
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
          );
        }
        final controller = await pumpPlayer(tester, playing: true);
        final title = find.text('Song');
        final cover = find.byType(PlayerArtwork);
        final start = tester.getTopLeft(title);
        final coverRect = tester.getRect(cover);

        final gesture = await tester.startGesture(tester.getCenter(title));
        for (var step = 0; step < 4; step++) {
          await gesture.moveBy(const Offset(-10, 0));
          await tester.pump(const Duration(milliseconds: 16));
        }
        // The Mornye glass leans toward a held finger, carrying the cover
        // with it; only the lines move against the cover.
        final coverShift = tester.getCenter(cover).dx - coverRect.center.dx;
        final moved = tester.getTopLeft(title).dx - start.dx;
        expect(coverShift.abs(), lessThan(6));
        if (reducedMotion) {
          expect(moved - coverShift, closeTo(0, 0.5));
        } else {
          expect(moved - coverShift, lessThan(-20));
        }

        // A short, slow release keeps the song and returns the lines.
        await tester.pump(const Duration(milliseconds: 250));
        await gesture.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 140));
        if (!reducedMotion) {
          expect(tester.getTopLeft(title).dx, greaterThan(start.dx + moved));
        }
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(title), start);
        expect(controller.calls, isEmpty);
        expect(tester.takeException(), isNull);
      });
    }

    for (final reducedMotion in [false, true]) {
      testWidgets('${configuration.name}: the full player opens from the mini '
          'player bounds (reduced motion: $reducedMotion)', (tester) async {
        if (reducedMotion) {
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
          );
        }
        final observer = _PushObserver();
        await pumpPlayer(tester, observer: observer);
        await tester.tapAt(tester.getCenter(find.text('Song')));
        final route = observer.pushed.whereType<NowPlayingRoute>().single;
        final geometry = route.miniPlayerGeometry!()!;
        // The surface without the Mornye bar's bottom padding, or the
        // floating card inside its side margins.
        final player = tester.getRect(find.byType(MiniPlayer));
        final mini = configuration.floating
            ? player.deflate(FloatingChrome.sideMargin)
            : player;
        expect(geometry.surface.left, mini.left);
        expect(geometry.surface.top, player.top);
        expect(geometry.surface.width, mini.width);
        // Both styles grow the player out of the bar on a phone.
        expect(
          route.morph!.duration,
          reducedMotion ? Duration.zero : greaterThan(Duration.zero),
        );
        // The test leaves the full player itself unbuilt.
        route.navigator!.removeRoute(route);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets('${configuration.name}: the cover hides while a closing '
        'player lands its own', (tester) async {
      addTearDown(() => NowPlayingRoute.coverLanding.value = false);
      await pumpPlayer(tester);
      double coverOpacity() => tester
          .widget<Opacity>(
            find
                .ancestor(
                  of: find.byType(PlayerArtwork),
                  matching: find.byType(Opacity),
                )
                .first,
          )
          .opacity;
      expect(coverOpacity(), 1);
      NowPlayingRoute.coverLanding.value = true;
      await tester.pump();
      expect(coverOpacity(), 0);
      NowPlayingRoute.coverLanding.value = false;
      await tester.pump();
      expect(coverOpacity(), 1);
    });

    testWidgets('${configuration.name}: a player that lands past the bar '
        '${configuration.mornye ? 'lowers it' : 'leaves it in place'}', (
      tester,
    ) async {
      addTearDown(() => NowPlayingRoute.landingDip.value = 0);
      await pumpPlayer(tester);
      double top() => tester.getTopLeft(find.text('Song')).dy;
      final rest = top();
      NowPlayingRoute.landingDip.value = 7;
      await tester.pump();
      expect(top() - rest, configuration.mornye ? 7 : 0);
      NowPlayingRoute.landingDip.value = 0;
      await tester.pump();
      expect(top(), rest);
    });

    testWidgets(
      '${configuration.name}: a hold '
      '${configuration.mornye ? 'shows the song over its menu' : 'opens no menu'}',
      (tester) async {
        final observer = _PushObserver();
        await pumpPlayer(tester, observer: observer);
        final pushedBefore = observer.pushed.length;
        await tester.longPressAt(tester.getCenter(find.text('Song')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        if (!configuration.mornye) {
          expect(find.byType(MornyeMenuPreview), findsNothing);
          return;
        }
        expect(observer.pushed.length, pushedBefore + 1);
        expect(observer.pushed.last, isNot(isA<NowPlayingRoute>()));
        // The card on screen; an unseen copy only sizes the pair.
        final preview = find.byType(MornyeMenuPreview).hitTestable();
        expect(preview, findsOneWidget);
        // The bar is up as that card, so it is not drawn under it.
        double barOpacity() => tester
            .widget<Opacity>(
              find
                  .ancestor(
                    of: find.byType(MornyeGlassPress),
                    matching: find.byType(Opacity),
                  )
                  .first,
            )
            .opacity;
        expect(barOpacity(), 0);
        expect(
          find.descendant(of: preview, matching: find.text('Song')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: preview, matching: find.text('Artist')),
          findsOneWidget,
        );
        // A tap on the preview opens the full player.
        await tester.tap(preview);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(observer.pushed.last, isA<NowPlayingRoute>());
        expect(barOpacity(), 1);
      },
    );

    testWidgets('${configuration.name}: a new song fades the lines through', (
      tester,
    ) async {
      final mediaItems = StreamController<MediaItem?>();
      addTearDown(mediaItems.close);
      await pumpPlayer(tester, mediaItems: mediaItems.stream);
      mediaItems.add(
        const MediaItem(id: 'first', title: 'First', artist: 'Artist A'),
      );
      await tester.pumpAndSettle();
      mediaItems.add(
        const MediaItem(id: 'second', title: 'Second', artist: 'Artist B'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('First'), findsOneWidget);
      expect(find.text('Second'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('First'), findsNothing);
      expect(find.text('Second'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('${configuration.name}: an upward drag ticks once where '
        'letting go opens the player', (tester) async {
      final haptics = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add(call.arguments);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final observer = _PushObserver();
      final controller = await pumpPlayer(tester, observer: observer);
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Song')),
      );
      await gesture.moveBy(const Offset(0, -30));
      await tester.pump();
      await gesture.moveBy(const Offset(0, -12));
      await tester.pump();
      expect(haptics, isEmpty);
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump();
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump();
      expect(haptics, hasLength(1));
      // Cancelling keeps the player closed.
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(observer.pushed.whereType<NowPlayingRoute>(), isEmpty);
      expect(controller.calls, isEmpty);
    });

    testWidgets('${configuration.name}: short and cancelled drags do not act', (
      tester,
    ) async {
      final controller = await pumpPlayer(tester);
      final title = find.text('Song');
      for (final dx in [-30.0, 30.0]) {
        final gesture = await tester.startGesture(tester.getCenter(title));
        await gesture.moveBy(Offset(dx, 0));
        await tester.pump(const Duration(milliseconds: 250));
        await gesture.up();
        await tester.pumpAndSettle();
      }
      final gesture = await tester.startGesture(tester.getCenter(title));
      await gesture.moveBy(const Offset(-100, 0));
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(controller.calls, isEmpty);

      // A cancelled drag must not contribute travel to the next gesture.
      await tester.dragFrom(tester.getCenter(title), const Offset(30, 0));
      await tester.pumpAndSettle();
      expect(controller.calls, isEmpty);

      await tester.timedDragFrom(
        tester.getCenter(title),
        const Offset(-40, 0),
        const Duration(milliseconds: 50),
        frequency: 120,
      );
      await tester.pumpAndSettle();
      expect(controller.calls, ['dismiss']);
    });

    testWidgets('${configuration.name}: Home carousel and playback buttons '
        'keep their own gestures', (tester) async {
      final carousel = ScrollController();
      addTearDown(carousel.dispose);
      final controller = await pumpPlayer(tester, carousel: carousel);
      await tester.drag(find.byType(ListView), const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(carousel.offset, greaterThan(0));
      expect(controller.calls, isEmpty);

      await tester.tap(findByTooltip('Play'));
      await tester.pumpAndSettle();
      expect(controller.calls, ['play']);
      if (!configuration.compact) {
        await tester.tap(findByTooltip('Next track'));
        await tester.pumpAndSettle();
        expect(controller.calls, ['play', 'next']);
      }
      expect(tester.takeException(), isNull);
    });

    if (configuration.floating) {
      testWidgets('the floating title reacts before the drag decision', (
        tester,
      ) async {
        final controller = await pumpPlayer(tester);
        final card = find.descendant(
          of: find.byType(MiniPlayer),
          matching: find.byType(FloatingChromeSurface),
        );
        final resting = tester.getRect(card);
        final title = await tester.startGesture(
          tester.getCenter(find.text('Song')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 48));
        expect(tester.getRect(card).width, lessThan(resting.width - .1));
        await title.cancel();
        await tester.pumpAndSettle();
        expect(tester.getRect(card), rectMoreOrLessEquals(resting));
        for (final label in ['Play', 'Next track']) {
          final finger = await tester.startGesture(
            tester.getCenter(findByTooltip(label)),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 48));
          expect(tester.getRect(card), rectMoreOrLessEquals(resting));
          await finger.cancel();
          await tester.pumpAndSettle();
        }
        expect(controller.calls, isEmpty);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the landscape drag preview follows a new cover and title', (
        tester,
      ) async {
        final songs = StreamController<MediaItem?>();
        addTearDown(songs.close);
        await pumpPlayer(tester, mediaItems: songs.stream);
        songs.add(const MediaItem(id: 'one', title: 'First'));
        await tester.pumpAndSettle();
        final drag = await tester.startGesture(
          tester.getCenter(find.text('First')),
        );
        await drag.moveBy(const Offset(0, -32));
        await tester.pump();
        final preview = find.byKey(const ValueKey('mini-player-drag-preview'));
        final theme = find.ancestor(
          of: preview,
          matching: find.byType(PlayerArtworkTheme),
        );
        expect(tester.widget<PlayerArtworkTheme>(theme).artUri, isNull);
        final artwork = Uri.parse('content://music/cover/2');
        songs.add(MediaItem(id: 'two', title: 'Second', artUri: artwork));
        await tester.pump();
        await tester.pump();
        expect(
          find.descendant(of: preview, matching: find.text('Second')),
          findsOneWidget,
        );
        expect(tester.widget<PlayerArtworkTheme>(theme).artUri, '$artwork');
        await drag.cancel();
        await tester.pumpAndSettle();
        expect(preview, findsNothing);
      });

      testWidgets('the caught landscape cover returns with the bar copy', (
        tester,
      ) async {
        final observer = _PushObserver();
        await pumpPlayer(tester, observer: observer);
        final travel = tester.getTopLeft(find.byType(MiniPlayer)).dy;
        final height =
            tester.view.physicalSize.height / tester.view.devicePixelRatio;
        final drag = await tester.startGesture(
          tester.getCenter(find.text('Song')),
        );
        await drag.moveBy(Offset(0, -travel * 0.35));
        await tester.pump();
        await drag.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 64));
        final route = observer.pushed.whereType<NowPlayingRoute>().single;
        expect(route.initialOpenProgress, greaterThan(0.25));
        final flight = find.byKey(const ValueKey('player-cover-flight'));
        double shown() => tester
            .widget<FadeTransition>(
              find
                  .ancestor(of: flight, matching: find.byType(FadeTransition))
                  .first,
            )
            .opacity
            .value;
        expect(flight, findsOneWidget);
        route.startDrag();
        final down = (route.animation!.value - 0.1) * travel;
        route.updateDrag(
          DragUpdateDetails(
            globalPosition: Offset.zero,
            delta: Offset(0, down),
            primaryDelta: down,
          ),
          height,
        );
        await tester.pump();
        expect(route.animation!.value, closeTo(0.1, 0.001));
        final bar = NowPlayingRoute.handoverBarOpacity(0.1);
        expect(shown(), closeTo(bar, 0.001));
        route.endDrag(DragEndDetails(primaryVelocity: 0), height);
        await tester.pump();
        expect(shown(), closeTo(bar, 0.001));
        await tester.pump(const Duration(milliseconds: 16));
        expect(shown(), inExclusiveRange(bar, 1));
        await tester.pumpAndSettle();
        expect(flight, findsNothing);
        expect(route.isActive, isFalse);
      });

      for (final layout in ['landscape', 'tablet']) {
        testWidgets('the caught $layout cover follows the new song', (
          tester,
        ) async {
          if (layout == 'tablet') {
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = const Size(700, 1100);
            addTearDown(tester.view.reset);
          }
          final songs = StreamController<MediaItem?>();
          addTearDown(songs.close);
          final observer = _PushObserver();
          await pumpPlayer(
            tester,
            observer: observer,
            mediaItems: songs.stream,
          );
          songs.add(const MediaItem(id: 'one', title: 'First'));
          await tester.pumpAndSettle();
          await tester.tapAt(tester.getCenter(find.text('First')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 64));
          final route = observer.pushed.whereType<NowPlayingRoute>().single;
          final flight = find.byKey(const ValueKey('player-cover-flight'));
          void expectPicture(Uri? uri) {
            final images = tester.widgetList<PlayerArtwork>(
              find.descendant(of: flight, matching: find.byType(PlayerArtwork)),
            );
            expect(images, isNotEmpty);
            expect(
              images.map((image) => image.artUri),
              everyElement(equals(uri?.toString())),
            );
          }

          expectPicture(null);
          route.startDrag();
          await tester.pump();
          final lateCover = Uri.parse('content://music/cover/1');
          songs.add(MediaItem(id: 'one', title: 'First', artUri: lateCover));
          await tester.pump();
          await tester.pump();
          expectPicture(lateCover);
          final artwork = Uri.parse('content://music/cover/2');
          songs.add(MediaItem(id: 'two', title: 'Second', artUri: artwork));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          expectPicture(artwork);
          route.cancelDrag();
          await tester.pumpAndSettle();
          expect(flight, findsNothing);
        });
      }
    }

    testWidgets(
      '${configuration.name}: an upward drag follows the finger live, '
      'springs back on short release, and hands off seamlessly on commit',
      (tester) async {
        const previewKey = ValueKey('mini-player-drag-preview');
        final observer = _PushObserver();
        await pumpPlayer(tester, observer: observer);

        // Short upward drag previews live and springs back without pushing.
        final shortDrag = await tester.startGesture(
          tester.getCenter(find.text('Song')),
        );
        await shortDrag.moveBy(const Offset(0, -25));
        await tester.pump();
        expect(find.byKey(previewKey), findsOneWidget);
        expect(NowPlayingRoute.moving.value, isTrue);
        final rectAt25 = tester.getRect(find.byKey(previewKey));

        await shortDrag.moveBy(const Offset(0, -15));
        await tester.pump();
        final rectAt40 = tester.getRect(find.byKey(previewKey));
        expect(rectAt40.top, lessThan(rectAt25.top));

        await shortDrag.up();
        await tester.pumpAndSettle();
        expect(find.byKey(previewKey), findsNothing);
        expect(observer.pushed.whereType<NowPlayingRoute>(), isEmpty);
        expect(NowPlayingRoute.moving.value, isFalse);

        // Committed upward drag hands off its progress directly to the route.
        final openDrag = await tester.startGesture(
          tester.getCenter(find.text('Song')),
        );
        await openDrag.moveBy(const Offset(0, -60));
        await tester.pump();
        await openDrag.moveBy(const Offset(0, -60));
        await tester.pump();
        expect(find.byKey(previewKey), findsOneWidget);
        await openDrag.up();
        await tester.pump();

        final routes = observer.pushed.whereType<NowPlayingRoute>().toList();
        expect(routes, hasLength(1));
        expect(routes.single.initialOpenProgress, greaterThan(0.1));
        // The pushed route is laid out offstage for this frame, and the
        // preview still covers the page under it.
        expect(find.byKey(previewKey), findsOneWidget);
        await tester.pump();
        expect(find.byKey(previewKey), findsNothing);
        await tester.pumpAndSettle();
        expect(NowPlayingRoute.moving.value, isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    if (configuration.mornye && !configuration.compact) {
      for (final liftsCover in [false, true]) {
        testWidgets('Mornye follows the new song through a reversed drag '
            '(rising cover: $liftsCover)', (tester) async {
          final songs = StreamController<MediaItem?>();
          addTearDown(songs.close);
          addTearDown(() => NowPlayingRoute.debugRestingCover = null);
          final observer = _PushObserver();
          await pumpPlayer(
            tester,
            observer: observer,
            mediaItems: songs.stream,
          );
          songs.add(const MediaItem(id: 'a', title: 'First'));
          await tester.pumpAndSettle();
          final size = tester.view.physicalSize / tester.view.devicePixelRatio;
          NowPlayingRoute.debugRestingCover = liftsCover
              ? (size: size, bounds: const Rect.fromLTWH(40, 100, 240, 240))
              : null;
          final drag = await tester.startGesture(
            tester.getCenter(find.text('First')),
          );
          await drag.moveBy(const Offset(0, -150));
          await tester.pump();
          final held = Uri.parse('content://music/cover/1');
          songs.add(MediaItem(id: 'a', title: 'First', artUri: held));
          await tester.pump();
          await tester.pump();
          final moving = find.byKey(
            ValueKey(
              liftsCover
                  ? 'mini-player-drag-cover'
                  : 'mini-player-drag-preview',
            ),
          );
          String? picture(Finder parent) => tester
              .widget<PlayerArtwork>(
                find.descendant(
                  of: parent,
                  matching: find.byType(PlayerArtwork),
                ),
              )
              .artUri;
          expect(picture(moving), '$held');
          await drag.up();
          await tester.pump();
          await tester.pump();
          final route = observer.pushed.whereType<NowPlayingRoute>().single;
          final preview = find.byKey(
            ValueKey(liftsCover ? 'player-rising-cover' : 'player-drag-page'),
          );
          expect(picture(preview), '$held');
          route.startDrag();
          final artwork = Uri.parse('content://music/cover/2');
          songs.add(MediaItem(id: 'b', title: 'Second', artUri: artwork));
          await tester.pump();
          route.updateDrag(
            DragUpdateDetails(
              globalPosition: Offset.zero,
              delta: const Offset(0, 20),
              primaryDelta: 20,
            ),
            size.height,
          );
          await tester.pump();
          expect(picture(preview), '$artwork');
          if (!liftsCover) {
            expect(
              find.descendant(of: preview, matching: find.text('Second')),
              findsOneWidget,
            );
          }
          route.cancelDrag();
          await tester.pumpAndSettle();
          expect(preview, findsNothing);
        });
      }
    }

    if (configuration.mornye) {
      testWidgets('${configuration.name}: the dragged page fades over the '
          'player once let go', (tester) async {
        NowPlayingRoute.debugRestingCover = null;
        final observer = _PushObserver();
        await pumpPlayer(tester, observer: observer);
        final drag = await tester.startGesture(
          tester.getCenter(find.text('Song')),
        );
        await drag.moveBy(const Offset(0, -150));
        await tester.pump();
        final cover = tester.getRect(find.byType(PlayerArtwork).last);
        await drag.up();
        await tester.pump();
        await tester.pump();

        // The same cover in the same place, over a player already whole.
        final page = find.byKey(const ValueKey('player-drag-page'));
        expect(tester.widget<Opacity>(page).opacity, greaterThan(0.9));
        final carried = tester.getRect(
          find.descendant(of: page, matching: find.byType(PlayerArtwork)),
        );
        expect(carried.top, closeTo(cover.top, 8));
        final route = observer.pushed.whereType<NowPlayingRoute>().single;
        expect(route.handoffContentOpacity.value, 1);

        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        final opacity = tester.widget<Opacity>(page).opacity;
        expect(opacity, inExclusiveRange(0, 0.9));
        await tester.pumpAndSettle();
        expect(page, findsNothing);
        expect(tester.takeException(), isNull);
        NowPlayingRoute.debugRestingCover = null;
      });
    }

    testWidgets('${configuration.name}: a preview caught while it settles '
        'goes on from where it is drawn', (tester) async {
      const previewKey = ValueKey('mini-player-drag-preview');
      await pumpPlayer(tester);
      final bar = tester.getCenter(find.text('Song'));
      final first = await tester.startGesture(bar);
      await first.moveBy(const Offset(0, -40));
      await tester.pump();
      await first.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final caughtTop = tester.getRect(find.byKey(previewKey)).top;

      final second = await tester.startGesture(bar);
      await second.moveBy(const Offset(0, -25));
      await tester.pump();
      expect(tester.getRect(find.byKey(previewKey)).top, lessThan(caughtTop));
      await second.up();
      await tester.pumpAndSettle();
      expect(find.byKey(previewKey), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('${configuration.name}: a tap while a preview settles opens '
        'the player only once', (tester) async {
      const previewKey = ValueKey('mini-player-drag-preview');
      final observer = _PushObserver();
      await pumpPlayer(tester, observer: observer);
      final bar = tester.getCenter(find.text('Song'));
      final drag = await tester.startGesture(bar);
      await drag.moveBy(const Offset(0, -40));
      await tester.pump();
      await drag.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byKey(previewKey), findsOneWidget);

      await tester.tapAt(bar);
      await tester.pump();
      final routes = observer.pushed.whereType<NowPlayingRoute>();
      expect(routes, hasLength(1));
      if (!configuration.mornye) {
        expect(routes.single.initialOpenProgress, greaterThan(0));
        // The preview covers the offstage measurement of the pushed page.
        expect(find.byKey(previewKey), findsOneWidget);
        await tester.pump();
      }
      expect(find.byKey(previewKey), findsNothing);
      await tester.pumpAndSettle();
      expect(NowPlayingRoute.moving.value, isFalse);
      expect(tester.takeException(), isNull);
    });

    if (configuration.floating) {
      testWidgets('reduced motion skips both the drag preview and opening', (
        tester,
      ) async {
        final dispatcher = tester.platformDispatcher;
        addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
        dispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(reduceMotion: true);
        final observer = _PushObserver();
        await pumpPlayer(tester, observer: observer);
        final drag = await tester.startGesture(
          tester.getCenter(find.text('Song')),
        );
        await drag.moveBy(const Offset(0, -90));
        await tester.pump();
        expect(
          find.byKey(const ValueKey('mini-player-drag-preview')),
          findsNothing,
        );
        await drag.up();
        await tester.pump();
        await tester.pump();
        final route = observer.pushed.whereType<NowPlayingRoute>().single;
        expect(route.animation!.isCompleted, isTrue);
        observer.navigator!.pop();
        await tester.pump();
        await tester.pump();
        expect(route.isActive, isFalse);
      });

      testWidgets('a tap takes over the returning phone player in place', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);
        final observer = _PushObserver();
        await pumpPlayer(tester, observer: observer);
        final bar = tester.getCenter(find.text('Song'));
        final drag = await tester.startGesture(bar);
        await drag.moveBy(const Offset(0, -40));
        await tester.pump();
        await drag.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        final before = NowPlayingRoute.growth.value;
        expect(before, greaterThan(.02));
        await tester.tapAt(bar);
        await tester.pump();
        expect(observer.pushed.whereType<NowPlayingRoute>(), hasLength(1));
        expect(NowPlayingRoute.growth.value, closeTo(before, .001));
        await tester.pump(const Duration(milliseconds: 32));
        expect(NowPlayingRoute.growth.value, greaterThan(before));
        await tester.pumpAndSettle();
        expect(NowPlayingRoute.moving.value, isFalse);
        expect(tester.takeException(), isNull);
      });
    }

    if (configuration.mornye) {
      testWidgets('${configuration.name}: a drag up lifts the cover off toward '
          'where the player draws it', (tester) async {
        addTearDown(() => NowPlayingRoute.debugRestingCover = null);
        await pumpPlayer(tester);
        final size = tester.view.physicalSize / tester.view.devicePixelRatio;
        final resting = Rect.fromLTWH(40, 100, size.width - 80, 240);
        NowPlayingRoute.debugRestingCover = (size: size, bounds: resting);
        final cover = find.byType(PlayerArtwork).first;
        final thumb = tester.getRect(cover);
        double thumbOpacity() => tester
            .widget<Opacity>(
              find.ancestor(of: cover, matching: find.byType(Opacity)).first,
            )
            .opacity;

        final drag = await tester.startGesture(
          tester.getCenter(find.text('Song')),
        );
        await drag.moveBy(const Offset(0, -150));
        await tester.pump();
        final lifted = tester.getRect(
          find.byKey(const ValueKey('mini-player-drag-cover')),
        );
        expect(lifted.top, inExclusiveRange(resting.top, thumb.top));
        expect(lifted.width, inExclusiveRange(thumb.width, resting.width));
        // The bar's own cover is the one lifted, not a second.
        expect(thumbOpacity(), 0);
        await drag.moveBy(const Offset(0, 140));
        await drag.up();
        await tester.pumpAndSettle();
        expect(thumbOpacity(), 1);
        expect(tester.takeException(), isNull);
      });

      for (final motion in [false, true]) {
        testWidgets('${configuration.name}: a still cover rises out of the bar '
            'only onto a square cover (animated cover: $motion)', (
          tester,
        ) async {
          addTearDown(() => NowPlayingRoute.debugRestingCover = null);
          final observer = _PushObserver();
          await pumpPlayer(
            tester,
            observer: observer,
            motion: motion
                ? const MotionArtwork('file:///cover.mp4', aspectRatio: 1)
                : null,
          );
          final size = tester.view.physicalSize / tester.view.devicePixelRatio;
          NowPlayingRoute.debugRestingCover = (
            size: size,
            bounds: Rect.fromLTWH(40, 100, size.width - 80, 240),
          );
          // The player opens with an animated cover across its page.
          final drag = await tester.startGesture(
            tester.getCenter(find.text('Song')),
          );
          await drag.moveBy(const Offset(0, -150));
          await tester.pump();
          expect(
            find.byKey(const ValueKey('mini-player-drag-preview')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('mini-player-drag-cover')),
            motion ? findsNothing : findsOneWidget,
          );
          final preview = find.byKey(
            ValueKey(
              motion ? 'mini-player-drag-preview' : 'mini-player-drag-cover',
            ),
          );
          final cover = find.descendant(
            of: preview,
            matching: find.byType(PlayerArtwork),
          );
          final artwork = tester.widget<PlayerArtwork>(cover);
          final top = tester.getTopLeft(preview).dy;
          for (var frame = 0; frame < 5; frame++) {
            await drag.moveBy(const Offset(0, 10));
            await tester.pump(const Duration(milliseconds: 16));
            expect(tester.widget<PlayerArtwork>(cover), same(artwork));
          }
          expect(tester.getTopLeft(preview).dy, greaterThan(top));
          await drag.moveBy(const Offset(0, 90));
          await drag.up();
          await tester.pumpAndSettle();
          await tester.tapAt(tester.getCenter(find.text('Song')));
          final route = observer.pushed.whereType<NowPlayingRoute>().single;
          expect(route.openingCover, motion ? isNull : isNotNull);
          // The test leaves the full player itself unbuilt.
          route.navigator!.removeRoute(route);
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }
    }

    if (configuration.floating) {
      testWidgets('${configuration.name}: a card with play-pause and next '
          'only, and no Link devices button', (tester) async {
        final link = FakeLinkClient();
        addTearDown(link.close);
        await pumpPlayer(tester, playing: true, link: link);
        final player = find.byType(MiniPlayer);
        // The player's boxed pair, not plain glyphs.
        final pair = find.descendant(
          of: player,
          matching: find.byType(ExpressivePlaybackTransport),
        );
        expect(tester.widget<ExpressivePlaybackTransport>(pair).mini, isTrue);
        expect(
          find.descendant(of: pair, matching: find.byType(Tooltip)),
          findsNWidgets(2),
        );
        expect(
          find.descendant(of: player, matching: find.byType(AppIconButton)),
          findsNothing,
        );
        expect(
          find.descendant(of: player, matching: findByTooltip('Pause')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: player, matching: findByTooltip('Next track')),
          findsOneWidget,
        );
        expect(find.byType(LinkDevicesButton), findsNothing);
        // A 64 dp card with a straight 2 dp line along its bottom edge.
        final card = tester.getRect(
          find.descendant(
            of: player,
            matching: find.byType(FloatingChromeSurface),
          ),
        );
        expect(card.height, 64);
        final line = find.byKey(const ValueKey('mini-player-progress-line'));
        expect(tester.getSize(line).height, 2);
        expect(tester.getRect(line).bottom, card.bottom);
        expect(tester.getRect(line).width, card.width);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
