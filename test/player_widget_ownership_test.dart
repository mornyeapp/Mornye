import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/system_volume_provider.dart';
import 'package:mornye/routes/now_playing_route.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/audio_quality_badges.dart';
import 'package:mornye/widgets/material_player_layout.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_compact_bar.dart';
import 'package:mornye/widgets/player_details_sheet.dart';
import 'package:mornye/widgets/player_gesture_regions.dart';
import 'package:mornye/widgets/player_metadata_title.dart';
import 'package:mornye/widgets/player_playback_controls.dart';
import 'package:mornye/widgets/up_next/up_next_stage.dart';

import 'support/animated_cover.dart';
import 'support/empty_lyrics_sidecar.dart';

MediaItem _item(String id, {String? source}) => MediaItem(
  id: id,
  title: id,
  artist: 'Artist',
  album: 'Album',
  duration: const Duration(minutes: 3),
  extras: {'source': source ?? '/music/$id.flac'},
);

Future<Track> _track(Ref ref, MediaItem item) async => Track(
  id: item.id,
  name: item.title,
  artistName: item.artist ?? '',
  albumName: item.album ?? '',
  duration: 180,
  source: 'local',
);

class _FooterRoute extends NowPlayingRoute {
  _FooterRoute(this.onOpenQueue) : super(child: const SizedBox());

  final VoidCallback onOpenQueue;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => PlayerQueueSwipeRegion(
    onOpenQueue: onOpenQueue,
    child: const ColoredBox(
      key: ValueKey('gesture-player'),
      color: Colors.black,
    ),
  );
}

void main() {
  Future<ValueNotifier<bool>> mountPanels(
    WidgetTester tester,
    MaterialMotionTier tier, {
    ValueNotifier<MediaItem>? track,
  }) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final metadata = PlayerMetadataController(
      sidecar: const EmptyLyricsSidecar(),
      lrcFile: const EmptyLyricsSidecar(),
      readMetadata: (_) async => const {},
    );
    final preview = PlaybackSeekPreview();
    final lyrics = ValueNotifier(false);
    addTearDown(metadata.dispose);
    addTearDown(preview.dispose);
    addTearDown(lyrics.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackStateProvider.overrideWith((ref) => const Stream.empty()),
          playerCollectionTrackProvider.overrideWith(_track),
          systemVolumeProvider.overrideWith((ref) => Stream.value(.5)),
        ],
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MaterialMotionScope(
            tier: tier,
            child: Scaffold(
              body: ListenableBuilder(
                listenable: Listenable.merge([lyrics, ?track]),
                builder: (context, _) => MaterialPlayerLayout(
                  mediaItem: track?.value ?? _item('Track'),
                  metadata: metadata,
                  seekPreview: preview,
                  colorScheme: Theme.of(context).colorScheme,
                  showLyrics: lyrics.value,
                  lyricsBuilder: (_) => ListView.builder(
                    itemCount: 180,
                    itemBuilder: (_, i) =>
                        SizedBox(height: 36, child: Text('Line $i')),
                  ),
                  onOpenQueue: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return lyrics;
  }

  testWidgets('a low tier draws only the requested player panel', (
    tester,
  ) async {
    final lyrics = await mountPanels(tester, MaterialMotionTier.low);
    lyrics.value = true;
    await tester.pump();
    expect(find.text('Line 0').hitTestable(), findsOneWidget);
    expect(find.byType(PlayerArtwork), findsNothing);
    lyrics.value = false;
    await tester.pump();
    expect(find.byType(PlayerArtwork), findsOneWidget);
    expect(find.byType(ListView), findsNothing);
  });

  testWidgets(
    'reversing the crossfade reuses one cover and one lyric viewport',
    (tester) async {
      final lyrics = await mountPanels(tester, MaterialMotionTier.flagship);
      final cover = tester.element(find.byType(PlayerArtwork));
      lyrics.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 88));
      final list = tester.element(find.byType(ListView));
      final layers = find.byWidgetPredicate(
        (w) => w is PlayerArtwork || w is ListView,
      );
      expect(layers.evaluate(), orderedEquals([cover, list]));
      final scroll = Scrollable.of(
        tester.element(find.text('Line 0')),
      ).position;
      scroll.jumpTo(150);
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        lyrics.value = !lyrics.value;
        await tester.pump();
        // Swapping two translucent layers changes the visible image even
        // before the first tick in the opposite direction.
        expect(layers.evaluate(), orderedEquals([cover, list]));
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.byType(PlayerArtwork), findsOneWidget);
        expect(tester.element(find.byType(PlayerArtwork)), same(cover));
        expect(tester.element(find.byType(ListView)), same(list));
        expect(scroll.pixels, 150);
        expect(TickerMode.valuesOf(list).enabled, isTrue);
        expect(TickerMode.valuesOf(cover).enabled, isTrue);
        expect(
          tester
              .widgetList<HeroMode>(
                find.ancestor(
                  of: find.byType(PlayerArtwork),
                  matching: find.byType(HeroMode),
                ),
              )
              .any((mode) => !mode.enabled),
          lyrics.value,
        );
        expect(
          find.text('Line 7').hitTestable(),
          lyrics.value ? findsOneWidget : findsNothing,
        );
      }
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(reduceMotion: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pump();
      expect(find.byType(PlayerArtwork), findsNothing);
      expect(tester.element(find.byType(ListView)), same(list));
      expect(scroll.pixels, 150);
    },
  );

  testWidgets('the fading cover keeps its animated image until it leaves', (
    tester,
  ) async {
    final folder = await tester.runAsync(() async {
      final folder = await Directory.systemTemp.createTemp('player-fade-');
      await File(
        '${folder.path}/art.gif',
      ).writeAsBytes(base64Decode(animatedCoverGif));
      return folder;
    });
    final path = '${folder!.path}/art.gif';
    addTearDown(() => folder.delete(recursive: true));
    final track = ValueNotifier(
      _item('Song').copyWith(extras: {'trackArtworkAnimation': path}),
    );
    addTearDown(track.dispose);
    final lyrics = await mountPanels(
      tester,
      MaterialMotionTier.high,
      track: track,
    );
    final animated = find.byKey(ValueKey(path));
    final image = tester.element(animated);
    lyrics.value = true;
    await tester.pump();
    expect(tester.element(animated), same(image));
    await tester.pump(const Duration(milliseconds: 40));
    expect(tester.element(animated), same(image));
    await tester.pumpAndSettle();
    expect(animated, findsNothing);
    expect(find.byType(PlayerArtwork), findsNothing);
  });

  testWidgets('a track change cannot keep the old panel in the fade', (
    tester,
  ) async {
    final track = ValueNotifier(_item('Previous'));
    addTearDown(track.dispose);
    final lyrics = await mountPanels(
      tester,
      MaterialMotionTier.high,
      track: track,
    );
    lyrics.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(PlayerArtwork), findsOneWidget);
    track.value = _item('Next');
    await tester.pump();
    expect(find.byType(PlayerArtwork), findsNothing);
    expect(find.byType(ListView), findsOneWidget);
  });

  for (final landscape in [false, true]) {
    testWidgets('Material lyrics grow as the footer folds without rebuilding '
        'the lyrics or controls (landscape: $landscape)', (tester) async {
      tester.view.physicalSize = landscape
          ? const Size(852, 393)
          : const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final metadata = PlayerMetadataController(
        sidecar: const EmptyLyricsSidecar(),
        lrcFile: const EmptyLyricsSidecar(),
        readMetadata: (_) async => const {},
      );
      final seekPreview = PlaybackSeekPreview();
      final footer = ValueNotifier<double>(72);
      addTearDown(metadata.dispose);
      addTearDown(seekPreview.dispose);
      addTearDown(footer.dispose);
      var lyricsBuilds = 0;
      const lyrics = ValueKey('lyrics');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playbackStateProvider.overrideWith((ref) => const Stream.empty()),
            playerCollectionTrackProvider.overrideWith(_track),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Column(
                children: [
                  Expanded(
                    child: MaterialPlayerLayout(
                      mediaItem: _item('First'),
                      metadata: metadata,
                      seekPreview: seekPreview,
                      colorScheme: const ColorScheme.light(),
                      showLyrics: true,
                      immersive: true,
                      compactPlayer: true,
                      landscapeLyricsArtwork: true,
                      lyricsBuilder: (_) {
                        lyricsBuilds++;
                        return const SizedBox.expand(key: lyrics);
                      },
                      onOpenQueue: () {},
                    ),
                  ),
                  ValueListenableBuilder<double>(
                    valueListenable: footer,
                    builder: (_, height, _) => SizedBox(height: height),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final before = tester.getSize(find.byKey(lyrics));
      final cover = find.byType(PlayerArtwork);
      final decodeWidths = <int?>{
        if (landscape) tester.widget<PlayerArtwork>(cover).cacheWidth,
      };
      lyricsBuilds = 0;
      final rebuilds = <Type, int>{};
      final saved = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, _) {
        final child = element.widget;
        if (child is PlayerMetadataTitle ||
            child is PlayerPlaybackControls ||
            child is PlayerCompactBar) {
          rebuilds.update(child.runtimeType, (n) => n + 1, ifAbsent: () => 1);
        }
      };
      addTearDown(() => debugOnRebuildDirtyWidget = saved);
      for (var frame = 1; frame <= 12; frame++) {
        footer.value = 72 - 6.0 * frame;
        await tester.pump(const Duration(milliseconds: 16));
        if (landscape) {
          decodeWidths.add(tester.widget<PlayerArtwork>(cover).cacheWidth);
        }
      }
      expect(tester.getSize(find.byKey(lyrics)).height, before.height + 72);
      expect(lyricsBuilds, 0);
      expect(rebuilds, isEmpty);
      if (landscape) {
        expect(decodeWidths, hasLength(1));
        expect(
          decodeWidths.single,
          greaterThanOrEqualTo(tester.getSize(cover).width),
        );
      }
    });
  }

  testWidgets('metadata and mode changes leave the player visual intact', (
    tester,
  ) async {
    final read = Completer<Map<String, dynamic>>();
    final metadata = PlayerMetadataController(
      sidecar: const EmptyLyricsSidecar(),
      lrcFile: const EmptyLyricsSidecar(),
      readMetadata: (_) => read.future,
    );
    final seekPreview = PlaybackSeekPreview();
    final playback = StreamController<PlaybackState>.broadcast();
    addTearDown(metadata.dispose);
    addTearDown(seekPreview.dispose);
    addTearDown(playback.close);
    final item = _item('First');
    final pending = metadata.load(item);
    var visualBuilds = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackStateProvider.overrideWith((ref) => playback.stream),
          playerCollectionTrackProvider.overrideWith(_track),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: MaterialPlayerLayout(
                mediaItem: item,
                metadata: metadata,
                seekPreview: seekPreview,
                colorScheme: Theme.of(context).colorScheme,
                showLyrics: true,
                lyricsBuilder: (_) {
                  visualBuilds++;
                  return const SizedBox.expand();
                },
                onOpenQueue: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final beforeMetadata = visualBuilds;
    read.complete({
      'explicit': true,
      'format': 'FLAC',
      'sample_rate': 48000,
      'bit_depth': 24,
    });
    await pending;
    await tester.pumpAndSettle();
    expect(visualBuilds, beforeMetadata);
    expect(
      tester
          .widget<ExplicitTrackTitle>(find.byType(ExplicitTrackTitle))
          .explicit,
      isTrue,
    );
    const quality = 'FLAC  ·  24-bit  ·  48 kHz';
    final qualityWidget = tester.widget<Text>(find.text(quality));

    playback.add(
      PlaybackState(
        processingState: AudioProcessingState.ready,
        updatePosition: const Duration(seconds: 45),
        shuffleMode: AudioServiceShuffleMode.all,
        repeatMode: AudioServiceRepeatMode.one,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(visualBuilds, beforeMetadata);
    expect(find.text('0:45'), findsOneWidget);
    expect(
      identical(tester.widget<Text>(find.text(quality)), qualityWidget),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('details retain their captured item when playback changes', (
    tester,
  ) async {
    final read = Completer<Map<String, dynamic>>();
    final metadata = PlayerMetadataController(
      sidecar: const EmptyLyricsSidecar(),
      lrcFile: const EmptyLyricsSidecar(),
      readMetadata: (path) => path.startsWith('content://')
          ? read.future
          : Future.value({'title': 'Second tags'}),
    );
    addTearDown(metadata.dispose);
    final first = _item('First', source: 'content://library/first.flac');
    await metadata.load(first);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showPlayerDetailsSheet(
                context,
                Theme.of(context).colorScheme,
                metadata: metadata,
                mediaItem: first,
              ),
              child: const Text('Details'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();
    expect(find.text('First'), findsOneWidget);
    await metadata.load(_item('Second'));
    read.complete({'title': 'First tags'});
    await tester.pumpAndSettle();
    expect(find.text('First tags'), findsOneWidget);
    expect(find.text('Second tags'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('footer opens the queue upwards and dismisses downwards', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    var queueOpens = 0;
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const SizedBox()),
    );
    navigator.currentState!.push(_FooterRoute(() => queueOpens++));
    await tester.pumpAndSettle();
    final footer = find.byKey(const ValueKey('gesture-player'));
    await tester.fling(footer, const Offset(0, -80), 600);
    await tester.pumpAndSettle();
    expect(queueOpens, 1);
    expect(footer, findsOneWidget);
    await tester.fling(footer, const Offset(0, 240), 1000);
    await tester.pumpAndSettle();
    expect(queueOpens, 1);
    expect(footer, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a short mouse flick down through the footer closes the player', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const SizedBox()),
    );
    navigator.currentState!.push(_FooterRoute(() => fail('Unexpected queue')));
    await tester.pumpAndSettle();
    final footer = find.byKey(const ValueKey('gesture-player'));
    final mouse = await tester.startGesture(
      tester.getCenter(footer),
      kind: PointerDeviceKind.mouse,
    );
    for (final i in [1, 2, 3, 4]) {
      await mouse.moveBy(
        const Offset(0, 3),
        timeStamp: Duration(milliseconds: i * 3),
      );
    }
    await mouse.up(timeStamp: const Duration(milliseconds: 13));
    await tester.pumpAndSettle();
    expect(footer, findsNothing);
  });

  testWidgets('a cancelled child swipe leaves the other finger in control', (
    tester,
  ) async {
    var opened = 0;
    var moved = 0.0;
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerQueueSwipeRegion(
          onOpenQueue: () => opened++,
          child: Column(
            children: [
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragUpdate: (d) => moved += d.primaryDelta!,
                ),
              ),
              const Spacer(),
            ],
          ),
        ),
      ),
    );
    final slider = await tester.startGesture(const Offset(90, 100));
    await slider.moveBy(const Offset(60, 0));
    await slider.moveBy(const Offset(10, 0));
    expect(moved, greaterThan(0));
    final foot = await tester.startGesture(const Offset(200, 500));
    await foot.moveBy(const Offset(0, -60));
    await slider.cancel();
    await foot.moveBy(const Offset(0, -60));
    await foot.up();
    await tester.pumpAndSettle();
    expect(opened, 1);
  });

  testWidgets('only one finger can fold or dismiss the player across regions', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    final stage = UpNextStage(tester);
    addTearDown(stage.dispose);
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const SizedBox()),
    );
    const cover = ValueKey('gesture-cover');
    const footer = ValueKey('gesture-footer');
    final player = NowPlayingRoute(
      child: UpNextScope(
        stage: stage,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Expanded(
              child: PlayerArtworkDragRegion(
                child: ColoredBox(key: cover, color: Colors.black),
              ),
            ),
            Expanded(
              child: PlayerQueueSwipeRegion(
                onOpenQueue: () => fail('The queue folds here'),
                child: const ColoredBox(key: footer, color: Colors.blue),
              ),
            ),
          ],
        ),
      ),
    );
    navigator.currentState!.push(player);
    await tester.pumpAndSettle();
    for (final cancel in [false, true]) {
      final one = await tester.startGesture(
        tester.getCenter(find.byKey(footer)),
      );
      final two = await tester.startGesture(
        tester.getCenter(find.byKey(cover)),
      );
      final shortPull = Offset(0, -.28 * stage.travel);
      await one.moveBy(shortPull);
      await tester.pump();
      expect(stage.fold, closeTo(.28, .01));
      await two.moveBy(shortPull);
      await tester.pump();
      if (cancel) {
        await two.cancel();
      } else {
        await two.up();
      }
      await tester.pump();
      expect(stage.pulling, isTrue);
      expect(stage.fold, closeTo(.28, .01));
      expect(stage.opened.value, isFalse);
      await one.moveBy(shortPull);
      await tester.pump();
      expect(stage.opened.value, isTrue);
      await one.cancel();
      await tester.pumpAndSettle();
      expect(stage.fold, 0);
    }
    // Once released, the other region can drive a fresh drag normally.
    await tester.drag(find.byKey(cover), const Offset(0, -280));
    await tester.pumpAndSettle();
    expect(stage.covers.value, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('an interrupted footer swipe never opens or closes a page', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    var queueOpens = 0;
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const SizedBox()),
    );
    final player = _FooterRoute(() => queueOpens++);
    navigator.currentState!.push(player);
    await tester.pumpAndSettle();
    final footer = find.byKey(const ValueKey('gesture-player'));
    for (final direction in [-1.0, 1.0]) {
      final finger = await tester.startGesture(tester.getCenter(footer));
      await finger.moveBy(Offset(0, direction * 40));
      await tester.pump();
      await finger.moveBy(Offset(0, direction * 210));
      await tester.pump();
      await finger.cancel();
      await tester.pumpAndSettle();
      expect(queueOpens, 0);
      expect(footer, findsOneWidget);
      expect(player.animation!.value, 1);
    }
    await tester.drag(footer, const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(queueOpens, 1);
  });
}
