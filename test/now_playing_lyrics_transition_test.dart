import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:clock/clock.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart'
    show
        RenderParagraph,
        RenderRepaintBoundary,
        ShaderMaskLayer,
        debugOnProfilePaint;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/components/progress_indicators/components/m3e_linear_progress_painter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/player_motion_artwork_provider.dart';
import 'package:mornye/providers/player_artwork_video_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/transcript_provider.dart';
import 'package:mornye/services/link/features/link_phone_client.dart'
    show linkPhoneClientProvider;
import 'package:mornye/services/motion_artwork_store.dart';
import 'package:mornye/services/network_metadata_service.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/remote_playback.dart';
import 'package:video_player/video_player.dart';
import 'package:mornye/screens/now_playing_screen.dart';
import 'package:mornye/screens/lyrics_share_screen.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/audio_output_button.dart';
import 'package:mornye/widgets/cover_viewer.dart';
import 'package:mornye/widgets/link/link_devices_sheet.dart'
    show LinkDevicesButton;
import 'package:mornye/widgets/expressive_icon_button.dart';
import 'package:mornye/widgets/expressive_playback_transport.dart';
import 'package:mornye/widgets/expressive_seek_track.dart';
import 'package:mornye/widgets/player_volume_control.dart';
import 'package:mornye/widgets/lyric_blur.dart';
import 'package:mornye/widgets/lyric_gap_indicator.dart';
import 'package:mornye/widgets/mornye_player_queue.dart';
import 'package:mornye/widgets/mornye_playback_button.dart';
import 'package:mornye/widgets/mornye_playback_time.dart';
import 'package:mornye/widgets/mornye_player_actions_sheet.dart';
import 'package:mornye/widgets/mornye_player_favorite_button.dart';
import 'package:mornye/widgets/mornye_player_details_sheet.dart';
import 'package:mornye/widgets/mornye_metadata_row.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_cover_glow.dart';
import 'package:mornye/widgets/mornye_motion_glow.dart';
import 'package:mornye/widgets/mornye_player_background.dart';
import 'package:mornye/widgets/mornye_player_artwork.dart';
import 'package:mornye/widgets/mornye_artwork_contrast.dart';
import 'package:mornye/widgets/mini_player.dart';
import 'package:mornye/widgets/mornye_landscape_player.dart';
import 'package:mornye/widgets/material_player_layout.dart';
import 'package:mornye/widgets/material_player_backdrop.dart';
import 'package:mornye/widgets/mornye_player_layout.dart';
import 'package:mornye/widgets/overflow_marquee.dart';
import 'package:mornye/widgets/player_compact_bar.dart';
import 'package:mornye/widgets/player_gesture_regions.dart';
import 'package:mornye/widgets/player_lyric_preview.dart';
import 'package:mornye/widgets/lyrics_accessibility.dart';
import 'package:mornye/widgets/lyrics_options_button.dart';
import 'package:mornye/widgets/player_lyrics.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_kinds/player_transcript.dart';
import 'package:mornye/widgets/player_length_clock.dart';
import 'package:mornye/widgets/player_lyrics_controls.dart';
import 'package:mornye/widgets/player_next_artwork_prewarmer.dart';
import 'package:mornye/widgets/player_lyrics_section.dart';
import 'package:mornye/widgets/player_metadata_title.dart';
import 'package:mornye/widgets/player_playback_controls.dart';
import 'package:mornye/widgets/playback_seek_slider.dart';
import 'package:mornye/widgets/playback_tempo_sheet.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/playlist_pocket/playlist_pocket_sheet.dart';
import 'package:mornye/widgets/sleep_timer/sleep_timer_pill.dart';
import 'package:mornye/widgets/top_bar_frost.dart';
import 'package:mornye/widgets/up_next/up_next_page.dart';

import 'support/app_icon_finder.dart';
import 'support/link_fakes.dart';
import 'support/menu_flow.dart' show backButton, openSurfaces, turnPage;
import 'support/player_surface.dart';
import 'support/pump_frames.dart';
import 'support/tooltip_finder.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const backendChannel = MethodChannel('com.zarz.mornye/backend');
  const secureStorageChannel = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  late StreamController<MediaItem?> mediaItems;
  late List<double> volumeWrites;
  late List<String> videoRequests;
  late Map<String, dynamic> metadataOverrides;
  late List<String> metadataReads;
  late List<({String? raw, Completer<ParsedLyrics> completion})> lyricsRequests;

  // Made in a test's fake time, their queues would stop with that test.
  setUpAll(() {
    NetworkStorageService.instance;
    NetworkMetadataService.instance;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    mediaItems = StreamController<MediaItem?>.broadcast();
    volumeWrites = [];
    videoRequests = [];
    metadataOverrides = {};
    metadataReads = [];
    lyricsRequests = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, (_) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(backendChannel, (call) async {
          if (call.method == 'setScreenAwake') return null;
          if (call.method == 'runNativeDataJob') {
            final arguments = (call.arguments as Map).cast<String, dynamic>();
            final request =
                jsonDecode(arguments['request_json'] as String) as Map;
            expect(request['operation'], 'parse_lyrics');
            final raw = utf8.decode(arguments['bytes'] as List<int>);
            return jsonEncode(_lyricsDto(LyricsParser.parse(raw)));
          }
          if (call.method != 'readFileMetadata') {
            fail('Unexpected platform call: ${call.method}');
          }
          final arguments = (call.arguments as Map).cast<String, dynamic>();
          final path = arguments['file_path']?.toString() ?? '';
          metadataReads.add(path);
          final lyrics = path.endsWith('/timed.flac')
              ? '''<tt xmlns="http://www.w3.org/ns/ttml"><body><div><p begin="00:00.000" end="00:02.000"><span begin="00:00.000">Short</span></p></div></body></tt>'''
              : path.endsWith('/many.flac')
              ? '[00:00.00]First line\n[00:02.00]Second line\n[00:04.00]Third line\n[00:06.00]Fourth line'
              : path.endsWith('/second.flac')
              ? '[00:01.00]Second lyric'
              : '[00:01.00]First lyric';
          return jsonEncode({
            'title': path.endsWith('/second.flac') ? 'Second' : 'First',
            'lyrics': lyrics,
            ...metadataOverrides,
          });
        });
  });

  tearDown(() async {
    await mediaItems.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(backendChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, null);
  });

  MediaItem item(String id) => MediaItem(
    id: id,
    title: id == 'first' ? 'First' : 'Second',
    artist: 'Artist',
    album: 'Album',
    duration: const Duration(minutes: 3),
    extras: {'source': 'content://library/$id.flac'},
  );

  Rect seekTrackBounds(WidgetTester tester) {
    final track = find.descendant(
      of: find.descendant(
        of: find.byType(PlaybackSeekSlider),
        matching: find.byType(Slider),
      ),
      matching: find.byWidgetPredicate(
        (widget) => widget is LeafRenderObjectWidget,
      ),
    );
    final box = tester.renderObject<RenderBox>(track);
    final theme = SliderTheme.of(tester.element(track));
    final rect = theme.trackShape!.getPreferredRect(
      parentBox: box,
      sliderTheme: theme,
      isEnabled: true,
    );
    return Rect.fromPoints(
      box.localToGlobal(rect.topLeft),
      box.localToGlobal(rect.bottomRight),
    );
  }

  NowPlayingScreen playerScreen() => NowPlayingScreen(
    metadataControllerFactory: () => PlayerMetadataController(
      parseLyrics: (raw) {
        final completion = Completer<ParsedLyrics>();
        lyricsRequests.add((raw: raw, completion: completion));
        return completion.future;
      },
    ),
  );

  Future<void> pumpNowPlaying(
    WidgetTester tester, {
    ThemeData? theme,
    Size size = const Size(1080, 1920),
    PlaybackState? playback,
    Stream<PlaybackState>? playbackEvents,
    Stream<bool>? accessibilityService,
    Widget Function(Widget)? wrapPlayer,
    MotionArtwork? motionArtwork,
    MotionArtwork? Function(PlayerArtworkAlbum album)? motionArtworkOf,
    MusicPlayerController? controller,
    List<MediaItem> queue = const [],
    RemotePlayback? remote,
    bool? liquidGlass,
    bool? blur,
    bool paired = false,
    List<MediaChapter> chapters = const [],
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          if (accessibilityService != null)
            lyricsAccessibilityServiceProvider.overrideWith(
              (ref) => accessibilityService,
            ),
          transcriptProvider.overrideWith(
            (ref, item) async => LyricsParser.parse(
              '[00:00.00]On the platform\n[00:12.50]The train arrives',
            ),
          ),
          translatedTranscriptProvider.overrideWith(
            (ref, request) async => null,
          ),
          speechModelInstalledProvider.overrideWith((ref) async => false),
          if (controller != null)
            musicPlayerControllerProvider.overrideWithValue(controller),
          if (chapters.isNotEmpty)
            playerChaptersProvider.overrideWithValue(chapters),
          if (remote != null)
            activeRemotePlaybackProvider.overrideWithValue(remote),
          if (paired)
            linkPhoneClientProvider.overrideWithValue(FakeLinkClient()),
          if (liquidGlass != null)
            deviceSupportsLiquidGlassProvider.overrideWithValue(liquidGlass),
          if (blur != null) backdropBlurEnabledProvider.overrideWithValue(blur),
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => mediaItems.stream,
          ),
          playerMotionArtworkProvider.overrideWith(
            (ref, album) async => motionArtworkOf?.call(album) ?? motionArtwork,
          ),
          playerArtworkVideoProvider.overrideWith((ref, source) {
            videoRequests.add(source);
            return Completer<VideoPlayerController>().future;
          }),
          playerCollectionTrackProvider.overrideWith(
            (ref, item) async => Track(
              id: item.id,
              name: item.title,
              artistName: item.artist ?? '',
              albumName: item.album ?? '',
              duration: item.duration?.inSeconds ?? 0,
              source: 'local',
            ),
          ),
          libraryCollectionsProvider.overrideWith(_TestCollections.new),
          playbackStateProvider.overrideWith(
            (ref) =>
                playbackEvents ??
                (playback == null
                    ? const Stream.empty()
                    : Stream.value(playback)),
          ),
          playQueueProvider.overrideWith((ref) => Stream.value(queue)),
          systemVolumeProvider.overrideWith((ref) => Stream.value(0.5)),
          systemVolumeWriterProvider.overrideWith(
            (ref) =>
                (value) async => volumeWrites.add(value),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: theme,
          home: wrapPlayer?.call(playerScreen()) ?? playerScreen(),
        ),
      ),
    );
  }

  Future<void> completeLyrics(WidgetTester tester) async {
    await tester.pump();
    // Start the actual encode/native DTO/hydration pipeline in the real async
    // zone: futures started under FakeAsync cannot finish isolate messages.
    while (lyricsRequests.isNotEmpty) {
      final pending = List.of(lyricsRequests);
      lyricsRequests.clear();
      await tester.runAsync(() async {
        for (final request in pending) {
          try {
            request.completion.complete(
              await LyricsParser.parseAsyncNative(request.raw),
            );
          } catch (error, stack) {
            request.completion.completeError(error, stack);
          }
        }
      });
      await tester.pump();
    }
  }

  Future<int> settlePlayer(
    WidgetTester tester, [
    Duration duration = const Duration(milliseconds: 100),
  ]) async {
    final deadline = tester.binding.clock.fromNowBy(
      const Duration(minutes: 10),
    );
    var frames = 0;
    do {
      if (tester.binding.clock.now().isAfter(deadline)) {
        fail('Player animations did not settle');
      }
      // A track change may start another metadata read during a later frame.
      await completeLyrics(tester);
      await tester.pump(duration);
      frames++;
    } while (tester.binding.hasScheduledFrame || lyricsRequests.isNotEmpty);
    return frames;
  }

  testWidgets('Mornye timestamps advance between native position reports', (
    tester,
  ) async {
    final states = StreamController<PlaybackState>();
    addTearDown(states.close);
    await withClock(Clock(tester.binding.clock.now), () async {
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        playbackEvents: states.stream,
      );
      mediaItems.add(item('first'));
      states.add(
        PlaybackState(
          processingState: AudioProcessingState.ready,
          updatePosition: const Duration(seconds: 10),
        ),
      );
      await settlePlayer(tester);
      states.add(
        PlaybackState(
          playing: true,
          processingState: AudioProcessingState.ready,
          updatePosition: const Duration(milliseconds: 10200),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      final elapsed = find.byKey(const ValueKey('elapsed:first'));
      expect(tester.widget<MornyePlaybackTime>(elapsed).seconds, 11);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.widget<MornyePlaybackTime>(elapsed).seconds, 12);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  for (final mornye in [false, true]) {
    for (final size in [const Size(390, 844), const Size(844, 390)]) {
      testWidgets('spoken transcript opens from Now Playing ($mornye, $size)', (
        tester,
      ) async {
        await pumpNowPlaying(
          tester,
          size: size,
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        );
        mediaItems.add(
          item('first').copyWith(
            extras: const {
              'source': '/books/part.m4b',
              'kind': 'book',
              'collectionId': 'book',
            },
          ),
        );
        await settlePlayer(tester);
        // Material portrait keeps the lyrics toggle's pill for transcripts.
        final pill = !mornye && size.width < size.height;
        Color? fill() => tester
            .widget<ExpressiveIconButton>(
              find.byKey(const ValueKey('material-transcript-toggle')),
            )
            .backgroundColor;
        final closedFill = pill ? fill() : null;
        if (pill) {
          expect(closedFill, isNotNull);
          // Chapter skips at the transport's ends are pills too.
          for (final key in ['spoken-previous', 'spoken-next']) {
            expect(
              tester
                  .widget<ExpressiveIconButton>(find.byKey(ValueKey(key)))
                  .backgroundColor,
              isNotNull,
            );
          }
        }
        await tester.tap(findByTooltip('Transcript').first);
        await settlePlayer(tester);
        if (pill) {
          expect(fill(), isNotNull);
          expect(fill(), isNot(closedFill));
        }
        expect(find.byType(PlayerTranscript), findsOneWidget);
        expect(find.byType(SyncedLyricsView), findsOneWidget);
        expect(find.byType(PlayerLyricsSection), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets(
      'late duration refreshes the open player without reopening ($mornye)',
      (tester) async {
        await pumpNowPlaying(
          tester,
          theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
          playback: PlaybackState(
            processingState: AudioProcessingState.ready,
            updatePosition: const Duration(seconds: 30),
          ),
          wrapPlayer: (player) => Column(
            children: [
              Expanded(child: player),
              const HeroMode(enabled: false, child: MiniPlayer()),
            ],
          ),
        );
        final initial = item('first').copyWith(duration: Duration.zero);
        mediaItems.add(initial);
        await settlePlayer(tester);
        final originalState = tester.state(find.byType(NowPlayingScreen));
        final beforeSeek = tester.getRect(find.byType(PlaybackSeekSlider));
        expect(
          tester
              .widget<PlaybackSeekSlider>(find.byType(PlaybackSeekSlider))
              .duration,
          Duration.zero,
        );
        double miniProgress() => tester
            .widgetList<CustomPaint>(
              find.descendant(
                of: find.byType(MiniPlayer),
                matching: find.byType(CustomPaint),
              ),
            )
            .map(
              (paint) => switch (paint.painter) {
                final MiniPlayerPhasePainter wave => wave.painterAt(
                  wave.phase.value,
                ),
                final painter => painter,
              },
            )
            .whereType<M3ELinearProgressPainter>()
            .single
            .value!;
        if (!mornye) expect(miniProgress(), 0);
        final readsBefore = metadataReads.length;

        mediaItems.add(initial.copyWith(duration: const Duration(minutes: 3)));
        await settlePlayer(tester);
        expect(
          tester.state(find.byType(NowPlayingScreen)),
          same(originalState),
        );
        expect(
          tester
              .widget<PlaybackSeekSlider>(find.byType(PlaybackSeekSlider))
              .duration,
          const Duration(minutes: 3),
        );
        if (!mornye) {
          expect(miniProgress(), closeTo(1 / 6, 0.001));
          // Learning the duration must not move a seek bar under the finger.
          expect(tester.getRect(find.byType(PlaybackSeekSlider)), beforeSeek);
        }
        expect(metadataReads.length, readsBefore);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Material track titles never overlap during rapid skips', (
    tester,
  ) async {
    await pumpNowPlaying(tester);
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    mediaItems.add(item('second'));
    await tester.pump();
    var sawOutgoingTitle = false;
    var visible = 0;
    for (var frame = 0; frame < 60; frame++) {
      if (frame == 7) mediaItems.add(item('third'));
      await tester.pump(const Duration(milliseconds: 16));
      final titles = find.descendant(
        of: find.byType(MaterialPlayerLayout),
        matching: find.byType(PlayerMetadataTitle),
      );
      expect(titles, findsAtLeast(1));
      sawOutgoingTitle |= titles.evaluate().length > 1;
      visible = 0;
      for (final title in titles.evaluate()) {
        var opacity = 1.0;
        title.visitAncestorElements((element) {
          final widget = element.widget;
          if (widget is FadeTransition) opacity *= widget.opacity.value;
          if (widget is Opacity) opacity *= widget.opacity;
          return true;
        });
        if (opacity > 0.01) visible++;
      }
      expect(visible, lessThanOrEqualTo(1), reason: 'frame $frame');
    }
    expect(sawOutgoingTitle, isTrue);
    expect(visible, 1);
    await settlePlayer(tester);
    expect(tester.takeException(), isNull);
  });

  for (final (size, textScale) in [
    (const Size(844, 390), 1.0),
    (const Size(720, 320), 1.0),
    (const Size(640, 360), 1.0),
    (const Size(1280, 720), 1.6),
  ]) {
    testWidgets('Material landscape offers artwork beside lyrics at $size '
        'with text scale $textScale', (tester) async {
      await pumpNowPlaying(
        tester,
        theme: AppTheme.light(),
        size: size,
        wrapPlayer: (player) => Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: player,
          ),
        ),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NowPlayingScreen)),
      );
      container.read(settingsProvider.notifier).setLandscapeLyricsArtwork(true);
      await settlePlayer(tester);
      final layout = find.byKey(
        const ValueKey('material-landscape-artwork-lyrics'),
      );
      final artwork = find.descendant(
        of: layout,
        matching: find.byType(PlayerArtwork),
      );
      final coverHero = find.ancestor(of: artwork, matching: find.byType(Hero));
      final artworkBounds = tester.getRect(coverHero);
      final artworkState = tester.renderObject(artwork);
      final lyricsToggle = find.byKey(const ValueKey('material-lyrics-toggle'));
      await tester.tap(lyricsToggle);
      await settlePlayer(tester);
      expect(layout, findsOneWidget);
      expect(find.byType(PlayerMetadataTitle), findsOneWidget);
      expect(find.byType(PlayerPlaybackControls), findsNothing);
      expect(artwork, findsOneWidget);
      expect(tester.getRect(coverHero), artworkBounds);
      expect(tester.renderObject(artwork), same(artworkState));
      expect(artworkBounds.shortestSide, greaterThan(96));
      expect(
        tester.getRect(artwork).center.dx,
        lessThan(tester.getRect(find.byType(SyncedLyricsView)).center.dx),
      );
      expect(
        tester.getRect(find.byType(PlayerMetadataTitle)).center.dx,
        greaterThan(artworkBounds.center.dx),
      );
      expect(tester.takeException(), isNull);

      await tester.tap(lyricsToggle);
      await settlePlayer(tester);
      expect(find.byType(PlayerPlaybackControls), findsOneWidget);
      expect(find.byType(SyncedLyricsView), findsNothing);
      expect(tester.getRect(coverHero), artworkBounds);
      expect(tester.renderObject(artwork), same(artworkState));
      await tester.tap(lyricsToggle);
      await settlePlayer(tester);

      tester.view.physicalSize = Size(size.height, size.width);
      await settlePlayer(tester);
      expect(layout, findsNothing);
      expect(find.byType(PlayerMetadataTitle), findsOneWidget);
      tester.view.physicalSize = size;
      await settlePlayer(tester);
      expect(layout, findsOneWidget);

      container
          .read(settingsProvider.notifier)
          .setLandscapeLyricsArtwork(false);
      await settlePlayer(tester);
      expect(layout, findsNothing);
      expect(find.byType(PlayerMetadataTitle), findsOneWidget);
      expect(find.byType(SyncedLyricsView), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (fading, moved) in [
    (false, true),
    (true, true),
    (false, false),
    (true, false),
  ]) {
    testWidgets(
      'a held Material seek cannot move the next song (fading: $fading, moved: $moved)',
      (tester) async {
        final controller = _SeekController();
        await pumpNowPlaying(
          tester,
          theme: AppTheme.light(),
          size: fading ? const Size(844, 390) : const Size(393, 852),
          controller: controller,
        );
        mediaItems.add(item('first'));
        await settlePlayer(tester);
        final container = ProviderScope.containerOf(
          tester.element(find.byType(NowPlayingScreen)),
        );
        if (fading) {
          container
              .read(settingsProvider.notifier)
              .setLandscapeLyricsArtwork(true);
          await settlePlayer(tester);
        }

        final seek = find.byType(PlaybackSeekSlider);
        final preview = tester.widget<PlaybackSeekSlider>(seek).preview!;
        final drag = await tester.startGesture(tester.getCenter(seek));
        if (moved) await drag.moveBy(const Offset(64, 0));
        await tester.pump();
        if (moved) {
          expect(preview.value, greaterThan(const Duration(minutes: 1)));
        }
        final toggle = find.byKey(const ValueKey('material-lyrics-toggle'));
        if (fading) {
          await tester.tap(toggle);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 32));
          expect(seek.hitTestable(), findsNothing);
        }
        mediaItems.add(item('second'));
        // The song can change before the next frame replaces its controls.
        if (fading) {
          await tester.pump();
        } else {
          await tester.idle();
        }
        expect(container.read(currentMediaItemProvider).value?.id, 'second');
        if (!moved) {
          // Returning to the first song cannot revive its old touch.
          mediaItems.add(item('first'));
          await tester.idle();
          expect(container.read(currentMediaItemProvider).value?.id, 'first');
        }
        expect(preview.value, isNull);
        final updates = <Duration?>[];
        preview.addListener(() => updates.add(preview.value));
        await drag.up();
        await settlePlayer(tester);
        expect(controller.seeks, isEmpty);
        expect(updates, isEmpty);

        if (fading) {
          await tester.tap(toggle);
          await settlePlayer(tester);
        }
        await tester.tap(seek);
        expect(controller.seeks, hasLength(1));
        controller.completions.single.complete();
        await settlePlayer(tester);
        expect(preview.value, isNull);
      },
    );
  }

  for (final (size, kept) in [
    (const Size(430, 932), true),
    (const Size(320, 568), false),
  ]) {
    testWidgets('Material portrait keeps an empty Playing on row while a '
        'computer is paired ($size)', (tester) async {
      await pumpNowPlaying(
        tester,
        theme: AppTheme.light(),
        size: size,
        paired: true,
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      expect(find.byKey(const ValueKey('link-playing-on')), findsNothing);
      final row = find.byKey(const ValueKey('link-playing-on-row'));
      if (kept) {
        expect(tester.getSize(row).height, 36);
      } else {
        expect(row, findsNothing);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the Material phone footer fits a narrow window', (tester) async {
    // A 360 dp phone at the largest Interface size lays out in 277 dp.
    await pumpNowPlaying(
      tester,
      theme: AppTheme.dark(),
      size: const Size(277, 600),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    expect(tester.takeException(), isNull);
    final lyrics = tester.getRect(
      find.byKey(const ValueKey('material-lyrics-toggle')),
    );
    final output = tester.getRect(find.byType(AudioOutputButton));
    expect(lyrics.width, greaterThanOrEqualTo(48));
    expect(lyrics.left, greaterThanOrEqualTo(0));
    expect(output.right, lessThanOrEqualTo(277));
    final modes = tester.getRect(find.byType(PlayerPlaybackModeToolbar));
    expect(modes.left - lyrics.right, greaterThanOrEqualTo(8));
    expect(output.left - modes.right, greaterThanOrEqualTo(8));
  });

  // A 393 and a 360 dp phone at the largest Interface size, then a split
  // screen half too short for the row.
  for (final (size, kept) in [
    (const Size(302, 655), true),
    (const Size(277, 600), true),
    (const Size(277, 500), false),
  ]) {
    testWidgets('a Material phone at $size keeps the volume row: $kept', (
      tester,
    ) async {
      await pumpNowPlaying(tester, theme: AppTheme.dark(), size: size);
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      expect(tester.takeException(), isNull);
      expect(
        find.byType(PlayerVolumeControl),
        kept ? findsOneWidget : findsNothing,
      );
      final lowest = tester.getRect(
        kept
            ? find.byType(PlayerVolumeControl)
            : find.byType(PlayerPlaybackControls),
      );
      expect(
        lowest.bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(AudioOutputButton)).top),
      );
    });
  }

  // Around the height where the column stops fitting the full player, with
  // and without a status bar and gesture bar taking their part.
  for (final height in [479.0, 480.0, 490.0, 500.0, 520.0, 540.0]) {
    for (final insets in [false, true]) {
      testWidgets('a Material phone ${height.toInt()} dp tall fits its player '
          '(insets: $insets)', (tester) async {
        if (insets) {
          tester.view.padding = const FakeViewPadding(top: 40, bottom: 24);
          tester.view.viewPadding = const FakeViewPadding(top: 40, bottom: 24);
          addTearDown(tester.view.resetPadding);
          addTearDown(tester.view.resetViewPadding);
        }
        await pumpNowPlaying(
          tester,
          theme: AppTheme.dark(),
          size: Size(277, height),
        );
        mediaItems.add(
          item('first').copyWith(
            title: 'A longer track title that needs more than one line',
          ),
        );
        await settlePlayer(tester);
        expect(tester.takeException(), isNull);
        final play = findByTooltip('Play');
        expect(play.hitTestable(), findsOneWidget);
        expect(tester.getRect(play).bottom, lessThanOrEqualTo(height));
        // The times keep one line each, never a digit per line.
        final times = find.descendant(
          of: find.byType(PlayerCompactBar),
          matching: find.textContaining(RegExp(r'^\d+:\d\d$')),
        );
        for (final time in times.evaluate()) {
          final rect = tester.getRect(find.byWidget(time.widget));
          expect(rect.height, lessThan(24));
          // Under the timeline with air before the transport, as in the
          // full player.
          final transport = find.descendant(
            of: find.byType(PlayerCompactBar),
            matching: play,
          );
          if (transport.evaluate().isNotEmpty) {
            final gap = tester.getRect(transport).top - rect.bottom;
            if (gap >= 0) expect(gap, greaterThanOrEqualTo(8));
          }
        }
      });
    }
  }

  testWidgets('a Material phone without a paired computer keeps no Playing on '
      'row', (tester) async {
    await pumpNowPlaying(
      tester,
      theme: AppTheme.light(),
      size: const Size(430, 932),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    expect(find.byKey(const ValueKey('link-playing-on-row')), findsNothing);
    expect(find.text('Playing on Studio PC'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final (size, kept) in [
    (const Size(430, 932), true),
    (const Size(360, 700), false),
  ]) {
    testWidgets('Mornye portrait keeps an empty Playing on row ($size)', (
      tester,
    ) async {
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        size: size,
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      final row = find.byKey(const ValueKey('link-playing-on-row'));
      if (kept) {
        expect(tester.getSize(row).height, 36);
      } else {
        expect(row, findsNothing);
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final mornye in [true, false]) {
    final style = mornye ? 'Mornye' : 'Material';
    final theme = mornye
        ? MornyeTheme.build(Brightness.dark)
        : AppTheme.light();
    // An offline copy names its source without loading the network storage
    // singleton, which would stay tied to this test's fake clock.
    MediaItem streamed() => item('first').copyWith(
      extras: {
        'source': '/music/first.flac',
        'originSource': 'network://nas/first.flac',
      },
    );
    final source = find.text('Playing from this device');
    final row = find.byKey(const ValueKey('link-playing-on-row'));

    testWidgets('the song source has its row on Mornye and stays off a '
        'Material phone ($style)', (tester) async {
      await pumpNowPlaying(tester, theme: theme, size: const Size(412, 915));
      mediaItems.add(streamed());
      await settlePlayer(tester);
      if (mornye) {
        expect(source, findsOneWidget);
        expect(find.descendant(of: row, matching: source), findsOneWidget);
        expect(tester.getSize(row).height, 36);
      } else {
        // A Material phone keeps it off its face and keeps no row: the
        // Audio info sheet names it (player_quality_badge_test).
        expect(source, findsNothing);
        expect(row, findsNothing);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('a computer that plays replaces the song source ($style)', (
      tester,
    ) async {
      await pumpNowPlaying(
        tester,
        theme: theme,
        size: const Size(412, 915),
        remote: _TestRemote(),
      );
      mediaItems.add(streamed());
      await settlePlayer(tester);
      expect(source, findsNothing);
      expect(find.byKey(const ValueKey('link-playing-on')), findsOneWidget);
    });

    testWidgets('landscape keeps the song source in the header ($style)', (
      tester,
    ) async {
      await pumpNowPlaying(tester, theme: theme, size: const Size(852, 393));
      mediaItems.add(streamed());
      await settlePlayer(tester);
      expect(row, findsNothing);
      expect(source, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final size in const [Size(852, 393), Size(640, 320)]) {
      testWidgets('a phone on its side shows the whole transport without '
          'scrolling (${size.width.toInt()} wide, $style)', (tester) async {
        await pumpNowPlaying(tester, theme: theme, size: size);
        mediaItems.add(item('first'));
        await settlePlayer(tester);
        final controls = find.byType(PlayerPlaybackControls);
        expect(controls, findsOneWidget);
        expect(
          find.ancestor(of: controls, matching: find.byType(Scrollable)),
          findsNothing,
        );
        // Material leaves the volume to the hardware buttons here; Mornye
        // keeps its row only where the transport stays near full size.
        final volume = find.byType(PlayerVolumeControl);
        expect(
          volume,
          mornye && size.height > 320 ? findsOneWidget : findsNothing,
        );
        // Scaled to the pane: over the row of actions, not cut by it.
        final lowest = tester.getRect(
          volume.evaluate().isEmpty ? controls : volume,
        );
        expect(tester.getRect(controls).top, greaterThanOrEqualTo(0));
        expect(
          lowest.bottom,
          lessThanOrEqualTo(tester.getRect(find.byType(AudioOutputButton)).top),
        );
        expect(tester.takeException(), isNull);
      });
    }

    if (!mornye) {
      for (final size in const [
        Size(1280, 800),
        Size(800, 1280),
        Size(852, 393),
        Size(640, 320),
      ]) {
        testWidgets('the transport ends under the times and the title '
            '(${size.width.toInt()} wide)', (tester) async {
          await pumpNowPlaying(tester, theme: theme, size: size);
          mediaItems.add(item('first'));
          await settlePlayer(tester);
          final buttons = find.descendant(
            of: find.byType(ExpressivePlaybackTransport),
            matching: find.byType(IconButton),
          );
          expect(buttons, findsNWidgets(3));
          final previous = tester.getRect(buttons.first);
          final next = tester.getRect(buttons.last);
          expect(
            previous.left,
            closeTo(tester.getRect(find.text('0:00')).left, 0.01),
          );
          expect(
            previous.left,
            closeTo(
              tester.getRect(find.byType(PlayerMetadataTitle)).left,
              0.01,
            ),
          );
          expect(
            next.right,
            closeTo(tester.getRect(find.byType(PlayerLengthClock)).right, 0.01),
          );
          expect(previous.width, closeTo(next.width, 0.01));
          // It keeps off the footer, also where the pane is scaled to fit.
          expect(
            tester.getRect(find.byType(AudioOutputButton)).top - next.bottom,
            greaterThan(8),
          );
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('portrait stays put while a computer takes over '
        '(${mornye ? 'Mornye' : 'Material'})', (tester) async {
      Future<({Rect title, Rect toolbar})> measure(
        RemotePlayback? remote,
      ) async {
        await pumpNowPlaying(
          tester,
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
          size: const Size(412, 915),
          remote: remote,
          paired: true,
        );
        mediaItems.add(item('first'));
        await settlePlayer(tester);
        return (
          title: tester.getRect(find.byType(PlayerMetadataTitle).first),
          toolbar: tester.getRect(find.byType(AudioOutputButton)),
        );
      }

      final idle = await measure(null);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      final playing = await measure(_TestRemote());

      expect(find.text('Playing on Studio PC'), findsOneWidget);
      expect(playing.title, idle.title);
      expect(playing.toolbar, idle.toolbar);
      // The Material length toggle is 32 dp high. The Mornye timeline has its
      // own pair of rolling clocks.
      if (!mornye) {
        expect(tester.getSize(find.byType(PlayerLengthClock)).height, 32);
      }
      expect(915 - idle.toolbar.bottom, 36);
      // Where the title stands with a quality pill, though this file has none.
      expect(idle.title.top, closeTo(mornye ? 541 : 477, 0.5));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Material portrait Playing on row reaches into the home indicator inset',
    (tester) async {
      tester.view.padding = FakeViewPadding(top: 59, bottom: 34);
      tester.view.viewPadding = FakeViewPadding(top: 59, bottom: 34);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      await pumpNowPlaying(
        tester,
        theme: AppTheme.light(),
        size: const Size(393, 852),
        paired: true,
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      final row = tester.getRect(
        find.byKey(const ValueKey('link-playing-on-row')),
      );
      expect(row.height, 36);
      // An iPhone keeps only the indicator's strip under the empty row;
      // Android's navigation inset stays clear of it.
      expect(
        852 - row.bottom,
        defaultTargetPlatform == TargetPlatform.iOS ? 12 : 34,
      );
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('landscape artwork preference leaves a tablet held upright '
      'unchanged', (tester) async {
    await pumpNowPlaying(
      tester,
      theme: AppTheme.light(),
      size: const Size(800, 1280),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(NowPlayingScreen)),
    );
    container.read(settingsProvider.notifier).setLandscapeLyricsArtwork(true);
    await tester.tap(find.byKey(const ValueKey('material-lyrics-toggle')));
    await settlePlayer(tester);
    expect(
      find.byKey(const ValueKey('material-landscape-artwork-lyrics')),
      findsNothing,
    );
    expect(find.byType(PlayerMetadataTitle), findsOneWidget);
    expect(find.byType(SyncedLyricsView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // Foldable inner screens held upright and on their side, then a tablet
  // held upright.
  for (final (size, twoPane) in [
    (const Size(750, 832), true),
    (const Size(859, 954), true),
    (const Size(933, 704), true),
    (const Size(800, 1280), false),
  ]) {
    for (final mornye in [false, true]) {
      testWidgets('the player at $size puts the cover beside the controls: '
          '$twoPane (Mornye: $mornye)', (tester) async {
        await pumpNowPlaying(
          tester,
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
          size: size,
        );
        mediaItems.add(item('first'));
        await settlePlayer(tester);
        if (!mornye) {
          ProviderScope.containerOf(
            tester.element(find.byType(NowPlayingScreen)),
          ).read(settingsProvider.notifier).setLandscapeLyricsArtwork(true);
          await settlePlayer(tester);
        }
        expect(
          mornye
              ? find.byType(MornyeLandscapePlayer)
              : find.byKey(const ValueKey('material-landscape-artwork-lyrics')),
          twoPane ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  // A tablet on its side, one with a larger interface, then foldables.
  for (final size in const [
    Size(1067, 667),
    Size(853, 533),
    Size(859, 954),
    Size(933, 704),
  ]) {
    testWidgets('the Material cover moves over the title for the lyrics at '
        '$size and back', (tester) async {
      await pumpNowPlaying(tester, theme: AppTheme.light(), size: size);
      mediaItems.add(item('first'));
      await settlePlayer(tester);

      final slot = find.byKey(const ValueKey('material-player-cover'));
      final left = tester.getRect(slot).left;
      final artwork = find.descendant(
        of: slot,
        matching: find.byType(PlayerArtwork),
      );
      final title = find.byType(PlayerMetadataTitle);
      final toggle = find.byKey(const ValueKey('material-lyrics-toggle'));
      final rest = tester.getRect(artwork);
      final cover = tester.renderObject(artwork);
      expect(rest.center.dx, lessThan(size.width / 2));

      Future<void> turn() async {
        await tester.tap(toggle);
        for (var i = 0; i < 40; i++) {
          await completeLyrics(tester);
          await tester.pump(const Duration(milliseconds: 16));
          // The arriving cover must not cross the title's edge and jump
          // back on the last frame, in either direction.
          expect(
            tester.getRect(slot).left,
            inInclusiveRange(left - .001, size.width / 2 + 28.001),
          );
          expect(
            tester.getRect(artwork).overlaps(tester.getRect(title)),
            isFalse,
          );
        }
        await settlePlayer(tester);
      }

      await turn();
      final moved = tester.getRect(artwork);
      final words = tester.getRect(title);
      expect(tester.renderObject(artwork), same(cover));
      expect(moved.left, moreOrLessEquals(size.width / 2 + 28));
      expect(moved.bottom, lessThan(words.top));
      expect(moved.shortestSide, greaterThanOrEqualTo(120));
      expect(
        tester.getRect(find.byType(SyncedLyricsView)).right,
        lessThan(moved.left),
      );
      expect(find.byType(PlayerPlaybackControls), findsOneWidget);

      await turn();
      expect(tester.renderObject(artwork), same(cover));
      expect(tester.getRect(artwork), rectMoreOrLessEquals(rest));
      expect(find.byType(SyncedLyricsView), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the wide Material cover reuses its picture every moving frame', (
    tester,
  ) async {
    await pumpNowPlaying(
      tester,
      theme: AppTheme.light(),
      size: const Size(1067, 667),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    final artwork = find.descendant(
      of: find.byKey(const ValueKey('material-player-cover')),
      matching: find.byType(PlayerArtwork),
    );
    final toggle = find.byKey(const ValueKey('material-lyrics-toggle'));
    const tick = Duration(microseconds: 8333);
    final rest = tester.getRect(artwork);
    var builds = 0;
    for (final opening in [true, false, true]) {
      final last = tester.getRect(artwork);
      await tester.tap(toggle);
      await completeLyrics(tester);
      expect(tester.getRect(artwork), rectMoreOrLessEquals(last));
      final element = tester.element(artwork);
      debugOnRebuildDirtyWidget = (current, _) {
        if (current == element) builds++;
      };
      try {
        var previous = last;
        for (var i = 0; i < 12; i++) {
          await tester.pump(tick);
          final next = tester.getRect(artwork);
          expect(
            next.width,
            opening ? lessThan(previous.width) : greaterThan(previous.width),
          );
          expect(
            next.overlaps(tester.getRect(find.byType(PlayerMetadataTitle))),
            isFalse,
          );
          previous = next;
        }
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
    }
    expect(builds, 0);
    await settlePlayer(tester);
    await tester.tap(toggle);
    await settlePlayer(tester);
    expect(tester.getRect(artwork), rectMoreOrLessEquals(rest));
  });

  for (final size in [const Size(1067, 667), const Size(853, 533)]) {
    testWidgets(
      'the wide Material cover settles if motion is disabled mid-flight at $size',
      (tester) async {
        final reduced = ValueNotifier(false);
        addTearDown(reduced.dispose);
        await pumpNowPlaying(
          tester,
          theme: AppTheme.light(),
          size: size,
          wrapPlayer: (player) => ValueListenableBuilder(
            valueListenable: reduced,
            child: player,
            builder: (context, reduce, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
              child: child!,
            ),
          ),
        );
        mediaItems.add(item('first'));
        await settlePlayer(tester);
        final artwork = find.byKey(const ValueKey('material-player-cover'));
        final toggle = find.byKey(const ValueKey('material-lyrics-toggle'));
        final closed = tester.getRect(artwork);
        for (final opening in [true, false]) {
          await tester.tap(toggle);
          await completeLyrics(tester);
          await tester.pump(const Duration(milliseconds: 80));
          reduced.value = true;
          await tester.pump();
          final stopped = tester.getRect(artwork);
          final controls = find.byType(PlayerPlaybackControls);
          final pausedAt = tester.getRect(controls);
          await settlePlayer(tester);
          expect(stopped, rectMoreOrLessEquals(tester.getRect(artwork)));
          expect(pausedAt, rectMoreOrLessEquals(tester.getRect(controls)));
          if (opening) {
            expect(stopped.left, moreOrLessEquals(size.width / 2 + 28));
          } else {
            expect(stopped, rectMoreOrLessEquals(closed));
          }
          reduced.value = false;
          await tester.pump();
        }
      },
    );
  }

  testWidgets('a foldable held upright has one full-screen cover to fly', (
    tester,
  ) async {
    await pumpNowPlaying(
      tester,
      theme: AppTheme.light(),
      size: const Size(859, 954),
    );
    mediaItems.add(item('first'));
    ProviderScope.containerOf(
      tester.element(find.byType(NowPlayingScreen)),
    ).read(settingsProvider.notifier).setPlayerCoverStyle('fullscreen');
    await settlePlayer(tester);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Hero && widget.tag == kNowPlayingArtworkHeroTag,
      ),
      findsOneWidget,
    );
  });

  testWidgets('Material plays motion artwork only as the full-screen cover', (
    tester,
  ) async {
    await pumpNowPlaying(
      tester,
      theme: AppTheme.light(),
      size: const Size(390, 844),
      motionArtwork: const MotionArtwork('file:///cover.mp4'),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);

    final backdropArtwork = find.descendant(
      of: find.byType(MaterialPlayerBackdrop),
      matching: find.byType(MornyePlayerArtwork),
    );
    expect(backdropArtwork, findsWidgets);
    expect(
      {
        for (final artwork in tester.widgetList<MornyePlayerArtwork>(
          backdropArtwork,
        ))
          artwork.videoUrl,
      },
      {'file:///cover.mp4'},
    );
    bool videoTicking() => tester
        .widget<TickerMode>(
          find
              .ancestor(
                of: backdropArtwork.first,
                matching: find.byType(TickerMode),
              )
              .first,
        )
        .enabled;
    expect(videoTicking(), isTrue);

    // Hidden behind lyrics, the video pauses.
    await tester.tap(find.byKey(const ValueKey('material-lyrics-toggle')));
    await settlePlayer(tester);
    expect(videoTicking(), isFalse);
    await tester.tap(find.byKey(const ValueKey('material-lyrics-toggle')));
    await settlePlayer(tester);
    expect(videoTicking(), isTrue);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(NowPlayingScreen)),
    );
    container.read(settingsProvider.notifier).setPlayerCoverStyle('default');
    await settlePlayer(tester);
    expect(find.byType(MaterialPlayerBackdrop), findsNothing);
    expect(find.byType(MornyePlayerArtwork), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Material moving background goes with both cover styles', (
    tester,
  ) async {
    await pumpNowPlaying(
      tester,
      theme: AppTheme.light(),
      size: const Size(390, 844),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    final moving = find.byType(MaterialMovingBackdrop);
    expect(moving, findsNothing, reason: 'off by default');

    final settings = ProviderScope.containerOf(
      tester.element(find.byType(NowPlayingScreen)),
    ).read(settingsProvider.notifier);
    settings.setPlayerMovingBackground(true);
    await settlePlayer(tester);
    expect(
      find.descendant(
        of: find.byType(MaterialPlayerBackdrop),
        matching: moving,
      ),
      findsOneWidget,
    );

    // Behind the lyrics too.
    final lyrics = find.byKey(const ValueKey('material-lyrics-toggle'));
    await tester.tap(lyrics);
    await settlePlayer(tester);
    expect(moving, findsOneWidget);
    await tester.tap(lyrics);
    await settlePlayer(tester);

    settings.setPlayerCoverStyle('default');
    await settlePlayer(tester);
    expect(find.byType(MaterialPlayerBackdrop), findsNothing);
    expect(moving, findsOneWidget);
    expect(tester.getSize(moving), const Size(390, 844));

    settings.setPlayerMovingBackground(false);
    await settlePlayer(tester);
    expect(moving, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the open Material player readies the next song\'s colours', (
    tester,
  ) async {
    await startPlayerSurface(displayed: true);
    final palette = _RecordingPalette();
    PlayerArtworkTheme.debugPalette = palette;
    addTearDown(() => PlayerArtworkTheme.debugPalette = null);
    MediaItem covered(String id) =>
        item(id).copyWith(artUri: Uri.file('/covers/$id.png'));
    final queue = [covered('first'), covered('second'), covered('third')];
    await pumpNowPlaying(
      tester,
      theme: AppTheme.light(),
      size: const Size(390, 844),
      queue: queue,
    );
    mediaItems.add(queue[0]);
    await settlePlayer(tester);
    await tester.pump(PlayerNextArtworkPrewarmer.settle);
    bool asked(String name) =>
        palette.asked.any((source) => source.endsWith(name));
    expect(asked('second.png'), isTrue);
    expect(asked('third.png'), isFalse);

    await displayPlayerSurface(false);
    mediaItems.add(queue[1]);
    await tester.pump();
    expect(asked('third.png'), isFalse);
    await displayPlayerSurface(true);
    await settlePlayer(tester);
    expect(asked('third.png'), isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [true, false]) {
    testWidgets('the open player prepares the next song\'s animated cover '
        'only where it shows one (${mornye ? 'Mornye' : 'Material'})', (
      tester,
    ) async {
      MediaItem album(String id) => item(id).copyWith(album: id);
      final queue = [album('first'), album('second'), album('third')];
      await pumpNowPlaying(
        tester,
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        size: const Size(390, 844),
        queue: queue,
        motionArtworkOf: (album) => MotionArtwork('file:///${album.album}.mp4'),
      );
      mediaItems.add(queue[0]);
      await settlePlayer(tester);
      await tester.pump(PlayerNextArtworkPrewarmer.settle);
      await settlePlayer(tester);

      expect(videoRequests.contains('file:///second.mp4'), mornye);
      expect(videoRequests, isNot(contains('file:///third.mp4')));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a motion cover lookup in Material rebuilds only the backdrop', (
    tester,
  ) async {
    var video = 'file:///one.mp4';
    await pumpNowPlaying(
      tester,
      theme: AppTheme.light(),
      size: const Size(390, 844),
      motionArtworkOf: (_) => MotionArtwork(video),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    Scaffold player() => tester.widget<Scaffold>(
      find
          .descendant(
            of: find.byType(NowPlayingScreen),
            matching: find.byType(Scaffold),
          )
          .first,
    );
    String? backdropVideo() => tester
        .widget<MaterialPlayerBackdrop>(find.byType(MaterialPlayerBackdrop))
        .videoUrl;
    expect(backdropVideo(), 'file:///one.mp4');
    final before = player();

    // A new answer, as when a song changes or the player opens again.
    video = 'file:///two.mp4';
    ProviderScope.containerOf(
      tester.element(find.byType(NowPlayingScreen)),
    ).invalidate(playerMotionArtworkProvider);
    await settlePlayer(tester);
    expect(backdropVideo(), 'file:///two.mp4');
    expect(player(), same(before));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a motion cover answer that changes nothing keeps the Mornye '
      'player', (tester) async {
    String? video;
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.dark),
      size: const Size(390, 844),
      motionArtworkOf: (_) => switch (video) {
        final source? => MotionArtwork(source),
        null => null,
      },
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    Scaffold player() => tester.widget<Scaffold>(
      find
          .descendant(
            of: find.byType(NowPlayingScreen),
            matching: find.byType(Scaffold),
          )
          .first,
    );
    String? artworkVideo() => tester
        .widget<MornyePlayerArtwork>(find.byType(MornyePlayerArtwork).first)
        .videoUrl;
    final container = ProviderScope.containerOf(
      tester.element(find.byType(NowPlayingScreen)),
    );
    final before = player();

    // A new lookup that again finds no motion cover, as for most songs.
    container.invalidate(playerMotionArtworkProvider);
    await settlePlayer(tester);
    expect(player(), same(before));
    expect(artworkVideo(), isNull);

    // An answer with a motion cover still reaches the player.
    video = 'file:///one.mp4';
    container.invalidate(playerMotionArtworkProvider);
    await settlePlayer(tester);
    expect(artworkVideo(), 'file:///one.mp4');

    // The same video found again, as for the next song of its album.
    final withVideo = player();
    container.invalidate(playerMotionArtworkProvider);
    await settlePlayer(tester);
    expect(player(), same(withVideo));
    expect(artworkVideo(), 'file:///one.mp4');

    // Another video still replaces it.
    video = 'file:///two.mp4';
    container.invalidate(playerMotionArtworkProvider);
    await settlePlayer(tester);
    expect(artworkVideo(), 'file:///two.mp4');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a saved motion cover ratio or a repeated failure keeps the '
      'Mornye player', (tester) async {
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.dark),
      size: const Size(390, 844),
      motionArtworkOf: (_) =>
          const MotionArtwork('file:///one.mp4', aspectRatio: 1),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    Scaffold player() => tester.widget<Scaffold>(
      find
          .descendant(
            of: find.byType(NowPlayingScreen),
            matching: find.byType(Scaffold),
          )
          .first,
    );
    final artwork = tester.widget<MornyePlayerArtwork>(
      find.byType(MornyePlayerArtwork).first,
    );
    expect(artwork.videoUrl, 'file:///one.mp4');
    final before = player();

    artwork.onAspectRatioChanged!(16 / 9);
    await settlePlayer(tester);
    expect(player(), same(before));

    // A failure falls back to the still cover once, however many
    // placements report it.
    artwork.onError!();
    await settlePlayer(tester);
    final failed = player();
    expect(failed, isNot(same(before)));
    expect(
      tester
          .widget<MornyePlayerArtwork>(find.byType(MornyePlayerArtwork).first)
          .videoUrl,
      isNull,
    );
    artwork.onError!();
    await settlePlayer(tester);
    expect(player(), same(failed));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Mornye starts the background tint under the opaque blur '
      'at each cover fade length', (tester) async {
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.dark),
      size: const Size(390, 844),
    );
    final settings = ProviderScope.containerOf(
      tester.element(find.byType(NowPlayingScreen)),
    ).read(settingsProvider.notifier);
    settings.setPlayerCoverStyle('fullscreen');
    mediaItems.add(item('first').copyWith(artUri: Uri.file('/covers/one.png')));
    for (final length in ['short', 'medium', 'long']) {
      settings.setPlayerCoverFade(length);
      await settlePlayer(tester);
      final glow = tester.widget<MornyeCoverGlow>(find.byType(MornyeCoverGlow));
      final background = tester.widget<MornyePlayerBackground>(
        find.byType(MornyePlayerBackground),
      );
      expect(glow.visible, isTrue);
      expect(
        (background.fadeStart - glow.fadeStart) / (1 - glow.fadeStart),
        closeTo(MornyeMotionGlow.colourStart, 0.001),
      );
    }
  });

  for (final mornye in [false, true]) {
    testWidgets('the whole cover setting keeps a full screen cover square '
        '($mornye)', (tester) async {
      await pumpNowPlaying(
        tester,
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        size: const Size(390, 844),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      final settings = ProviderScope.containerOf(
        tester.element(find.byType(NowPlayingScreen)),
      ).read(settingsProvider.notifier);
      settings.setPlayerCoverStyle('fullscreen');
      await settlePlayer(tester);
      // The cover's box: 390 wide, and cropped to reach 56% of the height.
      Size cover() => mornye
          ? Size(
              390,
              390 /
                  tester
                      .widget<MornyePlayerBackground>(
                        find.byType(MornyePlayerBackground),
                      )
                      .artworkAspectRatio!,
            )
          : tester.getSize(
              find.descendant(
                of: find.byType(MaterialPlayerBackdrop),
                matching: find.byType(Hero),
              ),
            );
      expect(cover().width, 390);
      expect(cover().height, closeTo(844 * 0.56, 0.01));
      settings.setPlayerCoverWhole(true);
      await settlePlayer(tester);
      expect(cover().width, 390);
      expect(cover().height, closeTo(390, 0.01));
      expect(tester.takeException(), isNull);
    });

    testWidgets('cover style switches live and survives rotation ($mornye)', (
      tester,
    ) async {
      await pumpNowPlaying(
        tester,
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        size: const Size(390, 844),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NowPlayingScreen)),
      );
      container
          .read(settingsProvider.notifier)
          .setPlayerCoverStyle('fullscreen');
      await settlePlayer(tester);
      bool preloadsGlow() =>
          tester.widget<MornyeCoverGlow>(find.byType(MornyeCoverGlow)).preload;
      if (mornye) {
        expect(preloadsGlow(), isTrue);
        expect(
          tester
              .widget<MornyePlayerLayout>(find.byType(MornyePlayerLayout))
              .insetArtwork,
          isFalse,
        );
        expect(
          tester
              .widget<MornyePlayerBackground>(
                find.byType(MornyePlayerBackground),
              )
              .artwork,
          isNotNull,
        );
      } else {
        expect(find.byType(MaterialPlayerBackdrop), findsOneWidget);
        expect(
          tester
              .widget<MaterialPlayerLayout>(find.byType(MaterialPlayerLayout))
              .fullScreenArtwork,
          isTrue,
        );
      }
      // The output picker may still be waiting for a choice on rotation.
      final output = find.byType(AudioOutputButton);
      final outputState = mornye ? null : tester.state(output);
      tester.view.physicalSize = const Size(844, 390);
      await settlePlayer(tester);
      if (mornye) {
        expect(preloadsGlow(), isFalse);
      } else {
        expect(tester.state(output), same(outputState));
        expect(find.byType(MaterialPlayerBackdrop), findsOneWidget);
        expect(
          tester
              .widget<MaterialPlayerBackdrop>(
                find.byType(MaterialPlayerBackdrop),
              )
              .showArtwork,
          isFalse,
        );
        expect(
          tester
              .widget<MaterialPlayerLayout>(find.byType(MaterialPlayerLayout))
              .fullScreenArtwork,
          isFalse,
        );
        final playerScaffold = tester.widget<Scaffold>(
          find.descendant(
            of: find.byType(NowPlayingScreen),
            matching: find.byType(Scaffold),
          ),
        );
        expect(playerScaffold.backgroundColor, Colors.transparent);
        final playerAppBar = tester.widget<AppBar>(
          find.descendant(
            of: find.byType(NowPlayingScreen),
            matching: find.byType(AppBar),
          ),
        );
        expect(playerAppBar.backgroundColor, Colors.transparent);
        final lyricsToggle = find.byKey(
          const ValueKey('material-lyrics-toggle'),
        );
        await tester.tap(lyricsToggle);
        await settlePlayer(tester);
        expect(find.byType(SyncedLyricsView), findsOneWidget);
        expect(find.byType(MaterialPlayerBackdrop), findsOneWidget);
        await tester.tap(lyricsToggle);
        await settlePlayer(tester);
      }
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(390, 844);
      await settlePlayer(tester);
      container.read(settingsProvider.notifier).setPlayerCoverStyle('default');
      await settlePlayer(tester);
      expect(find.byType(MaterialPlayerBackdrop), findsNothing);
      if (mornye) {
        expect(preloadsGlow(), isFalse);
        expect(
          tester
              .widget<MornyePlayerLayout>(find.byType(MornyePlayerLayout))
              .insetArtwork,
          isTrue,
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Material seek wave follows playback, buffering and pause', (
    tester,
  ) async {
    final playback = StreamController<PlaybackState>.broadcast();
    addTearDown(playback.close);
    await pumpNowPlaying(tester, playbackEvents: playback.stream);
    mediaItems.add(item('first'));
    await settlePlayer(tester);

    for (final state in [
      PlaybackState(playing: true, processingState: AudioProcessingState.ready),
      PlaybackState(
        playing: true,
        processingState: AudioProcessingState.buffering,
      ),
      PlaybackState(playing: true, processingState: AudioProcessingState.ready),
      PlaybackState(
        playing: false,
        processingState: AudioProcessingState.ready,
      ),
    ]) {
      playback.add(state);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final track = tester.widget<ExpressiveSeekTrack>(
        find.byType(ExpressiveSeekTrack),
      );
      expect(
        track.playing,
        state.playing && state.processingState == AudioProcessingState.ready,
      );
    }
    await settlePlayer(tester);
    expect(tester.takeException(), isNull);
  });

  for (final page in ['player', 'lyrics', 'queue']) {
    testWidgets('cover swipe changes the track in the Mornye $page', (
      tester,
    ) async {
      final queue = [item('first'), item('second')];
      final controller = _QueueController(
        (index) => mediaItems.add(queue[index]),
      );
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        size: const Size(393, 852),
        queue: queue,
        controller: controller,
        playback: PlaybackState(queueIndex: 0),
      );
      mediaItems.add(queue.first);
      await settlePlayer(tester);
      if (page != 'player') {
        await tester.tap(
          findAppIcon(
            page == 'lyrics'
                ? CupertinoIcons.quote_bubble
                : CupertinoIcons.list_bullet,
          ),
        );
        await settlePlayer(tester);
      }
      final cover = find
          .byKey(
            ValueKey(
              page == 'player'
                  ? 'full-player-artwork'
                  : 'compact-player-artwork',
            ),
          )
          .hitTestable();
      final rect = tester.getRect(cover);
      final gesture = await tester.startGesture(rect.center);
      await gesture.moveBy(const Offset(-110, 0));
      await tester.pump();
      expect(tester.getRect(cover), rect);
      await gesture.up();
      await settlePlayer(tester);
      expect(controller.selected, [1]);
      expect(find.text('Second').hitTestable(), findsOneWidget);
      await tester.drag(cover, const Offset(110, 0));
      await settlePlayer(tester);
      expect(controller.selected, [1, 0]);
      expect(find.text('First').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final page in ['lyrics', 'queue']) {
    testWidgets('the Mornye $page header is centred on its cover', (
      tester,
    ) async {
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        size: const Size(393, 852),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      await tester.tap(
        findAppIcon(
          page == 'lyrics'
              ? CupertinoIcons.quote_bubble
              : CupertinoIcons.list_bullet,
        ),
      );
      await settlePlayer(tester);
      final cover = tester.getRect(
        find.byKey(const ValueKey('compact-player-artwork')).hitTestable(),
      );
      final title = tester.getRect(find.text('First').hitTestable());
      final artist = tester.getRect(find.text('Artist').hitTestable());
      final more = tester.getRect(
        find.byIcon(CupertinoIcons.ellipsis).hitTestable(),
      );
      expect((title.top + artist.bottom) / 2, closeTo(cover.center.dy, 2));
      expect(more.center.dy, closeTo(cover.center.dy, 2));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the Mornye artist sits close under the title', (tester) async {
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.dark),
      size: const Size(393, 852),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    final title = tester.getRect(find.text('First').hitTestable());
    final artist = tester.getRect(find.text('Artist').hitTestable());
    // 20 and 18 point lines at 1.2, two points apart.
    expect(title.height, closeTo(24, 0.5));
    expect(artist.height, closeTo(21.6, 0.5));
    expect(artist.top - title.bottom, closeTo(2, 0.1));
  });

  testWidgets(
    'portrait motion cover keeps the raised square-cover control positions',
    (tester) async {
      Future<(double, double)> positions(MotionArtwork? artwork) async {
        await pumpNowPlaying(
          tester,
          theme: MornyeTheme.build(Brightness.dark),
          size: const Size(393, 852),
          motionArtwork: artwork,
        );
        mediaItems.add(item('first'));
        await settlePlayer(tester);
        final title = tester.getTopLeft(find.text('First').hitTestable()).dy;
        final transport = tester
            .getCenter(
              find.byWidgetPredicate(
                (widget) =>
                    widget is MornyePlaybackButton &&
                    widget.icon == CupertinoIcons.play_fill,
              ),
            )
            .dy;
        expect(title, lessThan(852 * 0.64));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        return (title, transport);
      }

      final square = await positions(null);
      final portrait = await positions(
        const MotionArtwork('file:///cover.mp4', aspectRatio: 0.75),
      );
      expect(portrait.$1, closeTo(square.$1, 1));
      expect(portrait.$2, closeTo(square.$2, 1));
    },
  );

  for (final ratio in [0.75, 16 / 9]) {
    testWidgets('landscape motion cover stays square across tabs and rotation '
        '(video ratio: $ratio)', (tester) async {
      final queue = [item('first'), item('second')];
      final controller = _QueueController(
        (index) => mediaItems.add(queue[index]),
      );
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        size: const Size(852, 393),
        motionArtwork: MotionArtwork('file:///cover.mp4', aspectRatio: ratio),
        queue: queue,
        controller: controller,
        playback: PlaybackState(queueIndex: 0),
      );
      mediaItems.add(queue.first);
      await settlePlayer(tester);

      final artwork = find.byKey(const ValueKey('full-player-artwork'));
      void expectSquareCover() {
        final size = tester.getSize(artwork);
        expect(size.width, greaterThan(140));
        expect(size.width, closeTo(size.height, 0.1));
        final clip = find.descendant(
          of: artwork,
          matching: find.byType(ClipRRect),
        );
        expect(clip, findsOneWidget);
        expect(tester.getSize(clip), size);
      }

      expectSquareCover();
      await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
      await settlePlayer(tester);
      expectSquareCover();
      await tester.tap(artwork);
      await settlePlayer(tester);
      final toggle = findAppIcon(CupertinoIcons.quote_bubble);
      expect(toggle.hitTestable(), findsNothing);
      await tester.tap(artwork);
      await settlePlayer(tester);
      expect(toggle.hitTestable(), findsOneWidget);

      await tester.drag(artwork, const Offset(-110, 0));
      await settlePlayer(tester);
      expect(controller.selected, [1]);
      expect(find.text('Second').hitTestable(), findsOneWidget);
      expect(toggle.hitTestable(), findsOneWidget);
      expectSquareCover();
      await tester.drag(artwork, const Offset(110, 0));
      await settlePlayer(tester);
      expect(controller.selected, [1, 0]);

      await tester.tap(findAppIcon(CupertinoIcons.list_bullet));
      await settlePlayer(tester);
      expectSquareCover();
      tester.view.physicalSize = const Size(393, 852);
      await settlePlayer(tester);
      tester.view.physicalSize = const Size(852, 393);
      await settlePlayer(tester);
      expectSquareCover();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('custom glass keeps live lyrics under the finger on reversal', (
    tester,
  ) async {
    metadataOverrides['lyrics'] = List.generate(
      20,
      (index) =>
          '[00:${(index * 3).toString().padLeft(2, '0')}.00]Live lyric $index with several words on this line',
    ).join('\n');
    final playback = StreamController<PlaybackState>.broadcast();
    addTearDown(playback.close);
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.dark, glassClarity: 0.5),
      size: const Size(393, 852),
      playbackEvents: playback.stream,
    );
    mediaItems.add(item('many'));
    playback.add(
      PlaybackState(
        playing: true,
        processingState: AudioProcessingState.ready,
        updatePosition: const Duration(seconds: 30),
      ),
    );
    await settlePlayer(tester);
    await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
    await settlePlayer(tester);
    final list = find.bySubtype<ListView>();
    final bounds = tester.getRect(list);
    final scroll = tester.widget<ListView>(list).controller!;
    final initial = scroll.offset;
    final pause = find.widgetWithIcon(
      MornyePlaybackButton,
      CupertinoIcons.pause_fill,
    );
    final touch = await tester.startGesture(
      Offset(bounds.center.dx, bounds.top + 180),
    );
    await touch.moveBy(const Offset(0, -20));
    await tester.pump();
    await touch.moveBy(const Offset(0, -100));
    await tester.pump();
    final hidden = scroll.offset;
    expect(hidden, greaterThan(initial));
    expect(pause.hitTestable(), findsNothing);

    playback.add(
      PlaybackState(
        playing: true,
        processingState: AudioProcessingState.ready,
        updatePosition: const Duration(seconds: 33),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(scroll.offset, closeTo(hidden, 0.01));
    await touch.moveBy(const Offset(0, 24));
    await tester.pump();
    expect(scroll.offset, closeTo(hidden - 24, 0.01));
    expect(pause.hitTestable(), findsOneWidget);
    for (var frame = 0; frame < 15; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(scroll.offset, closeTo(hidden - 24, 0.01));
      expect(tester.getRect(list), bounds);
    }
    await touch.up();
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  /// Opens the lyrics page of a song at its tenth of twenty lines, on a
  /// phone with a 40 dp status bar, and returns that line.
  Future<Finder> openLyricsAtTenthLine(
    WidgetTester tester, {
    required bool mornye,
    bool? blur,
  }) async {
    tester.view.padding = FakeViewPadding(top: 40, bottom: 24);
    tester.view.viewPadding = FakeViewPadding(top: 40, bottom: 24);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    metadataOverrides['lyrics'] = List.generate(
      20,
      (index) =>
          '[${(index ~/ 2).toString().padLeft(2, '0')}:${index.isEven ? '00' : '30'}.00]Line $index',
    ).join('\n');
    final playback = StreamController<PlaybackState>.broadcast();
    addTearDown(playback.close);
    await pumpNowPlaying(
      tester,
      theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
      size: const Size(393, 852),
      playbackEvents: playback.stream,
      blur: blur,
    );
    mediaItems.add(item('many'));
    playback.add(
      PlaybackState(
        playing: true,
        processingState: AudioProcessingState.ready,
        updatePosition: const Duration(seconds: 271),
      ),
    );
    await settlePlayer(tester);
    await tester.tap(
      mornye
          ? findAppIcon(CupertinoIcons.quote_bubble)
          : find.byKey(const ValueKey('material-lyrics-toggle')),
    );
    await settlePlayer(tester);
    return find.text('Line 9', findRichText: true);
  }

  testWidgets('the Mornye lyrics button comes and goes with the lyrics', (
    tester,
  ) async {
    await openLyricsAtTenthLine(tester, mornye: true);
    final button = find.byType(LyricsOptionsButton);
    double shown() => tester
        .widgetList<FadeTransition>(
          find.ancestor(of: button, matching: find.byType(FadeTransition)),
        )
        .fold(1, (shown, fade) => shown * fade.opacity.value);
    expect(shown(), 1);
    void toggle() => tester
        .widget<IconButton>(
          find.ancestor(
            of: findAppIcon(CupertinoIcons.quote_bubble),
            matching: find.byType(IconButton),
          ),
        )
        .onPressed!();
    toggle();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(shown(), inExclusiveRange(0, 1));
    await settlePlayer(tester);
    expect(button, findsNothing);
    toggle();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(shown(), inExclusiveRange(0, 1));
    await settlePlayer(tester);
    expect(shown(), 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Mornye lyrics pass right under the small cover', (tester) async {
    final line = await openLyricsAtTenthLine(tester, mornye: true);
    final cover = tester.getRect(
      find.byKey(const ValueKey('compact-player-artwork')),
    );
    final list = tester.getRect(find.bySubtype<ListView>());
    expect(list.top, closeTo(cover.bottom, 0.5));
    // The sung line keeps its place, clear of the fade.
    final rest = tester.getRect(line).top;
    expect(rest, greaterThan(cover.bottom + 48));
    await tester.pump(const Duration(seconds: 6));
    await settlePlayer(tester);
    expect(tester.getRect(line).top, closeTo(rest, 0.5));

    await tester.tapAt(Offset(list.right - 6, list.top + 10));
    await settlePlayer(tester);
    await tester.tap(findAppIcon(CupertinoIcons.list_bullet));
    await settlePlayer(tester);
    expect(
      tester.getRect(find.byType(MornyePlayerQueue)).top,
      closeTo(cover.bottom + 16, 0.5),
    );
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  for (final blur in [true, false]) {
    testWidgets('Material lyrics pass under the bar to the top of the screen '
        '(blur: $blur)', (tester) async {
      final line = await openLyricsAtTenthLine(
        tester,
        mornye: false,
        blur: blur,
      );
      const bar = 40 + kToolbarHeight;
      void expectLineCentredBelowBar() {
        final list = tester.getRect(find.byType(ListView));
        expect(list.top, 0);
        expect(tester.getCenter(line).dy, closeTo((bar + list.bottom) / 2, 1));
      }

      expectLineCentredBelowBar();
      final frost = find.byType(TopBarFrost);
      expect(frost, blur ? findsOneWidget : findsNothing);
      if (blur) {
        expect(tester.getRect(frost), const Rect.fromLTWH(0, 0, 393, bar));
      }
      await tester.pump(const Duration(seconds: 6));
      await settlePlayer(tester);
      expect(
        find.byKey(const ValueKey('now-playing-minimize')).hitTestable(),
        findsNothing,
      );
      // Without the buttons only the status bar keeps a blur or a fade.
      expectLineCentredBelowBar();
      if (blur) {
        expect(tester.getRect(frost), const Rect.fromLTWH(0, 0, 393, 40));
      }
      final room = tester.widget<LyricsRoomAbove>(find.byType(LyricsRoomAbove));
      expect(room.fade, (clear: 0.0, whole: blur ? 0.0 : 40.0));

      // The player page has no lyrics under its bar, so nothing is blurred.
      await tester.tapAt(const Offset(380, 20));
      await settlePlayer(tester);
      await tester.tap(find.byKey(const ValueKey('material-lyrics-toggle')));
      await settlePlayer(tester);
      expect(frost, findsNothing);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Material plain lyrics start below the bar they pass under', (
    tester,
  ) async {
    tester.view.padding = FakeViewPadding(top: 40, bottom: 24);
    addTearDown(tester.view.resetPadding);
    metadataOverrides['lyrics'] = List.generate(
      60,
      (index) => 'Plain line $index',
    ).join('\n');
    await pumpNowPlaying(
      tester,
      theme: AppTheme.dark(),
      size: const Size(393, 852),
    );
    mediaItems.add(item('many'));
    await settlePlayer(tester);
    await tester.tap(find.byKey(const ValueKey('material-lyrics-toggle')));
    await settlePlayer(tester);
    final text = find.textContaining('Plain line 0');
    expect(tester.getRect(text).top, closeTo(40 + kToolbarHeight + 16, 0.5));
    final list = find.byType(CustomScrollView);
    expect(tester.getRect(list).top, 0);
    final toggle = find.byKey(const ValueKey('material-lyrics-toggle'));
    await tester.drag(list, const Offset(0, -100));
    await settlePlayer(tester);
    expect(toggle.hitTestable(), findsNothing);
    await tester.drag(list, const Offset(0, 70));
    await settlePlayer(tester);
    expect(toggle.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final landscape in [false, true]) {
    testWidgets('Mornye lyric masks keep lyrics off their last row '
        '(landscape: $landscape)', (tester) async {
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        size: landscape ? const Size(852, 393) : const Size(393, 852),
        playback: PlaybackState(playing: true),
      );
      mediaItems.add(item('many'));
      await settlePlayer(tester);
      await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
      await settlePlayer(tester);

      expect(
        find.descendant(
          of: find.byType(MornyeLyricsFadeMask),
          matching: find.byType(LyricsMaskEdgeClip),
        ),
        findsOneWidget,
      );
    });

    testWidgets('Mornye lyric fade drops its layer while controls hide '
        '(landscape: $landscape)', (tester) async {
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        size: landscape ? const Size(852, 393) : const Size(393, 852),
        playback: PlaybackState(playing: true),
      );
      mediaItems.add(item('many'));
      await settlePlayer(tester);
      await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
      await settlePlayer(tester);
      int masks() => tester.layers.whereType<ShaderMaskLayer>().length;
      final list = find.bySubtype<ListView>();
      final scrollable = find
          .descendant(of: list, matching: find.byType(Scrollable))
          .first;
      final scroll = tester.state<ScrollableState>(scrollable);
      expect(masks(), 1);

      await tester.pump(const Duration(seconds: 6));
      await settlePlayer(tester);
      expect(masks(), 0);
      expect(tester.state<ScrollableState>(scrollable), same(scroll));

      final bounds = tester.getRect(list);
      await tester.tapAt(Offset(bounds.right - 6, bounds.top + 10));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(masks(), 1);
      await settlePlayer(tester);
      expect(masks(), 1);
      expect(tester.state<ScrollableState>(scrollable), same(scroll));
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });
  }

  for (final (mornye, landscape) in [
    (false, false),
    (true, false),
    (true, true),
  ]) {
    testWidgets('the lyric fade stops with the controls when motion changes '
        '(Mornye: $mornye, landscape: $landscape)', (tester) async {
      final reduced = ValueNotifier(false);
      addTearDown(reduced.dispose);
      await pumpNowPlaying(
        tester,
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        size: landscape ? const Size(852, 393) : const Size(393, 852),
        playback: PlaybackState(playing: true),
        blur: true,
        wrapPlayer: (player) => ValueListenableBuilder(
          valueListenable: reduced,
          child: player,
          builder: (context, reduce, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(reduceMotion: reduce),
            child: child!,
          ),
        ),
      );
      mediaItems.add(item('many'));
      await settlePlayer(tester);
      final toggle = mornye
          ? findAppIcon(CupertinoIcons.quote_bubble)
          : find.byKey(const ValueKey('material-lyrics-toggle'));
      await tester.tap(toggle);
      await completeLyrics(tester);
      await settlePlayer(tester);
      final list = find.bySubtype<ListView>();
      final previous = tester.element(list);
      final frost = find.byType(TopBarFrost);
      final mask = find.ancestor(
        of: list,
        matching: find.byType(MornyeLyricsFadeMask),
      );
      bool exposed() => mornye
          ? tester.widget<MornyeLyricsFadeMask>(mask).opaque
          : tester.getSize(frost).height == 0;
      expect(exposed(), isFalse);
      await tester.pump(const Duration(seconds: 6));
      await tester.pump(const Duration(milliseconds: 32));
      expect(toggle.hitTestable(), findsNothing);
      expect(exposed(), isFalse);
      reduced.value = true;
      await tester.pump();
      expect(exposed(), isTrue);
      reduced.value = false;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(exposed(), isTrue);
      expect(tester.element(list), same(previous));
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final landscape in [false, true]) {
    testWidgets('Mornye lyrics run to the edge of the screen behind their '
        'hidden controls (landscape: $landscape)', (tester) async {
      tester.view.padding = FakeViewPadding(top: 40, bottom: 24);
      tester.view.viewPadding = FakeViewPadding(top: 40, bottom: 24);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      final screen = landscape ? const Size(852, 393) : const Size(393, 852);
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        size: screen,
        playback: PlaybackState(playing: true),
      );
      mediaItems.add(item('many'));
      await settlePlayer(tester);
      final toggle = findAppIcon(CupertinoIcons.quote_bubble);
      await tester.tap(toggle);
      await settlePlayer(tester);
      final list = find.bySubtype<ListView>();
      final scroll = tester.state<ScrollableState>(
        find.descendant(of: list, matching: find.byType(Scrollable)).first,
      );
      MornyeLyricsFadeMask mask() => tester.widget(
        find.ancestor(of: list, matching: find.byType(MornyeLyricsFadeMask)),
      );

      // Laid out to the edge from the start, so hiding the controls moves
      // nothing, and cut off above the controls while they show.
      final bounds = tester.getRect(list);
      expect(bounds.bottom, closeTo(screen.height, 1));
      final shown =
          tester.getRect(find.byType(MornyeLyricsFadeMask)).top +
          mask().clipBottom!;
      expect(shown, lessThanOrEqualTo(tester.getRect(toggle).top));

      await tester.pump(const Duration(seconds: 6));
      await settlePlayer(tester);
      expect(toggle.hitTestable(), findsNothing);
      expect(mask().opaque, isTrue);
      expect(mask().clipBottom, isNull);
      expect(tester.getRect(list), bounds);
      expect(
        tester.state<ScrollableState>(
          find.descendant(of: list, matching: find.byType(Scrollable)).first,
        ),
        same(scroll),
      );
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });
  }

  for (final reducedMotion in [false, true]) {
    testWidgets(
      'static cover shrinks on pause without moving controls (reduced motion: $reducedMotion)',
      (tester) async {
        const longTitle =
            'I Do Not Want to Talk About It (A Long Album Version)';
        tester.view.padding = FakeViewPadding(top: 59, bottom: 34);
        tester.view.viewPadding = FakeViewPadding(top: 59, bottom: 34);
        addTearDown(tester.view.resetPadding);
        addTearDown(tester.view.resetViewPadding);
        final playbackEvents = StreamController<PlaybackState>.broadcast();
        addTearDown(playbackEvents.close);
        await pumpNowPlaying(
          tester,
          theme: MornyeTheme.build(Brightness.dark),
          size: const Size(393, 852),
          playbackEvents: playbackEvents.stream,
          wrapPlayer: (player) => Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: reducedMotion),
              child: player,
            ),
          ),
        );
        mediaItems.add(item('first').copyWith(title: longTitle));
        await settlePlayer(tester);
        playbackEvents.add(PlaybackState(playing: true));
        await settlePlayer(tester);

        final cover = find.byType(MornyePlayerArtwork);
        final playingCover = tester.getRect(cover);
        final titleFinder = find
            .text(longTitle)
            .hitTestable(at: Alignment.centerLeft)
            .first;
        final title = tester.getRect(titleFinder);
        final volume = tester.getRect(find.byType(PlayerVolumeControl));
        expect(playingCover.width, playingCover.height);
        // Room for the Playing on row comes out of the cover on this phone.
        expect(playingCover.width, greaterThanOrEqualTo(393 * 0.81));
        expect(playingCover.left, greaterThan(0));
        expect(playingCover.bottom, lessThan(title.top));
        expect(
          find.descendant(
            of: find.byType(MornyePlayerBackground),
            matching: cover,
          ),
          findsNothing,
        );

        playbackEvents.add(PlaybackState(playing: false));
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        if (!reducedMotion) {
          expect(
            tester.getRect(cover).width,
            inExclusiveRange(playingCover.width * 0.73, playingCover.width),
          );
        }
        await settlePlayer(tester);
        final pausedCover = tester.getRect(cover);
        expect(pausedCover.width, closeTo(playingCover.width * 0.73, 0.01));
        expect(pausedCover.center.dx, closeTo(playingCover.center.dx, 0.01));
        expect(pausedCover.center.dy, closeTo(playingCover.center.dy, 0.01));
        expect(tester.getRect(titleFinder), title);
        expect(tester.getRect(find.byType(PlayerVolumeControl)), volume);

        playbackEvents.add(PlaybackState(playing: true));
        await settlePlayer(tester);
        expect(tester.getRect(cover).width, closeTo(playingCover.width, 0.01));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  }

  testWidgets('a light still cover dims behind white labels in place', (
    tester,
  ) async {
    // The sample's own result is driven below instead.
    MornyeArtworkContrast.debugReadback = (_, _) =>
        Completer<ui.Image>().future;
    addTearDown(() => MornyeArtworkContrast.debugReadback = null);
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.dark),
      size: const Size(393, 852),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    ProviderScope.containerOf(
      tester.element(find.byType(NowPlayingScreen)),
    ).read(settingsProvider.notifier).setPlayerCoverStyle('fullscreen');
    await settlePlayer(tester);
    final background = tester.widget<MornyePlayerBackground>(
      find.byType(MornyePlayerBackground),
    );
    final title = find.text('First').hitTestable();
    final bounds = tester.getRect(title);
    final contrast = tester.widget<MornyeArtworkContrast>(
      find.byType(MornyeArtworkContrast),
    );
    MornyeControlsDim dim() => tester.widget(find.byType(MornyeControlsDim));
    expect(contrast.enabled, isTrue);
    expect(dim().strength, 0);
    const color = Colors.white;
    for (final strength in [1.0, 0.35, 0.0]) {
      contrast.onDim(strength);
      await tester.pump();
      expect(dim().strength, strength);
      expect(
        tester.widget<MornyePlayerBackground>(
          find.byType(MornyePlayerBackground),
        ),
        same(background),
      );
      expect(tester.getRect(title), bounds);
      expect(
        tester
            .widgetList<MornyePlaybackButton>(find.byType(MornyePlaybackButton))
            .where(
              (button) => [
                CupertinoIcons.backward_fill,
                CupertinoIcons.play_fill,
                CupertinoIcons.forward_fill,
              ].contains(button.icon),
            )
            .map((button) => button.color),
        everyElement(color),
      );
      expect(
        tester
            .widget<PlayerVolumeControl>(find.byType(PlayerVolumeControl))
            .foreground,
        color,
      );
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a cover read before opens with its layer', (tester) async {
    // The sample's own result is driven below instead.
    MornyeArtworkContrast.debugReadback = (_, _) =>
        Completer<ui.Image>().future;
    addTearDown(() => MornyeArtworkContrast.debugReadback = null);
    final song = item(
      'first',
    ).copyWith(artUri: Uri.parse('file:///covers/remembered-dim.jpg'));
    Future<void> open() async {
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        size: const Size(393, 852),
      );
      mediaItems.add(song);
      await settlePlayer(tester);
      ProviderScope.containerOf(
        tester.element(find.byType(NowPlayingScreen)),
      ).read(settingsProvider.notifier).setPlayerCoverStyle('fullscreen');
      await settlePlayer(tester);
    }

    MornyeControlsDim dim() => tester.widget(find.byType(MornyeControlsDim));
    void read(double strength) => tester
        .widget<MornyeArtworkContrast>(find.byType(MornyeArtworkContrast))
        .onDim(strength);

    await open();
    expect(dim().strength, 0);
    read(0.6);
    await tester.pump();
    expect(dim().strength, 0.6);

    await tester.pumpWidget(const SizedBox());
    await open();
    expect(dim().strength, 0.6);

    // Leaves nothing behind for the cover.
    read(0);
    await tester.pumpWidget(const SizedBox());
  });

  for (final fullScreen in [true, false]) {
    testWidgets('the next song\'s cover fades in as its glow and gradient do '
        '(full screen: $fullScreen)', (tester) async {
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        size: const Size(393, 852),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      if (fullScreen) {
        ProviderScope.containerOf(
          tester.element(find.byType(NowPlayingScreen)),
        ).read(settingsProvider.notifier).setPlayerCoverStyle('fullscreen');
        await settlePlayer(tester);
      }
      final covers = find.byType(MornyePlayerArtwork);
      expect(covers, findsWidgets);
      final motion = mornyePlayerPanelMotion(tester.element(covers.first));
      expect(motion.duration, greaterThan(Duration.zero));
      // Cut in, the cover would sit on the previous one's glow.
      for (final cover in tester.widgetList<MornyePlayerArtwork>(covers)) {
        expect(cover.crossfade?.duration, motion.duration);
        expect(cover.crossfade?.curve, motion.curve);
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('Mornye lyrics keep wrapped, first and last lines at upper focus', (
    tester,
  ) async {
    final lyrics = List.generate(100, (index) {
      final seconds = index * 2;
      final time =
          '${(seconds ~/ 60).toString().padLeft(2, '0')}:'
          '${(seconds % 60).toString().padLeft(2, '0')}.00';
      return '[$time]Line $index with enough words to wrap across several rows';
    }).join('\n');
    metadataOverrides = {'lyrics': lyrics};
    final playback = StreamController<PlaybackState>();
    addTearDown(playback.close);
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.dark),
      size: const Size(393, 780),
      playbackEvents: playback.stream,
    );
    mediaItems.add(item('many'));
    playback.add(PlaybackState(updatePosition: const Duration(seconds: 140)));
    await settlePlayer(tester);
    await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
    await settlePlayer(tester);
    final current = find.text(
      'Line 70 with enough words to wrap across several rows',
    );
    expect(current, findsOneWidget);
    final list = find.bySubtype<ListView>();
    void expectUpperFocus(Finder line) {
      final bounds = tester.getRect(line);
      final viewport = tester.getRect(list);
      // The list starts 16 above the lyrics' place, under the small cover.
      expect(bounds.top, closeTo(viewport.top + 32 + 780 * 0.06, 2));
    }

    expectUpperFocus(current);
    await tester.drag(list, const Offset(0, 200));
    await settlePlayer(tester);
    await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
    await settlePlayer(tester);
    await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
    await settlePlayer(tester);
    expectUpperFocus(current);
    for (final index in [99, 0]) {
      playback.add(PlaybackState(updatePosition: Duration(seconds: index * 2)));
      await settlePlayer(tester);
      expectUpperFocus(
        find.text('Line $index with enough words to wrap across several rows'),
      );
    }
    expect(tester.takeException(), isNull);
  });

  for (final width in [393.0, 768.0]) {
    testWidgets('Mornye lyrics fit the timeline without rewrapping ($width)', (
      tester,
    ) async {
      const original =
          'A longer lyric with words that already wrap onto another row';
      const pronunciation = 'Pronunciation follows the same layout as before';
      const translation =
          'The translated words also keep their existing line breaks';
      metadataOverrides['lyrics'] =
          '[x-romaji:1000:${base64.encode(utf8.encode(pronunciation))}]\n'
          '[x-translation:1000:${base64.encode(utf8.encode(translation))}]\n'
          '[00:01.000]$original\n[00:15.000]Next line';
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        size: Size(width, 1024),
        playback: PlaybackState(updatePosition: const Duration(seconds: 2)),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
      await settlePlayer(tester);

      final track = seekTrackBounds(tester);
      for (final text in [original, pronunciation, translation]) {
        final finder = find.text(text);
        final paragraph = tester.renderObject<RenderParagraph>(finder);
        final previousLayout = TextPainter(
          text: paragraph.text,
          textDirection: paragraph.textDirection,
          textAlign: paragraph.textAlign,
          textScaler: paragraph.textScaler,
          locale: paragraph.locale,
        )..layout(maxWidth: width - 48);
        final selection = TextSelection(
          baseOffset: 0,
          extentOffset: text.length,
        );
        expect(
          paragraph.getBoxesForSelection(selection).map((box) => box.toRect()),
          previousLayout
              .getBoxesForSelection(selection)
              .map((box) => box.toRect()),
        );
        final bounds = tester.getRect(finder);
        expect(bounds.left, closeTo(track.left, 0.01));
        expect(bounds.right, closeTo(track.right, 0.01));
        expect(bounds.height, lessThan(previousLayout.height));
        previousLayout.dispose();
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [const Size(393, 852), const Size(768, 1024)]) {
    for (final reducedMotion in [false, true]) {
      testWidgets(
        'slider scrubs lyrics both ways before seeking (size: $size, reduced motion: $reducedMotion)',
        (tester) async {
          metadataOverrides['lyrics'] = List.generate(
            18,
            (index) =>
                '[${(index ~/ 6).toString().padLeft(2, '0')}:'
                '${(index % 6 * 10).toString().padLeft(2, '0')}.00]'
                'Line $index with enough words to wrap across several rows',
          ).join('\n');
          final playback = StreamController<PlaybackState>.broadcast();
          addTearDown(playback.close);
          final controller = _SeekController();
          await pumpNowPlaying(
            tester,
            theme: MornyeTheme.build(Brightness.dark),
            size: size,
            playbackEvents: playback.stream,
            controller: controller,
            wrapPlayer: (player) => Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(disableAnimations: reducedMotion),
                child: player,
              ),
            ),
          );
          mediaItems.add(item('first'));
          playback.add(
            PlaybackState(updatePosition: const Duration(seconds: 1)),
          );
          await settlePlayer(tester);
          await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
          await settlePlayer(tester);
          final slider = find.descendant(
            of: find.byType(PlaybackSeekSlider),
            matching: find.byType(Slider),
          );
          final bounds = tester.getRect(slider);
          Offset point(double fraction) => Offset(
            bounds.left + 8 + (bounds.width - 16) * fraction,
            bounds.center.dy,
          );
          final list = find.bySubtype<ListView>();
          double offset() => tester.widget<ListView>(list).controller!.offset;
          void expectFocus() {
            final seconds = tester.widget<Slider>(slider).value / 1000;
            final index = seconds ~/ 10;
            final line = find.text(
              'Line $index with enough words to wrap across several rows',
            );
            final focus = (size.height * 0.06).clamp(16, 48);
            expect(
              tester.getTopLeft(line).dy,
              // The list starts 16 above the lyrics' place, under the
              // small cover.
              closeTo(tester.getTopLeft(list).dy + focus + 32, 2),
            );
            final label = tester.widget<MornyePlaybackTime>(
              find.byKey(const ValueKey('elapsed:first')),
            );
            // The preview is in whole milliseconds.
            expect(label.seconds, (seconds * 1000).round() ~/ 1000);
          }

          final gesture = await tester.startGesture(point(0.02));
          await settlePlayer(tester);
          final initial = offset();
          await gesture.moveTo(point(0.82));
          await tester.pump();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 70));
          final intermediate = offset();
          expect(intermediate, greaterThan(initial));
          await settlePlayer(tester);
          if (!reducedMotion) expect(offset(), greaterThan(intermediate));
          expectFocus();
          expect(controller.seeks, isEmpty);

          final forward = offset();
          await gesture.moveTo(point(0.19));
          await tester.pump();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 70));
          expect(offset(), lessThan(forward));
          await settlePlayer(tester);
          expectFocus();
          final held = offset();
          // Neither playback ticks nor the automatic next-line timer may
          // move the user's preview while the finger is still down.
          playback.add(
            PlaybackState(
              processingState: AudioProcessingState.ready,
              playing: true,
              updatePosition: const Duration(seconds: 151),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(seconds: 10));
          expect(offset(), closeTo(held, 0.01));
          expectFocus();
          expect(controller.seeks, isEmpty);

          await gesture.up();
          await tester.pump();
          expect(controller.seeks, hasLength(1));
          playback.add(PlaybackState(updatePosition: controller.seeks.single));
          await tester.pump();
          controller.completions.single.complete();
          await settlePlayer(tester);
          expect(offset(), closeTo(held, 0.01));
          expectFocus();
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('scrubbing previews word fills and instrumental dots exactly', (
    tester,
  ) async {
    metadataOverrides['lyrics'] = '''
<tt xmlns="http://www.w3.org/ns/ttml"><body><div>
<p begin="00:10.000" end="00:30.000"><span begin="00:10.000" end="00:20.000">First </span><span begin="00:20.000" end="00:30.000">second</span></p>
<p begin="00:40.000" end="00:50.000">Last vocal</p>
</div></body></tt>
''';
    final playback = StreamController<PlaybackState>.broadcast();
    addTearDown(playback.close);
    final controller = _SeekController();
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.dark),
      size: const Size(393, 852),
      playbackEvents: playback.stream,
      controller: controller,
    );
    mediaItems.add(item('first'));
    playback.add(PlaybackState(updatePosition: const Duration(seconds: 1)));
    await settlePlayer(tester);
    await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
    await settlePlayer(tester);
    final sliderFinder = find.descendant(
      of: find.byType(PlaybackSeekSlider),
      matching: find.byType(Slider),
    );
    Slider slider() => tester.widget<Slider>(sliderFinder);
    // Exact millisecond targets let this check word fills independently of
    // the gesture/scroll integration test above.
    slider().onChangeStart!(1000);
    Future<void> preview(int milliseconds) async {
      slider().onChanged!(milliseconds.toDouble());
      await settlePlayer(tester);
    }

    Future<List<int>> wordPixels() async {
      final paint = find.descendant(
        of: find.byWidgetPredicate(
          (widget) =>
              widget is Semantics && widget.properties.label == 'First second',
        ),
        matching: find.byType(CustomPaint),
      );
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.ancestor(of: paint, matching: find.byType(RepaintBoundary)).first,
      );
      return (await tester.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        final result = bytes.buffer.asUint8List().toList();
        image.dispose();
        return result;
      }))!;
    }

    await preview(15000);
    final firstWord = await wordPixels();
    await preview(25000);
    expect(await wordPixels(), isNot(firstWord));
    await preview(15000);
    expect(await wordPixels(), firstWord);
    playback.add(
      PlaybackState(
        processingState: AudioProcessingState.ready,
        playing: true,
        updatePosition: const Duration(seconds: 45),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(await wordPixels(), firstWord);

    // The break counts down to the line's arrival, 400 ms before it is sung.
    for (final (milliseconds, alpha) in [(33200, 0.25), (36400, 1.0)]) {
      await preview(milliseconds);
      final dot = tester.widget<AnimatedContainer>(
        find.byKey(const ValueKey('lyric-gap-dot-1')),
      );
      expect(
        (dot.decoration! as BoxDecoration).color!.a,
        closeTo(alpha, 0.001),
      );
    }
    await preview(170000);
    expect(find.byType(LyricGapIndicator), findsNothing);
    expect(controller.seeks, isEmpty);
    await preview(15000);
    slider().onChangeEnd!(15000);
    await tester.pump();
    expect(controller.seeks, [const Duration(seconds: 15)]);

    // A pending old seek must not leave the next track at the preview time.
    metadataOverrides['lyrics'] = '[00:02.00]New track start\n[00:14.00]Later';
    mediaItems.add(item('second'));
    playback.add(PlaybackState(updatePosition: Duration.zero));
    await settlePlayer(tester);
    expect(slider().value, 0);
    expect(find.text('New track start'), findsOneWidget);
    expect(find.byType(LyricGapIndicator), findsNothing);
    slider().onChangeStart!(0);
    await preview(35000);
    await preview(0);
    final list = tester.widget<ListView>(find.bySubtype<ListView>());
    expect(list.controller!.offset, 0);
    controller.completions.single.complete();
    await settlePlayer(tester);
    expect(slider().value, 0);
    expect(
      tester
          .widget<PlaybackSeekSlider>(find.byType(PlaybackSeekSlider))
          .preview!
          .value,
      Duration.zero,
    );
    slider().onChangeEnd!(0);
    controller.completions.last.complete();
    await settlePlayer(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Mornye landscape has no top handle or reserved toolbar height', (
    tester,
  ) async {
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(
        Brightness.dark,
      ).copyWith(platform: TargetPlatform.android),
      size: const Size(900, 420),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    final bar = tester.widget<AppBar>(find.byType(AppBar));
    expect(bar.toolbarHeight, 0);
    expect(bar.title, isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets('the lyric line reads a directly played SAF song and opens '
        'lyrics (mornye: $mornye)', (tester) async {
      final playback = StreamController<PlaybackState>.broadcast();
      addTearDown(playback.close);
      await pumpNowPlaying(
        tester,
        theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
        size: mornye ? const Size(393, 852) : const Size(1080, 1920),
        playbackEvents: playback.stream,
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NowPlayingScreen)),
      );
      mediaItems.add(item('first'));
      playback.add(PlaybackState(updatePosition: const Duration(seconds: 2)));
      await settlePlayer(tester);
      final line = find.descendant(
        of: find.byType(PlayerLyricPreview),
        matching: find.text('First lyric'),
      );
      // Without lyrics on screen, opening the player reads no SAF document.
      expect(metadataReads, isEmpty);

      // Direct SAF playback publishes no resolved copy, so the lyric line
      // reads the document itself.
      container.read(settingsProvider.notifier).setPlayerShowLyricSnippet(true);
      await settlePlayer(tester);
      expect(metadataReads, ['content://library/first.flac']);
      expect(line, findsOneWidget);
      // So does the next song, while the line is on.
      mediaItems.add(item('second'));
      await settlePlayer(tester);
      expect(metadataReads.last, 'content://library/second.flac');
      final next = find.descendant(
        of: find.byType(PlayerLyricPreview),
        matching: find.text('Second lyric'),
      );
      expect(next, findsOneWidget);

      await tester.tap(next);
      await settlePlayer(tester);
      expect(next, findsNothing, reason: 'The full lyrics replace the line');
      expect(tester.takeException(), isNull);
    });
  }

  for (final height in [780.0, 520.0]) {
    testWidgets(
      'manual lyric scrolling keeps its viewport stable while controls animate (height: $height)',
      (tester) async {
        final clarity = ValueNotifier(0.5);
        addTearDown(clarity.dispose);
        metadataOverrides['lyrics'] = List.generate(
          20,
          (index) =>
              '[00:${(index * 3).toString().padLeft(2, '0')}.00]Lyric $index with several words on this line',
        ).join('\n');
        await pumpNowPlaying(
          tester,
          theme: MornyeTheme.build(Brightness.dark),
          size: Size(393, height),
          playback: PlaybackState(updatePosition: const Duration(seconds: 30)),
          wrapPlayer: (player) => ValueListenableBuilder<double>(
            valueListenable: clarity,
            builder: (context, value, child) => Theme(
              data: MornyeTheme.build(Brightness.dark, glassClarity: value),
              child: child!,
            ),
            child: player,
          ),
        );
        mediaItems.add(item('many'));
        await settlePlayer(tester);
        await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
        await settlePlayer(tester);
        final list = find.bySubtype<ListView>();
        final bounds = tester.getRect(list);
        final scrollable = find.descendant(
          of: list,
          matching: find.byType(Scrollable),
        );
        final state = tester.state<ScrollableState>(scrollable);
        final initialOffset = state.position.pixels;
        final headerTop = tester.getTopLeft(find.text('Second')).dy;
        final transport = find.byWidgetPredicate(
          (widget) =>
              widget is MornyePlaybackButton &&
              const [
                CupertinoIcons.play_fill,
                CupertinoIcons.backward_fill,
                CupertinoIcons.forward_fill,
              ].contains(widget.icon),
        );
        expect(transport.hitTestable(), findsNWidgets(3));
        final touch = await tester.startGesture(
          Offset(bounds.center.dx, bounds.top + 100),
        );
        await touch.moveBy(const Offset(0, -20));
        await tester.pump();
        await touch.moveBy(const Offset(0, -60));
        await tester.pump();
        final hiddenOffset = state.position.pixels;
        expect(hiddenOffset, greaterThan(initialOffset));
        expect(transport.hitTestable(), findsNothing);
        // An inherited appearance update must not reset playback following
        // while the user owns the scroll position.
        clarity.value = 0.6;
        await tester.pump();
        await tester.pump();
        expect(state.position.pixels, closeTo(hiddenOffset, 0.01));
        for (var frame = 0; frame < 3; frame++) {
          await tester.pump(const Duration(milliseconds: 40));
          expect(tester.getRect(list), bounds);
          expect(tester.state<ScrollableState>(scrollable), same(state));
          expect(state.position.pixels, closeTo(hiddenOffset, 0.01));
        }

        // A held drag must not expire the manual-scroll pause, even if the
        // finger has not changed direction for longer than its idle timeout.
        await tester.pump(const Duration(seconds: 5));
        await tester.pump(const Duration(milliseconds: 400));
        expect(state.position.pixels, closeTo(hiddenOffset, 0.01));

        // Continue the same drag and reverse while controls reappear.
        await touch.moveBy(const Offset(0, -32));
        await tester.pump();
        expect(state.position.pixels, closeTo(hiddenOffset + 32, 0.01));
        await touch.moveBy(const Offset(0, 48));
        await tester.pump();
        final restoredOffset = state.position.pixels;
        expect(restoredOffset, closeTo(hiddenOffset - 16, 0.01));
        for (var frame = 0; frame < 10; frame++) {
          await tester.pump(const Duration(milliseconds: 40));
          expect(tester.getRect(list), bounds);
          expect(tester.state<ScrollableState>(scrollable), same(state));
          expect(state.position.pixels, closeTo(restoredOffset, 0.01));
        }
        expect(tester.getTopLeft(find.text('Second')).dy, headerTop);
        expect(transport.hitTestable(), findsNWidgets(3));
        await touch.up();
        await settlePlayer(tester);
        final releasedOffset = state.position.pixels;
        clarity.value = 0.5;
        await tester.pump();
        await settlePlayer(tester);
        expect(state.position.pixels, closeTo(releasedOffset, 0.01));
        await tester.pump(const Duration(seconds: 3));

        // Starting another drag cancels the previous idle timeout. It must
        // remain paused through further scrolling in the same direction.
        final nextTouch = await tester.startGesture(
          Offset(bounds.center.dx, bounds.top + 100),
        );
        await nextTouch.moveBy(const Offset(0, -20));
        await tester.pump();
        await nextTouch.moveBy(const Offset(0, -40));
        await tester.pump();
        final nextOffset = state.position.pixels;
        await tester.pump(const Duration(seconds: 5));
        await tester.pump(const Duration(milliseconds: 400));
        expect(state.position.pixels, closeTo(nextOffset, 0.01));
        await nextTouch.up();
        await settlePlayer(tester);
        await tester.pump(const Duration(seconds: 4));
        await settlePlayer(tester);
        expect(state.position.pixels, closeTo(initialOffset, 0.01));
        await tester.pumpWidget(const SizedBox());
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final reducedMotion in [false, true]) {
    testWidgets(
      'lyrics hide controls after five idle seconds and restore on tap (reduced motion: $reducedMotion)',
      (tester) async {
        const lyric = 'First lyric with several words on this line';
        metadataOverrides['lyrics'] = '[00:00.00]$lyric\n[01:00.00]Second line';
        await pumpNowPlaying(
          tester,
          theme: MornyeTheme.build(Brightness.dark),
          size: const Size(393, 852),
          playback: PlaybackState(playing: true),
          wrapPlayer: (player) => Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: reducedMotion),
              child: player,
            ),
          ),
        );
        mediaItems.add(item('many'));
        await settlePlayer(tester);
        final lyricsButton = findAppIcon(CupertinoIcons.quote_bubble);
        final queueButton = findAppIcon(CupertinoIcons.list_bullet);
        final play = find.widgetWithIcon(
          MornyePlaybackButton,
          CupertinoIcons.pause_fill,
        );
        final volume = find.byType(PlayerVolumeControl);
        await tester.tap(lyricsButton);
        await tester.pump();
        await completeLyrics(tester);
        await tester.pump(const Duration(milliseconds: 4900));
        expect(play.hitTestable(), findsOneWidget);
        final list = find.bySubtype<ListView>();
        final originalHeight = tester.getSize(list).height;
        final originalTop = tester.getTopLeft(find.text(lyric)).dy;
        await tester.pump(const Duration(milliseconds: 100));
        for (var frame = 0; frame < 10; frame++) {
          await tester.pump(const Duration(milliseconds: 40));
          expect(
            tester.getTopLeft(find.text(lyric)).dy,
            closeTo(originalTop, 1),
          );
        }
        await settlePlayer(tester);
        expect(play.hitTestable(), findsNothing);
        expect(volume.hitTestable(), findsNothing);
        expect(lyricsButton.hitTestable(), findsNothing);
        expect(queueButton.hitTestable(), findsNothing);
        expect(tester.getSize(list).height, originalHeight);
        expect(
          find.byKey(const ValueKey('player-track-header')).hitTestable(),
          findsOneWidget,
        );

        Future<void> reveal() async {
          final bounds = tester.getRect(list);
          await tester.tapAt(Offset(bounds.right - 6, bounds.top + 10));
          for (var frame = 0; frame < 10; frame++) {
            await tester.pump(const Duration(milliseconds: 40));
            expect(
              tester.getTopLeft(find.text(lyric)).dy,
              closeTo(originalTop, 1),
            );
          }
          await settlePlayer(tester);
          expect(play.hitTestable(), findsOneWidget);
          expect(lyricsButton.hitTestable(), findsOneWidget);
        }

        await reveal();
        final slider = find.descendant(
          of: volume,
          matching: find.byType(Slider),
        );
        final touch = await tester.startGesture(tester.getCenter(slider));
        await tester.pump(const Duration(seconds: 5));
        expect(volume.hitTestable(), findsOneWidget);
        await touch.up();
        await tester.pump(const Duration(milliseconds: 4900));
        expect(volume.hitTestable(), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 100));
        await settlePlayer(tester);
        expect(volume.hitTestable(), findsNothing);

        await reveal();
        await tester.tap(queueButton.hitTestable());
        await settlePlayer(tester);
        await tester.pump(const Duration(seconds: 6));
        expect(play.hitTestable(), findsOneWidget);
        expect(queueButton.hitTestable(), findsOneWidget);
        await tester.tap(queueButton.hitTestable());
        await settlePlayer(tester);
        await tester.pump(const Duration(seconds: 6));
        expect(play.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final landscape in [false, true]) {
    testWidgets(
      'paused lyrics keep controls visible and resume gets five seconds (landscape: $landscape)',
      (tester) async {
        final playback = StreamController<PlaybackState>();
        addTearDown(playback.close);
        await pumpNowPlaying(
          tester,
          theme: MornyeTheme.build(Brightness.dark),
          size: landscape ? const Size(852, 393) : const Size(393, 852),
          playbackEvents: playback.stream,
        );
        playback.add(PlaybackState(playing: false));
        mediaItems.add(item('many'));
        await settlePlayer(tester);
        final lyricsButton = findAppIcon(CupertinoIcons.quote_bubble);
        await tester.tap(lyricsButton);
        await settlePlayer(tester);
        await tester.pump(const Duration(seconds: 6));
        expect(lyricsButton.hitTestable(), findsOneWidget);

        playback.add(PlaybackState(playing: true));
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 4900));
        expect(lyricsButton.hitTestable(), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 100));
        await settlePlayer(tester);
        expect(lyricsButton.hitTestable(), findsNothing);

        playback.add(PlaybackState(playing: false));
        await settlePlayer(tester);
        expect(lyricsButton.hitTestable(), findsOneWidget);
        await tester.pump(const Duration(seconds: 6));
        expect(lyricsButton.hitTestable(), findsOneWidget);

        // Pausing during the countdown must cancel the pending hide too.
        playback.add(PlaybackState(playing: true));
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(seconds: 3));
        playback.add(PlaybackState(playing: false));
        await settlePlayer(tester);
        await tester.pump(const Duration(seconds: 6));
        expect(lyricsButton.hitTestable(), findsOneWidget);

        playback.add(PlaybackState(playing: true));
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 4900));
        expect(lyricsButton.hitTestable(), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 100));
        await settlePlayer(tester);
        expect(lyricsButton.hitTestable(), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final mornye in [false, true]) {
    for (final landscape in [false, true]) {
      testWidgets('automatic fullscreen lyrics follows the saved option '
          '(Mornye: $mornye, landscape: $landscape)', (tester) async {
        metadataOverrides['lyrics'] = List.generate(
          20,
          (index) => '[00:${index.toString().padLeft(2, '0')}.00]Line $index',
        ).join('\n');
        await pumpNowPlaying(
          tester,
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
          size: landscape ? const Size(852, 393) : const Size(393, 852),
          playback: PlaybackState(playing: true),
        );
        mediaItems.add(item('many'));
        await settlePlayer(tester);
        final settings = ProviderScope.containerOf(
          tester.element(find.byType(NowPlayingScreen)),
        ).read(settingsProvider.notifier);
        settings.setAutoHideLyricsControls(false);
        if (!mornye && landscape) settings.setLandscapeLyricsArtwork(true);
        await settlePlayer(tester);
        final toggle = mornye
            ? findAppIcon(CupertinoIcons.quote_bubble)
            : find.byKey(const ValueKey('material-lyrics-toggle'));
        await tester.tap(toggle);
        await settlePlayer(tester);
        await tester.pump(const Duration(seconds: 6));
        expect(toggle.hitTestable(), findsOneWidget);

        // The setting controls the timer. Only Mornye's landscape player
        // uses an artwork tap instead of the lyrics scroll gesture here.
        await tester.drag(find.bySubtype<ListView>(), const Offset(0, -100));
        await settlePlayer(tester);
        if (!mornye || !landscape) {
          expect(toggle.hitTestable(), findsNothing);
          final bounds = tester.getRect(find.bySubtype<ListView>());
          await tester.tapAt(Offset(bounds.right - 6, bounds.top + 10));
          await settlePlayer(tester);
        }
        expect(toggle.hitTestable(), findsOneWidget);

        settings.setAutoHideLyricsControls(true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 4900));
        expect(toggle.hitTestable(), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 100));
        await settlePlayer(tester);
        expect(toggle.hitTestable(), findsNothing);

        // A live change reveals already hidden controls immediately.
        settings.setAutoHideLyricsControls(false);
        await settlePlayer(tester);
        expect(toggle.hitTestable(), findsOneWidget);
        await tester.pump(const Duration(seconds: 6));
        expect(toggle.hitTestable(), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final mornye in [false, true]) {
    for (final (accessible, playing) in [
      (false, false),
      (false, true),
      (true, false),
      (true, true),
    ]) {
      testWidgets('manual fullscreen lyrics works without an idle timer '
          '(Mornye: $mornye, accessible: $accessible, playing: $playing)', (
        tester,
      ) async {
        metadataOverrides['lyrics'] = List.generate(
          20,
          (index) => '[00:${index.toString().padLeft(2, '0')}.00]Line $index',
        ).join('\n');
        await pumpNowPlaying(
          tester,
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
          size: const Size(393, 852),
          playback: PlaybackState(playing: playing),
          wrapPlayer: (player) => Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(accessibleNavigation: accessible),
              child: player,
            ),
          ),
        );
        mediaItems.add(item('many'));
        await settlePlayer(tester);
        if (!accessible) {
          ProviderScope.containerOf(
            tester.element(find.byType(NowPlayingScreen)),
          ).read(settingsProvider.notifier).setAutoHideLyricsControls(false);
          await settlePlayer(tester);
        }
        final toggle = mornye
            ? findAppIcon(CupertinoIcons.quote_bubble)
            : find.byKey(const ValueKey('material-lyrics-toggle'));
        await tester.tap(toggle);
        await settlePlayer(tester);
        await tester.pump(const Duration(seconds: 6));
        expect(toggle.hitTestable(), findsOneWidget);

        final list = find.bySubtype<ListView>();
        await tester.drag(list, const Offset(0, -100));
        await settlePlayer(tester);
        expect(toggle.hitTestable(), findsNothing);
        expect(find.byType(PlayerVolumeControl).hitTestable(), findsNothing);

        // A viewport update must preserve the user's manual choice.
        tester.view.physicalSize = const Size(393, 854);
        await settlePlayer(tester);
        expect(toggle.hitTestable(), findsNothing);
        final bounds = tester.getRect(list);
        await tester.tapAt(Offset(bounds.right - 6, bounds.top + 10));
        await settlePlayer(tester);
        expect(toggle.hitTestable(), findsOneWidget);

        await tester.drag(list, const Offset(0, -100));
        await settlePlayer(tester);
        expect(toggle.hitTestable(), findsNothing);
        await tester.drag(list, const Offset(0, 100));
        await settlePlayer(tester);
        expect(toggle.hitTestable(), findsOneWidget);
        await tester.pump(const Duration(seconds: 6));
        expect(toggle.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final mornye in [false, true]) {
    for (final landscape in [false, true]) {
      testWidgets('fullscreen lyrics countdown survives viewport updates '
          '(Mornye: $mornye, landscape: $landscape)', (tester) async {
        final size = landscape ? const Size(852, 393) : const Size(393, 852);
        await pumpNowPlaying(
          tester,
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
          size: size,
          playback: PlaybackState(playing: true),
        );
        mediaItems.add(item('many'));
        await settlePlayer(tester);
        if (!mornye && landscape) {
          ProviderScope.containerOf(
            tester.element(find.byType(NowPlayingScreen)),
          ).read(settingsProvider.notifier).setLandscapeLyricsArtwork(true);
          await settlePlayer(tester);
        }
        final toggle = mornye
            ? findAppIcon(CupertinoIcons.quote_bubble)
            : find.byKey(const ValueKey('material-lyrics-toggle'));
        await tester.tap(toggle);
        await settlePlayer(tester);
        // Window metrics can change without any touch, for example while
        // system chrome adjusts the available viewport.
        for (var second = 0; second < 6; second++) {
          await tester.pump(const Duration(seconds: 1));
          tester.view.physicalSize = Size(
            size.width,
            size.height + (second.isEven ? 2 : 0),
          );
          await tester.pump();
        }
        await settlePlayer(tester);
        expect(toggle.hitTestable(), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('Mornye fullscreen lyrics survives playback ticks on its route', (
    tester,
  ) async {
    final playback = StreamController<PlaybackState>.broadcast();
    addTearDown(playback.close);
    metadataOverrides['lyrics'] = List.generate(
      20,
      (index) => '[00:${index.toString().padLeft(2, '0')}.00]Line $index',
    ).join('\n');
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.dark),
      size: const Size(393, 852),
      playbackEvents: playback.stream,
      wrapPlayer: (player) => Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () =>
                Navigator.of(context).push(NowPlayingRoute(child: player)),
            child: const Text('Open player'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open player'));
    await settlePlayer(tester);
    mediaItems.add(item('many'));
    playback.add(PlaybackState(playing: true));
    await settlePlayer(tester);
    final toggle = findAppIcon(CupertinoIcons.quote_bubble);
    await tester.tap(toggle);
    await settlePlayer(tester);
    for (var tick = 1; tick <= 12; tick++) {
      await tester.pump(const Duration(milliseconds: 500));
      playback.add(
        PlaybackState(
          playing: true,
          updatePosition: Duration(milliseconds: tick * 500),
        ),
      );
      await tester.pump();
    }
    await settlePlayer(tester);
    expect(toggle.hitTestable(), findsNothing);
    expect(find.byType(PlayerVolumeControl).hitTestable(), findsNothing);
    expect(find.byType(PlayerPlaybackControls).hitTestable(), findsNothing);

    final bounds = tester.getRect(find.bySubtype<ListView>());
    await tester.tapAt(Offset(bounds.right - 6, bounds.top + 10));
    await settlePlayer(tester);
    expect(toggle.hitTestable(), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await settlePlayer(tester);
    expect(toggle.hitTestable(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fullscreen lyrics starts when landscape artwork is enabled', (
    tester,
  ) async {
    await pumpNowPlaying(
      tester,
      theme: AppTheme.light(),
      size: const Size(852, 393),
      playback: PlaybackState(playing: true),
    );
    mediaItems.add(item('many'));
    await settlePlayer(tester);
    final toggle = find.byKey(const ValueKey('material-lyrics-toggle'));
    await tester.tap(toggle);
    await settlePlayer(tester);
    await tester.pump(const Duration(seconds: 6));
    expect(toggle.hitTestable(), findsOneWidget);

    ProviderScope.containerOf(
      tester.element(find.byType(NowPlayingScreen)),
    ).read(settingsProvider.notifier).setLandscapeLyricsArtwork(true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    await settlePlayer(tester);
    expect(toggle.hitTestable(), findsNothing);
    final settings = ProviderScope.containerOf(
      tester.element(find.byType(NowPlayingScreen)),
    ).read(settingsProvider.notifier);
    settings.setLandscapeLyricsArtwork(false);
    await settlePlayer(tester);
    expect(toggle.hitTestable(), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    expect(toggle.hitTestable(), findsOneWidget);
    settings.setLandscapeLyricsArtwork(true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    await settlePlayer(tester);
    expect(toggle.hitTestable(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final landscape in [false, true]) {
    testWidgets(
      'Material lyrics fill the player while idle (landscape: $landscape)',
      (tester) async {
        metadataOverrides['lyrics'] =
            '[00:00.00]First lyric\n[01:00.00]Second line';
        await pumpNowPlaying(
          tester,
          theme: AppTheme.light(),
          size: landscape ? const Size(852, 393) : const Size(393, 852),
          playback: PlaybackState(playing: true),
        );
        mediaItems.add(item('many'));
        await settlePlayer(tester);
        final lyricsToggle = find.byKey(
          const ValueKey('material-lyrics-toggle'),
        );
        final transport = find.byType(ExpressivePlaybackTransport);
        final minimize = find.byKey(const ValueKey('now-playing-minimize'));
        await tester.tap(lyricsToggle);
        await tester.pump();
        await completeLyrics(tester);
        await tester.pump(const Duration(milliseconds: 4900));
        expect(lyricsToggle.hitTestable(), findsOneWidget);
        final list = find.byType(ListView);
        final height = tester.getSize(list).height;
        await tester.pump(const Duration(milliseconds: 100));
        await settlePlayer(tester);
        if (landscape) {
          // Two panes keep the controls beside the lyrics.
          expect(lyricsToggle.hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
          return;
        }
        expect(lyricsToggle.hitTestable(), findsNothing);
        expect(transport.hitTestable(), findsNothing);
        expect(minimize.hitTestable(), findsNothing);
        // The controls fold away and the lyrics take their room.
        expect(tester.getSize(list).height, greaterThan(height + 200));

        final bounds = tester.getRect(list);
        await tester.tapAt(Offset(bounds.right - 6, bounds.top + 10));
        await settlePlayer(tester);
        expect(lyricsToggle.hitTestable(), findsOneWidget);
        expect(transport.hitTestable(), findsOneWidget);
        expect(minimize.hitTestable(), findsOneWidget);
        expect(tester.getSize(list).height, closeTo(height, 1));

        // Leaving the lyrics shows the cover with its controls.
        await tester.pump(const Duration(seconds: 6));
        await settlePlayer(tester);
        expect(lyricsToggle.hitTestable(), findsNothing);
        await tester.tapAt(Offset(bounds.right - 6, bounds.top + 10));
        await settlePlayer(tester);
        await tester.tap(lyricsToggle);
        await settlePlayer(tester);
        expect(find.byType(ListView), findsNothing);
        await tester.pump(const Duration(seconds: 6));
        expect(transport.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final size in [const Size(852, 393), const Size(960, 432)]) {
    for (final reducedMotion in [false, true]) {
      testWidgets('immersive Material landscape centers within safe insets '
          '($size, reduced motion: $reducedMotion)', (tester) async {
        const insets = EdgeInsets.fromLTRB(20, 24, 0, 16);
        metadataOverrides['lyrics'] =
            '[00:00.00]First lyric\n[01:00.00]Second line';
        await pumpNowPlaying(
          tester,
          theme: AppTheme.light(),
          size: size,
          playback: PlaybackState(playing: true),
          wrapPlayer: (player) => Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                padding: insets,
                viewPadding: insets,
                disableAnimations: reducedMotion,
              ),
              child: player,
            ),
          ),
        );
        mediaItems.add(item('many'));
        await settlePlayer(tester);
        ProviderScope.containerOf(
          tester.element(find.byType(NowPlayingScreen)),
        ).read(settingsProvider.notifier).setLandscapeLyricsArtwork(true);
        await settlePlayer(tester);
        final toggle = find.byKey(const ValueKey('material-lyrics-toggle'));
        await tester.tap(toggle);
        await tester.pump();
        await completeLyrics(tester);
        final layout = find.byKey(
          const ValueKey('material-landscape-artwork-lyrics'),
        );
        final spacer = find.byKey(
          const ValueKey('material-landscape-toolbar-space'),
        );
        expect(
          tester.getRect(layout).top,
          closeTo(insets.top + kToolbarHeight, 1),
        );
        await tester.pump(const Duration(seconds: 5));
        await settlePlayer(tester);
        expect(toggle.hitTestable(), findsNothing);
        expect(tester.getSize(spacer).height, closeTo(0, 0.01));
        expect(tester.getRect(layout).top, closeTo(insets.top, 1));
        final cover = find.descendant(
          of: layout,
          matching: find.byType(PlayerArtwork),
        );
        expect(
          tester.getCenter(cover).dy,
          closeTo((size.height + insets.top - insets.bottom) / 2, 1),
        );
        final lyrics = tester.getRect(find.byType(ListView));
        expect(lyrics.bottom, lessThanOrEqualTo(size.height - insets.bottom));
        await tester.tapAt(Offset(lyrics.right - 6, lyrics.top + 10));
        await settlePlayer(tester);
        expect(toggle.hitTestable(), findsOneWidget);
        expect(tester.getSize(spacer).height, closeTo(kToolbarHeight, 1));
        expect(
          tester.getRect(layout).top,
          closeTo(insets.top + kToolbarHeight, 1),
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('Material landscape artwork beside lyrics hides idle controls', (
    tester,
  ) async {
    metadataOverrides['lyrics'] =
        '[00:00.00]First lyric\n[01:00.00]Second line';
    await pumpNowPlaying(
      tester,
      theme: AppTheme.light(),
      size: const Size(852, 393),
      playback: PlaybackState(playing: true),
    );
    mediaItems.add(item('many'));
    await settlePlayer(tester);
    ProviderScope.containerOf(
      tester.element(find.byType(NowPlayingScreen)),
    ).read(settingsProvider.notifier).setLandscapeLyricsArtwork(true);
    await settlePlayer(tester);
    final lyricsToggle = find.byKey(const ValueKey('material-lyrics-toggle'));
    final minimize = find.byKey(const ValueKey('now-playing-minimize'));
    await tester.tap(lyricsToggle);
    await tester.pump();
    await completeLyrics(tester);
    final list = find.byType(ListView);
    final height = tester.getSize(list).height;
    await tester.pump(const Duration(seconds: 5));
    await settlePlayer(tester);
    expect(lyricsToggle.hitTestable(), findsNothing);
    expect(minimize.hitTestable(), findsNothing);
    // The toolbar fades and the actions row folds away for the lyrics.
    expect(tester.getSize(list).height, greaterThan(height + 40));

    final bounds = tester.getRect(list);
    await tester.tapAt(Offset(bounds.right - 6, bounds.top + 10));
    await settlePlayer(tester);
    expect(lyricsToggle.hitTestable(), findsOneWidget);
    expect(minimize.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Material lyrics stay under the finger as controls fold away', (
    tester,
  ) async {
    final line = await openLyricsAtTenthLine(tester, mornye: false);
    final toggle = find.byKey(const ValueKey('material-lyrics-toggle'));
    final list = find.byType(ListView);
    final bounds = tester.getRect(list);
    final touch = await tester.startGesture(bounds.center);
    await touch.moveBy(const Offset(0, -24));
    await tester.pump();
    await touch.moveBy(const Offset(0, -68));
    await tester.pump();
    final y = tester.getTopLeft(line).dy;
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.getTopLeft(line).dy, closeTo(y, 1));
    }
    expect(toggle.hitTestable(), findsNothing);
    expect(tester.getSize(list).height, greaterThan(bounds.height + 200));
    expect(find.byType(UpNextPage), findsNothing);
    await touch.moveBy(const Offset(0, 44));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(toggle.hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(line).dy, closeTo(y + 44, 1));
    await touch.up();
    await settlePlayer(tester);
    await tester.pump(const Duration(seconds: 5));
    await settlePlayer(tester);
    expect(toggle.hitTestable(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Material lyrics resume the idle timer after closing Up Next', (
    tester,
  ) async {
    await pumpNowPlaying(
      tester,
      theme: AppTheme.dark(),
      size: const Size(400, 869),
      playback: PlaybackState(playing: true),
      queue: [item('many'), item('second')],
    );
    mediaItems.add(item('many'));
    await settlePlayer(tester);
    final toggle = find.byKey(const ValueKey('material-lyrics-toggle'));
    await tester.tap(toggle);
    await settlePlayer(tester);
    final host = tester.state<UpNextHostState>(find.byType(UpNextHost));
    expect(host.open(), isTrue);
    await settlePlayer(tester);
    await tester.pump(const Duration(seconds: 6));
    host.stage.close();
    await settlePlayer(tester);
    expect(toggle.hitTestable(), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await settlePlayer(tester);
    expect(toggle.hitTestable(), findsNothing);
  });

  testWidgets(
    'Material lyrics check Android when accessible navigation sticks',
    (tester) async {
      final service = StreamController<bool>(sync: true);
      addTearDown(service.close);
      await pumpNowPlaying(
        tester,
        theme: AppTheme.dark(),
        size: const Size(400, 869),
        playback: PlaybackState(playing: true),
        accessibilityService: service.stream,
        wrapPlayer: (player) => Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(accessibleNavigation: true),
            child: LyricsAccessibility(child: player),
          ),
        ),
      );
      mediaItems.add(item('many'));
      await settlePlayer(tester);
      final toggle = find.byKey(const ValueKey('material-lyrics-toggle'));
      await tester.tap(toggle);
      await settlePlayer(tester);
      // Until Android confirms the service is off, trust Flutter.
      await tester.pump(const Duration(seconds: 6));
      expect(toggle.hitTestable(), findsOneWidget);
      service.add(false);
      await tester.pump();
      expect(
        LyricsAccessibility.accessibleNavigationOf(
          tester.element(find.byType(NowPlayingScreen)),
        ),
        isFalse,
      );
      await tester.pump(const Duration(milliseconds: 4900));
      expect(toggle.hitTestable(), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 100));
      await settlePlayer(tester);
      expect(toggle.hitTestable(), findsNothing);
      expect(
        find.byType(ExpressivePlaybackTransport).hitTestable(),
        findsNothing,
      );
      expect(
        MediaQuery.accessibleNavigationOf(
          tester.element(find.byType(NowPlayingScreen)),
        ),
        isTrue,
      );

      // A service can start or stop without changing Flutter's flag.
      service.add(true);
      await settlePlayer(tester);
      expect(toggle.hitTestable(), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      expect(toggle.hitTestable(), findsOneWidget);
      service.add(false);
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      await settlePlayer(tester);
      expect(toggle.hitTestable(), findsNothing);
      service.addError(StateError('Service status unavailable'));
      await settlePlayer(tester);
      expect(toggle.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'accessible navigation keeps lyric controls available while idle',
    (tester) async {
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        size: const Size(393, 852),
        playback: PlaybackState(playing: true),
        wrapPlayer: (player) => Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(accessibleNavigation: true),
            child: player,
          ),
        ),
      );
      mediaItems.add(item('many'));
      await settlePlayer(tester);
      await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
      await settlePlayer(tester);
      await tester.pump(const Duration(seconds: 6));
      expect(find.byType(PlayerVolumeControl).hitTestable(), findsOneWidget);
      expect(
        findAppIcon(CupertinoIcons.quote_bubble).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final mornye in [false, true]) {
    for (final landscape in [false, true]) {
      testWidgets('fullscreen lyrics honors an accessible navigation opt-in '
          '(Mornye: $mornye, landscape: $landscape)', (tester) async {
        final accessibility = ValueNotifier(true);
        addTearDown(accessibility.dispose);
        await pumpNowPlaying(
          tester,
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
          size: landscape ? const Size(852, 393) : const Size(393, 852),
          playback: PlaybackState(playing: true),
          wrapPlayer: (player) => ValueListenableBuilder<bool>(
            valueListenable: accessibility,
            child: player,
            builder: (context, accessible, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(accessibleNavigation: accessible),
              child: child!,
            ),
          ),
        );
        mediaItems.add(item('many'));
        await settlePlayer(tester);
        final settings = ProviderScope.containerOf(
          tester.element(find.byType(NowPlayingScreen)),
        ).read(settingsProvider.notifier);
        if (!mornye && landscape) settings.setLandscapeLyricsArtwork(true);
        await settlePlayer(tester);
        final toggle = mornye
            ? findAppIcon(CupertinoIcons.quote_bubble)
            : find.byKey(const ValueKey('material-lyrics-toggle'));
        await tester.tap(toggle);
        await settlePlayer(tester);
        await tester.pump(const Duration(seconds: 6));
        expect(toggle.hitTestable(), findsOneWidget);

        // The stored default is already true, so changing just the explicit
        // accessibility choice must start the countdown while lyrics are open.
        settings.setAutoHideLyricsControls(true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 4900));
        expect(toggle.hitTestable(), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 100));
        await settlePlayer(tester);
        expect(toggle.hitTestable(), findsNothing);
        if (!landscape) {
          expect(find.byType(PlayerVolumeControl).hitTestable(), findsNothing);
        }
        final bounds = tester.getRect(find.bySubtype<ListView>());
        await tester.tapAt(Offset(bounds.right - 6, bounds.top + 10));
        await settlePlayer(tester);
        expect(toggle.hitTestable(), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
        await settlePlayer(tester);
        expect(toggle.hitTestable(), findsNothing);

        // Revoking the opt-in reveals the controls without leaving lyrics.
        settings.setAutoHideLyricsControls(false);
        await settlePlayer(tester);
        expect(toggle.hitTestable(), findsOneWidget);
        await tester.pump(const Duration(seconds: 6));
        expect(toggle.hitTestable(), findsOneWidget);
        accessibility.value = false;
        await tester.pump();
        settings.setAutoHideLyricsControls(true);
        await tester.pump();
        // A choice made without accessibility must still apply if Android
        // reports accessible navigation after returning to the player.
        accessibility.value = true;
        await tester.pump();
        await tester.pump(const Duration(seconds: 5));
        await settlePlayer(tester);
        expect(toggle.hitTestable(), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('Mornye player background does not reveal the page below', (
    tester,
  ) async {
    final background = ValueNotifier<Color>(Colors.white);
    addTearDown(background.dispose);
    final capture = GlobalKey();
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.light),
      size: const Size(393, 780),
      wrapPlayer: (player) => RepaintBoundary(
        key: capture,
        child: ValueListenableBuilder<Color>(
          valueListenable: background,
          child: player,
          builder: (context, color, child) => Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: color),
              child!,
            ],
          ),
        ),
      ),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);

    Future<List<int>?> edgePixel() => tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(capture),
      );
      final image = await boundary.toImage();
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final offset = (image.width + 1) * 4;
      final pixel = List<int>.generate(4, (i) => bytes.getUint8(offset + i));
      image.dispose();
      return pixel;
    });

    final onWhite = await edgePixel();
    background.value = Colors.red;
    await settlePlayer(tester);
    expect(await edgePixel(), onWhite);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Mornye player menu floats above its button and retains dark colors',
    (tester) async {
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.light),
        size: const Size(393, 780),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      final moreButton = findAppIcon(CupertinoIcons.ellipsis).hitTestable();
      final anchor = tester.getRect(moreButton);
      await tester.tap(moreButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final panel = find.byType(MornyePlayerActionsSheet);
      final enteringWidth = tester.getSize(panel).width;
      await settlePlayer(tester);
      expect(tester.getSize(panel).width, enteringWidth);
      expect(tester.getRect(panel).bottom, lessThan(anchor.top));
      expect(tester.getRect(panel).width, 280);
      expect(find.byType(BottomSheet), findsNothing);
      expect(Theme.of(tester.element(panel)).brightness, Brightness.dark);
      // Clear glass: the page behind colours it, not the cover's average.
      final glass = find.descendant(
        of: panel,
        matching: find.byType(MornyeGlassPanel),
      );
      expect(tester.widget<MornyeGlassPanel>(glass.first).strongTint, isFalse);
      expect(
        Theme.of(
          tester.element(glass.first),
        ).extension<MornyeTheme>()?.chromeSurface,
        isNull,
      );
      expect(
        tester.widget<Text>(find.text('Go to Album')).style?.color,
        Colors.white,
      );
      expect(findAppIcon(CupertinoIcons.square_stack), findsOneWidget);
      expect(findAppIcon(CupertinoIcons.moon_zzz), findsOneWidget);
      expect(findAppIcon(CupertinoIcons.gear_alt), findsNothing);
      expect(
        find.text(
          AppLocalizations.of(tester.element(panel)).collectionAddToPlaylist,
        ),
        findsOneWidget,
      );
      expect(find.text('Go to Artist'), findsOneWidget);
      expect(find.text('Favorite'), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);
      expect(tester.widget<Text>(find.text('Go to Album')).style?.fontSize, 16);
      await tester.ensureVisible(find.text('Sleep timer'));
      await tester.tap(find.text('Sleep timer'));
      await settlePlayer(tester);
      expect(
        Theme.of(tester.element(find.text('15 minutes'))).brightness,
        Brightness.dark,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Mornye title opens artist and album destinations with subtitles',
    (tester) async {
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        size: const Size(393, 780),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      await tester.tap(find.text('First').hitTestable());
      await settlePlayer(tester);
      expect(find.text('Go to Artist'), findsOneWidget);
      expect(find.text('Go to Album'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(MornyePlayerNavigationMenu),
          matching: find.text('Artist'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(MornyePlayerNavigationMenu),
          matching: find.text('Album'),
        ),
        findsOneWidget,
      );
      await tester.tapAt(const Offset(5, 770));
      await settlePlayer(tester);
      expect(find.byType(MornyePlayerNavigationMenu), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Android Details reads full tags from a restored content URI', (
    tester,
  ) async {
    metadataOverrides = {
      'album_artist': 'Album Artist',
      'genre': 'Pop/Rock',
      'composer': 'Composer Name',
      'date': '2025-04-16',
      'track_number': 4,
    };
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(
        Brightness.dark,
      ).copyWith(platform: TargetPlatform.android),
      size: const Size(393, 852),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    expect(metadataReads, isEmpty);

    await tester.tap(findAppIcon(CupertinoIcons.ellipsis).hitTestable());
    await settlePlayer(tester);
    await tester.tap(find.text('Details'));
    await settlePlayer(tester);

    expect(metadataReads, ['content://library/first.flac']);
    final details = tester.widget<MornyePlayerDetailsSheet>(
      find.byType(MornyePlayerDetailsSheet),
    );
    expect(
      details.rows,
      containsAll([
        ('Title', 'First'),
        ('Album', 'Album'),
        ('Album Artist', 'Album Artist'),
        ('Genre', 'Pop/Rock'),
        ('Composer', 'Composer Name'),
        ('Date', '2025-04-16'),
        ('Track #', '4'),
      ]),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Mornye Details keeps long values readable while scrolling', (
    tester,
  ) async {
    final rights = List.filled(10, 'A long copyright value').join(' ');
    metadataOverrides = {
      'title': 'First',
      'artist': 'Artist',
      'album': 'Album',
      'genre': 'Rock',
      'composer': 'Composer',
      'isrc': 'USAAA2600001',
      'copyright': rights,
      'format': 'flac',
      'sample_rate': 96000,
      'bit_depth': 24,
    };
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.light),
      size: const Size(393, 780),
    );
    mediaItems.add(
      item('first').copyWith(extras: {'source': '/library/first.flac'}),
    );
    await settlePlayer(tester);
    await tester.tap(findAppIcon(CupertinoIcons.ellipsis).hitTestable());
    await settlePlayer(tester);
    await tester.tap(find.text('Details'));
    await settlePlayer(tester);
    final sheet = find.byType(MornyePlayerDetailsSheet);
    expect(sheet, findsOneWidget);
    expect(Theme.of(tester.element(sheet)).brightness, Brightness.dark);
    expect(
      find.descendant(of: sheet, matching: find.byType(Card)),
      findsNothing,
    );
    expect(
      find.descendant(of: sheet, matching: find.byType(MornyeGlass)),
      findsNothing,
    );
    // The panel is the shared sheet's, once.
    expect(
      find.ancestor(of: sheet, matching: find.byType(MornyeGlass)),
      findsOneWidget,
    );
    final albumRow = find.widgetWithText(MornyeMetadataRow, 'Album');
    expect(
      find.descendant(of: albumRow, matching: find.text('Album')),
      findsNWidgets(2),
    );
    await tester.scrollUntilVisible(
      find.text(rights),
      200,
      scrollable: find.descendant(of: sheet, matching: find.byType(Scrollable)),
    );
    expect(tester.getSize(find.text(rights)).height, greaterThan(40));
    // Too long for the label's line, so it goes under it.
    expect(
      tester.getTopLeft(find.text(rights)).dy,
      greaterThan(tester.getCenter(find.text('Copyright')).dy),
    );
    Navigator.of(tester.element(sheet)).pop();
    await settlePlayer(tester);
    expect(sheet, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Mornye star shares Library favorites across tracks and compact headers',
    (tester) async {
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.light),
        size: const Size(393, 780),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NowPlayingScreen)),
      );
      final star = findAppIcon(CupertinoIcons.star).hitTestable();
      expect(star, findsOneWidget);
      await tester.tap(star);
      await settlePlayer(tester);
      expect(
        findAppIcon(CupertinoIcons.star_fill).hitTestable(),
        findsOneWidget,
      );
      expect(
        container.read(libraryCollectionsProvider).loved.single.track.id,
        'first',
      );
      await tester.tap(findAppIcon(CupertinoIcons.ellipsis).hitTestable());
      await settlePlayer(tester);
      await tester.tap(find.text('Favorited'));
      await settlePlayer(tester);
      expect(container.read(libraryCollectionsProvider).loved, isEmpty);
      expect(star, findsOneWidget);
      await tester.tap(findAppIcon(CupertinoIcons.ellipsis).hitTestable());
      await settlePlayer(tester);
      await tester.tap(find.text('Favorite'));
      await settlePlayer(tester);
      expect(
        container.read(libraryCollectionsProvider).loved.single.track.id,
        'first',
      );
      await tester.tap(findAppIcon(CupertinoIcons.list_bullet));
      await settlePlayer(tester);
      expect(
        findAppIcon(CupertinoIcons.star_fill).hitTestable(),
        findsOneWidget,
      );
      mediaItems.add(item('second'));
      await settlePlayer(tester);
      expect(findAppIcon(CupertinoIcons.star).hitTestable(), findsOneWidget);
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      expect(
        findAppIcon(CupertinoIcons.star_fill).hitTestable(),
        findsOneWidget,
      );

      // A change from Library must also update the player, without reopening it.
      final track = container
          .read(libraryCollectionsProvider)
          .loved
          .single
          .track;
      await container
          .read(libraryCollectionsProvider.notifier)
          .toggleLoved(track);
      await settlePlayer(tester);
      expect(findAppIcon(CupertinoIcons.star).hitTestable(), findsOneWidget);
      expect(
        find.byType(MornyePlayerFavoriteButton).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Material Now Playing menu loves the song and adds it to a '
      'playlist', (tester) async {
    await pumpNowPlaying(tester, size: const Size(393, 780));
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(NowPlayingScreen)),
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(NowPlayingScreen)),
    );
    final sheet = find.byType(BottomSheet);
    Finder row(String title) =>
        find.descendant(of: sheet, matching: find.text(title));
    // The page itself stays without a heart: the menu holds it.
    expect(findAppIcon(Icons.favorite_border), findsNothing);

    await tester.tap(findAppIcon(Icons.more_vert));
    await settlePlayer(tester);
    // The heart and the playlists stand right under the cover.
    final heart = find.byKey(const ValueKey('song-menu-love'));
    final playlists = find.byKey(const ValueKey('song-menu-addToPlaylist'));
    expect(
      tester.getTopLeft(heart).dx,
      lessThan(tester.getTopLeft(playlists).dx),
    );
    expect(
      tester.getTopLeft(playlists).dy,
      lessThan(tester.getTopLeft(row('Go to Album')).dy),
    );
    expect(row(l10n.songMenuLove), findsOneWidget);
    await tester.tap(heart);
    await settlePlayer(tester);
    expect(
      container.read(libraryCollectionsProvider).loved.single.track.id,
      'first',
    );

    // The menu stays, its heart filled.
    expect(row(l10n.songMenuLove), findsNothing);
    expect(row(l10n.songMenuLoved), findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: findAppIcon(Icons.favorite)),
      findsOneWidget,
    );
    await tester.tap(heart);
    await settlePlayer(tester);
    expect(container.read(libraryCollectionsProvider).loved, isEmpty);

    await tester.tap(playlists);
    // The picker keeps loading playlists here, so it never settles.
    await pumpFrames(tester);
    // The picker is the menu's next page.
    expect(find.text('Go to Album'), findsNothing);
    final picker = find.descendant(
      of: sheet,
      matching: find.byType(PlaylistPocketSheet),
    );
    expect(
      tester.widget<PlaylistPocketSheet>(picker).tracks.single.id,
      'first',
    );
    expect(row(l10n.collectionAddToPlaylist), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final layout in ['material', 'portrait', 'landscape']) {
    testWidgets('instrumental dots follow intro, break and seeks ($layout)', (
      tester,
    ) async {
      metadataOverrides['lyrics'] = '''
[00:09.00]First vocal
[00:12.00]
[00:21.00]Last vocal
[00:25.00]
''';
      final playback = StreamController<PlaybackState>.broadcast();
      addTearDown(playback.close);
      await pumpNowPlaying(
        tester,
        theme: layout == 'material' ? null : MornyeTheme.build(Brightness.dark),
        size: layout == 'landscape'
            ? const Size(852, 393)
            : const Size(393, 852),
        playbackEvents: playback.stream,
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      if (layout == 'material') {
        await tester.tap(find.byKey(const ValueKey('material-lyrics-toggle')));
      } else {
        await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
      }
      await settlePlayer(tester);

      Future<void> positionAt(
        int seconds, {
        bool playing = false,
        AudioProcessingState state = AudioProcessingState.ready,
      }) async {
        playback.add(
          PlaybackState(
            processingState: state,
            playing: playing,
            updatePosition: Duration(seconds: seconds),
          ),
        );
        if (state == AudioProcessingState.ready && !playing) {
          await settlePlayer(tester);
        } else {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
        }
      }

      List<double> dotAlphas() => List.generate(3, (index) {
        final dot = tester.widget<AnimatedContainer>(
          find.byKey(ValueKey('lyric-gap-dot-$index')),
        );
        return (dot.decoration! as BoxDecoration).color!.a;
      });

      if (layout != 'material') {
        // Before playback, the countdown must reserve no blank row. Its
        // entrance pushes the upcoming vocal down instead of jumping it.
        expect(find.byType(LyricGapIndicator), findsNothing);
        final firstVocal = find.text('First vocal');
        final before = tester.getTopLeft(firstVocal).dy;
        playback.add(
          PlaybackState(
            processingState: AudioProcessingState.ready,
            updatePosition: const Duration(seconds: 3),
          ),
        );
        await tester.pump();
        await tester.pump();
        var previous = before;
        for (var frame = 0; frame < 4; frame++) {
          await tester.pump(const Duration(milliseconds: 80));
          final top = tester.getTopLeft(firstVocal).dy;
          expect(top, greaterThan(previous));
          expect(top - before, lessThan(56));
          previous = top;
        }
        await settlePlayer(tester);
        expect(tester.getTopLeft(firstVocal).dy - before, closeTo(56, 0.1));
      }

      for (final (seconds, expected) in [
        (3, [1.0, 0.25, 0.25]),
        (6, [1.0, 1.0, 0.25]),
        (15, [1.0, 0.25, 0.25]),
        (18, [1.0, 1.0, 0.25]),
        (6, [1.0, 1.0, 0.25]),
      ]) {
        await positionAt(seconds);
        expect(find.byType(LyricGapIndicator).hitTestable(), findsOneWidget);
        expect(dotAlphas(), expected);
        if (layout != 'material') {
          final blur = tester.widget<LyricBlur>(
            find
                .ancestor(
                  of: find.text(seconds >= 12 ? 'Last vocal' : 'First vocal'),
                  matching: find.byType(LyricBlur),
                )
                .first,
          );
          expect(blur.sigma, greaterThan(0));
        }
      }

      final firstDot = find.byKey(const ValueKey('lyric-gap-dot-0'));
      double dotWidth([int index = 0]) {
        final dot = find.byKey(ValueKey('lyric-gap-dot-$index'));
        return (tester.getBottomRight(dot) - tester.getTopLeft(dot)).dx;
      }

      void expectSynchronizedDots() {
        for (var index = 1; index < 3; index++) {
          expect(dotWidth(index), closeTo(dotWidth(), 0.001));
        }
      }

      final restingWidth = dotWidth();
      final restingCenter = tester.getCenter(firstDot);
      final rowSize = tester.getSize(find.byType(LyricGapIndicator));
      // Leave enough intro time for the slower pulse to grow and shrink.
      await positionAt(3, playing: true);
      await tester.pump(const Duration(milliseconds: 800));
      final filling = dotAlphas();
      final growingWidth = dotWidth();
      expect(growingWidth, greaterThan(restingWidth));
      expectSynchronizedDots();
      await tester.pump(const Duration(milliseconds: 700));
      final peakWidth = dotWidth();
      expect(peakWidth, greaterThan(growingWidth));
      expectSynchronizedDots();
      await tester.pump(const Duration(milliseconds: 1500));
      expect(dotWidth(), lessThan(peakWidth));
      expectSynchronizedDots();
      expect(tester.getCenter(firstDot), restingCenter);
      expect(tester.getSize(find.byType(LyricGapIndicator)), rowSize);
      expect(dotAlphas(), filling);

      // Pause mid-pulse: both the size and countdown must hold their place.
      await tester.pump(const Duration(milliseconds: 900));
      await positionAt(6);
      final pausedWidth = dotWidth();
      await tester.pump(const Duration(seconds: 2));
      expect(dotWidth(), pausedWidth);
      expect(dotAlphas(), [1.0, 1.0, 0.25]);

      await positionAt(6, playing: true, state: AudioProcessingState.buffering);
      expect(find.byType(LyricGapIndicator), findsNothing);
      await positionAt(6);
      expect(dotAlphas(), [1.0, 1.0, 0.25]);
      await tester.pump(const Duration(seconds: 2));
      expect(dotAlphas(), [1.0, 1.0, 0.25]);

      for (final seconds in [9, 21, 25, 40]) {
        await positionAt(seconds);
        expect(find.byType(LyricGapIndicator), findsNothing);
      }
      await positionAt(6);
      expect(find.byType(LyricGapIndicator), findsOneWidget);
      metadataOverrides.clear();
      mediaItems.add(item('second'));
      await settlePlayer(tester);
      expect(find.byType(LyricGapIndicator), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Mornye lyrics stay blurred until playback starts', (
    tester,
  ) async {
    final playback = StreamController<PlaybackState>();
    addTearDown(playback.close);
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.dark),
      size: const Size(393, 780),
      playbackEvents: playback.stream,
    );
    mediaItems.add(item('many'));
    playback.add(
      PlaybackState(
        processingState: AudioProcessingState.loading,
        playing: true,
        updatePosition: const Duration(seconds: 2),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
    await tester.pump();
    await completeLyrics(tester);
    await tester.pump(const Duration(milliseconds: 400));

    void expectLine(String text, {required bool active}) {
      final line = find.text(text);
      final blur = tester.widget<LyricBlur>(
        find.ancestor(of: line, matching: find.byType(LyricBlur)).first,
      );
      final opacity = tester.widget<AnimatedOpacity>(
        find.ancestor(of: line, matching: find.byType(AnimatedOpacity)).first,
      );
      expect(opacity.opacity, active ? 1 : 0.48);
      expect(blur.sigma > 0, !active, reason: '$text: ${blur.sigma}');
    }

    expectLine('First line', active: false);
    expectLine('Second line', active: false);
    expectLine('Third line', active: false);

    playback.add(PlaybackState(processingState: AudioProcessingState.ready));
    await settlePlayer(tester);
    expectLine('First line', active: false);

    playback.add(
      PlaybackState(
        processingState: AudioProcessingState.ready,
        playing: true,
        updatePosition: const Duration(seconds: 2),
      ),
    );
    await tester.pump();
    for (var frame = 0; frame < 4; frame++) {
      await tester.pump(const Duration(milliseconds: 160));
    }
    expectLine('First line', active: false);
    expectLine('Second line', active: true);
    expectLine('Third line', active: false);

    playback.add(
      PlaybackState(
        processingState: AudioProcessingState.ready,
        updatePosition: const Duration(seconds: 2),
      ),
    );
    await settlePlayer(tester);
    expectLine('Second line', active: true);

    playback.add(
      PlaybackState(
        processingState: AudioProcessingState.buffering,
        playing: true,
        updatePosition: const Duration(seconds: 2),
      ),
    );
    await tester.pump();
    for (var frame = 0; frame < 3; frame++) {
      await tester.pump(const Duration(milliseconds: 160));
    }
    expectLine('First line', active: false);
    expectLine('Second line', active: false);
    expectLine('Third line', active: false);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Mornye lyrics keep the active line sharp with bold leading-aligned text',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.light),
        size: const Size(393, 780),
        playback: PlaybackState(updatePosition: const Duration(seconds: 2)),
      );
      mediaItems.add(item('many'));
      await settlePlayer(tester, const Duration(milliseconds: 16));
      await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
      await settlePlayer(tester, const Duration(milliseconds: 16));
      final active = find.text('Second line');
      final inactive = find.text('Third line');
      final activeText = tester.widget<Text>(active);
      expect(activeText.textAlign, TextAlign.start);
      expect(activeText.style?.fontWeight, FontWeight.bold);
      expect(activeText.style?.fontSize, 34);
      expect(tester.getTopLeft(active).dx, tester.getTopLeft(inactive).dx);
      expect(tester.getTopLeft(active).dx, seekTrackBounds(tester).left);
      LyricBlur blur(Finder line) => tester.widget<LyricBlur>(
        find.ancestor(of: line, matching: find.byType(LyricBlur)),
      );
      RenderLyricBlurSnapshot snapshot(Finder line) =>
          tester.renderObject<RenderLyricBlurSnapshot>(
            find.ancestor(
              of: line,
              matching: find.byElementPredicate(
                (element) =>
                    element is RenderObjectElement &&
                    element.renderObject is RenderLyricBlurSnapshot,
              ),
            ),
          );
      expect(blur(active).sigma, 0);
      expect(snapshot(active).debugSnapshot, isNull);
      // The settled defocused line draws one cached blur instead of a filter.
      expect(blur(inactive).sigma, 2.4);
      expect(blur(inactive).settled, isTrue);
      expect(snapshot(inactive).debugSnapshot, isNotNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Mornye queue replaces artwork while volume and playback stay in place',
    (tester) async {
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.light),
        size: const Size(393, 780),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester, const Duration(milliseconds: 16));
      await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
      await settlePlayer(tester, const Duration(milliseconds: 16));
      expect(find.text('First lyric').hitTestable(), findsOneWidget);
      final volume = tester.getRect(find.byType(PlayerVolumeControl));
      await tester.tap(findAppIcon(CupertinoIcons.list_bullet));
      await settlePlayer(tester, const Duration(milliseconds: 16));
      expect(find.byType(MornyePlayerQueue), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expect(tester.getRect(find.byType(PlayerVolumeControl)), volume);
      expect(tester.takeException(), isNull);
      await tester.tap(findAppIcon(CupertinoIcons.list_bullet));
      await tester.pump();
      expect(find.text('First lyric'), findsNothing);
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('First lyric'), findsNothing);
      expect(find.byType(MornyePlayerQueue), findsOneWidget);
      expect(find.byType(MornyePlayerQueue).hitTestable(), findsNothing);
      await settlePlayer(tester, const Duration(milliseconds: 16));
      expect(find.byType(MornyePlayerQueue), findsNothing);
      expect(tester.getRect(find.byType(PlayerVolumeControl)), volume);
    },
  );

  for (final landscape in [false, true]) {
    testWidgets(
      'Mornye title marquee rests while paused (landscape: $landscape)',
      (tester) async {
        const longTitle =
            'I Do Not Want to Talk About It (A Long Album Version)';
        final playbackEvents = StreamController<PlaybackState>.broadcast();
        addTearDown(playbackEvents.close);
        await pumpNowPlaying(
          tester,
          theme: MornyeTheme.build(Brightness.dark),
          size: landscape ? const Size(852, 393) : const Size(393, 852),
          playbackEvents: playbackEvents.stream,
        );
        mediaItems.add(item('first').copyWith(title: longTitle));
        playbackEvents.add(PlaybackState(playing: false));
        await settlePlayer(tester);
        final marquee = find
            .descendant(
              of: find
                  .ancestor(
                    of: find.text(longTitle),
                    matching: find.byType(OverflowMarquee),
                  )
                  .first,
              matching: find.byType(Scrollable),
            )
            .first;
        double offset() =>
            tester.state<ScrollableState>(marquee).position.pixels;

        for (var second = 0; second < 8; second++) {
          await tester.pump(const Duration(seconds: 1));
          expect(offset(), 0);
        }
        playbackEvents.add(PlaybackState(playing: true));
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(seconds: 4));
        await tester.pump(const Duration(milliseconds: 500));
        expect(offset(), greaterThan(0));
        await tester.pumpWidget(const SizedBox());
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Mornye panel switch moves built panels without rebuilding them',
    (tester) async {
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        size: const Size(393, 852),
      );
      mediaItems.add(item('many'));
      await settlePlayer(tester);

      Future<Set<Widget>> switchFrames(IconData icon, Type panel) async {
        await tester.tap(findAppIcon(icon));
        final instances = <Widget>{};
        for (var frame = 0; frame < 24; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          await completeLyrics(tester);
          final found = find.byType(panel);
          if (found.evaluate().isNotEmpty) instances.add(tester.widget(found));
        }
        await settlePlayer(tester);
        return instances;
      }

      expect(
        await switchFrames(CupertinoIcons.quote_bubble, PlayerLyricsSection),
        hasLength(1),
      );
      expect(
        await switchFrames(CupertinoIcons.list_bullet, MornyePlayerQueue),
        hasLength(1),
      );
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    },
  );

  for (final landscape in [false, true]) {
    testWidgets(
      'paused play glyph is smaller without moving controls (landscape: $landscape)',
      (tester) async {
        final playback = StreamController<PlaybackState>();
        addTearDown(playback.close);
        await pumpNowPlaying(
          tester,
          theme: MornyeTheme.build(Brightness.dark),
          size: landscape ? const Size(852, 393) : const Size(393, 852),
          playbackEvents: playback.stream,
        );
        playback.add(PlaybackState(playing: true));
        mediaItems.add(item('first'));
        await settlePlayer(tester);
        final pause = find.widgetWithIcon(
          MornyePlaybackButton,
          CupertinoIcons.pause_fill,
        );
        final pauseBounds = tester.getRect(pause);
        final pauseSize = tester.getSize(
          findAppIcon(CupertinoIcons.pause_fill),
        );
        final previous = findAppIcon(CupertinoIcons.backward_fill);
        final next = findAppIcon(CupertinoIcons.forward_fill);
        final previousBounds = tester.getRect(previous);
        final nextBounds = tester.getRect(next);
        final volumeBounds = tester.getRect(find.byType(PlayerVolumeControl));

        playback.add(PlaybackState(playing: false));
        await settlePlayer(tester);
        final play = find.widgetWithIcon(
          MornyePlaybackButton,
          CupertinoIcons.play_fill,
        );
        final playSize = tester.getSize(findAppIcon(CupertinoIcons.play_fill));
        expect(playSize.width, lessThan(pauseSize.width));
        expect(playSize.width / pauseSize.width, inInclusiveRange(0.85, 0.95));
        expect(tester.getRect(play), pauseBounds);
        expect(tester.getRect(previous), previousBounds);
        expect(tester.getRect(next), nextBounds);
        expect(tester.getRect(find.byType(PlayerVolumeControl)), volumeBounds);

        playback.add(PlaybackState(playing: true));
        await settlePlayer(tester);
        expect(
          tester.getSize(findAppIcon(CupertinoIcons.pause_fill)),
          pauseSize,
        );
        expect(tester.getRect(pause), pauseBounds);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final width in [320.0, 430.0]) {
    testWidgets('Material transport fits a $width dp phone', (tester) async {
      await pumpNowPlaying(
        tester,
        theme: AppTheme.light(),
        size: Size(width, 900),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      // Previous, play-pause and next form the expressive transport row;
      // shuffle and repeat share the footer's toolbar with the lyrics toggle.
      final transport = find.descendant(
        of: find.byType(ExpressivePlaybackTransport),
        matching: find.byType(IconButton),
      );
      final modes = find.descendant(
        of: find.byType(PlayerPlaybackModeToolbar),
        matching: find.byType(InkWell),
      );
      final lyricsToggle = find.byKey(const ValueKey('material-lyrics-toggle'));
      expect(transport, findsNWidgets(3));
      expect(modes, findsNWidgets(2));
      expect(lyricsToggle, findsOneWidget);
      for (final element in [
        ...transport.evaluate(),
        ...modes.evaluate(),
        ...lyricsToggle.evaluate(),
      ]) {
        final bounds = tester.getRect(find.byWidget(element.widget));
        expect(bounds.left, greaterThanOrEqualTo(0));
        expect(bounds.right, lessThanOrEqualTo(width));
        expect(bounds.width, greaterThanOrEqualTo(48));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a selected Material playback mode keeps its connected shape', (
    tester,
  ) async {
    await pumpNowPlaying(
      tester,
      theme: AppTheme.light(),
      playback: PlaybackState(shuffleMode: AudioServiceShuffleMode.all),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    final segments = tester
        .widgetList<Material>(
          find.descendant(
            of: find.byType(PlayerPlaybackModeToolbar),
            matching: find.byType(Material),
          ),
        )
        .toList();
    expect(segments, hasLength(2));
    BorderRadius corners(Material segment) =>
        (segment.shape! as RoundedRectangleBorder).borderRadius.resolve(
          TextDirection.ltr,
        );
    // Round outer ends and small inner corners, selected or not.
    expect(
      corners(segments.first),
      const BorderRadius.horizontal(
        left: Radius.circular(24),
        right: Radius.circular(8),
      ),
    );
    expect(
      corners(segments.last),
      const BorderRadius.horizontal(
        left: Radius.circular(8),
        right: Radius.circular(24),
      ),
    );
    // Shuffle is on and repeat is off.
    expect(segments.first.color, isNot(segments.last.color));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Material cover replacement honors reduced motion immediately', (
    tester,
  ) async {
    await pumpNowPlaying(
      tester,
      theme: AppTheme.dark(),
      wrapPlayer: (player) => MediaQuery(
        data: const MediaQueryData(
          size: Size(1080, 1920),
          disableAnimations: true,
        ),
        child: player,
      ),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    // The card; full screen also draws the cover behind the player.
    ProviderScope.containerOf(
      tester.element(find.byType(NowPlayingScreen)),
    ).read(settingsProvider.notifier).setPlayerCoverStyle('default');
    await settlePlayer(tester);
    mediaItems.add(item('second'));
    await completeLyrics(tester);
    await tester.pump();
    final covers = find.descendant(
      of: find.byType(MaterialPlayerLayout),
      matching: find.byType(PlayerArtwork),
    );
    expect(covers, findsOneWidget);
    // Reduced motion swaps the cover in place, with no fading layers.
    expect(
      find.descendant(of: covers, matching: find.byType(FadeTransition)),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Material song change with the lyric line on moves nothing', (
    tester,
  ) async {
    await pumpNowPlaying(tester, theme: AppTheme.dark());
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    ProviderScope.containerOf(
      tester.element(find.byType(NowPlayingScreen)),
    ).read(settingsProvider.notifier).setPlayerShowLyricSnippet(true);
    await settlePlayer(tester);
    final line = find.descendant(
      of: find.byType(MaterialPlayerLayout),
      matching: find.byType(PlayerLyricPreview),
    );
    expect(tester.getSize(line).height, greaterThan(20));
    final lineState = tester.state(
      find.descendant(of: line, matching: find.byType(AnimatedSwitcher)),
    );
    ({double line, double seek, double cover}) places() => (
      line: tester.getRect(line).top,
      seek: tester.getTopLeft(find.byType(PlaybackSeekSlider)).dy,
      cover: tester
          .getSize(find.byKey(const ValueKey('material-player-cover')))
          .height,
    );
    final rest = places();
    final rowHeight = tester.getSize(line).height;

    // Both songs have synced lyrics and a one-line title. Through the
    // metadata read, the lyrics parse and every frame after, the line's
    // row, the cover and the controls stay where they are.
    mediaItems.add(item('second'));
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(places(), rest, reason: 'frame $frame, loading');
      expect(tester.getSize(line).height, rowHeight);
    }
    await completeLyrics(tester);
    for (var frame = 0; frame < 45; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      await completeLyrics(tester);
      expect(places(), rest, reason: 'frame $frame, loaded');
      expect(tester.getSize(line).height, rowHeight);
    }
    await settlePlayer(tester);
    expect(find.text('Second'), findsWidgets);
    expect(places(), rest);
    // The row is the same one, not a new one built for the next song.
    expect(
      tester.state(
        find.descendant(of: line, matching: find.byType(AnimatedSwitcher)),
      ),
      same(lineState),
    );
    expect(tester.takeException(), isNull);
  });

  for (final size in [
    const Size(320, 568),
    const Size(430, 932),
    const Size(852, 393),
  ]) {
    testWidgets(
      'Material lyrics share the player and keep controls fixed ($size)',
      (tester) async {
        final controller = _SeekController();
        metadataOverrides.addAll({
          'format': 'flac',
          'bit_depth': 16,
          'sample_rate': 44100,
        });
        await pumpNowPlaying(
          tester,
          theme: AppTheme.dark(),
          size: size,
          controller: controller,
          wrapPlayer: (player) => MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(1.3),
            ),
            child: player,
          ),
        );
        mediaItems.add(
          item('first').copyWith(
            title: 'A longer track title that needs more than one line',
            extras: {'source': '/music/first.flac'},
          ),
        );
        await settlePlayer(tester);
        expect(find.byType(PageView), findsNothing);
        final slider = find.byType(PlaybackSeekSlider);
        final play = findByTooltip('Play');
        final toggle = find.byKey(const ValueKey('material-lyrics-toggle'));
        final sliderState = tester.state(slider);
        final sliderBounds = tester.getRect(slider);
        final playBounds = tester.getRect(play);
        expect(sliderBounds.bottom, lessThan(size.height));
        expect(play.hitTestable(), findsOneWidget);

        await tester.tap(toggle);
        await tester.pump();
        for (var frame = 0; frame < 20; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(tester.getRect(slider), sliderBounds);
          expect(tester.getRect(play), playBounds);
          expect(tester.state(slider), same(sliderState));
        }
        await settlePlayer(tester);
        expect(find.text('First lyric').hitTestable(), findsOneWidget);
        expect(
          find.byKey(const ValueKey('material-player-cover')),
          findsNothing,
        );
        expect(play.hitTestable(), findsOneWidget);
        await tester.tapAt(seekTrackBounds(tester).center);
        await tester.pump();
        expect(controller.seeks, hasLength(1));
        expect(controller.seeks.single.inSeconds, closeTo(90, 1));
        controller.completions.single.complete();
        await settlePlayer(tester);

        await tester.tap(toggle);
        await settlePlayer(tester);
        expect(
          find.byKey(const ValueKey('material-player-cover')),
          findsOneWidget,
        );
        expect(find.text('First lyric').hitTestable(), findsNothing);
        expect(tester.getRect(slider), sliderBounds);
        expect(tester.getRect(play), playBounds);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final width in [320.0, 430.0]) {
    testWidgets('a Material phone opens its queue from More at $width', (
      tester,
    ) async {
      final queue = [item('first'), item('second')];
      final controller = _QueueController(
        (index) => mediaItems.add(queue[index]),
      );
      await pumpNowPlaying(
        tester,
        theme: AppTheme.dark(),
        size: Size(width, 852),
        queue: queue,
        controller: controller,
        playback: PlaybackState(
          queueIndex: 0,
          shuffleMode: AudioServiceShuffleMode.all,
          repeatMode: AudioServiceRepeatMode.all,
        ),
      );
      mediaItems.add(queue.first);
      await settlePlayer(tester);
      expect(findAppIcon(Icons.queue_music), findsNothing);
      await tester.tap(findAppIcon(Icons.more_vert));
      await settlePlayer(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: findAppIcon(Icons.queue_music),
        ),
      );
      await settlePlayer(tester);
      // Shuffle and repeat travel along; the queue's own actions sit under
      // one More button.
      final page = find.byType(UpNextPage);
      expect(
        find.descendant(
          of: page,
          matching: find.byType(PlayerPlaybackModeToolbar),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: page,
          matching: find.byKey(const ValueKey('queue-more')),
        ),
        findsOneWidget,
      );
      expect(find.text('Shuffle library'), findsNothing);
      await tester.tap(find.bySemanticsLabel('Second, Artist'));
      await settlePlayer(tester);
      expect(controller.selected, [1]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Mornye player renders Apple-style transport controls', (
    tester,
  ) async {
    await pumpNowPlaying(tester, theme: MornyeTheme.build(Brightness.light));
    mediaItems.add(item('first'));
    await settlePlayer(tester);

    expect(findAppIcon(CupertinoIcons.play_fill), findsOneWidget);
    expect(findAppIcon(CupertinoIcons.backward_fill), findsOneWidget);
    expect(findAppIcon(CupertinoIcons.forward_fill), findsOneWidget);
    expect(find.byType(PlayerVolumeControl), findsOneWidget);
    expect(tester.takeException(), isNull);

    final nextButton = find.widgetWithIcon(
      MornyePlaybackButton,
      CupertinoIcons.forward_fill,
    );
    final nextState = tester.state(nextButton);
    mediaItems.add(item('second'));
    await settlePlayer(tester);
    expect(tester.state(nextButton), same(nextState));
  });

  testWidgets('Mornye elapsed and remaining times roll on the same second', (
    tester,
  ) async {
    final playbackEvents = StreamController<PlaybackState>();
    addTearDown(playbackEvents.close);
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.dark),
      size: const Size(393, 780),
      playbackEvents: playbackEvents.stream,
    );
    mediaItems.add(
      item(
        'first',
      ).copyWith(duration: const Duration(seconds: 180, milliseconds: 600)),
    );

    Future<void> positionAt(int milliseconds) async {
      playbackEvents.add(
        PlaybackState(
          processingState: AudioProcessingState.ready,
          playing: false,
          updatePosition: Duration(milliseconds: milliseconds),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    final elapsed = find.byKey(const ValueKey('elapsed:first'));
    final remaining = find.byKey(const ValueKey('remaining:first'));
    void expectTimes(int elapsedSeconds, int remainingSeconds) {
      expect(
        tester.widget<MornyePlaybackTime>(elapsed).seconds,
        elapsedSeconds,
      );
      expect(
        tester.widget<MornyePlaybackTime>(remaining).seconds,
        remainingSeconds,
      );
    }

    await positionAt(34200);
    await settlePlayer(tester);
    expectTimes(34, 146);
    final transport = tester
        .widgetList<MornyePlaybackButton>(find.byType(MornyePlaybackButton))
        .toList();
    await positionAt(34800);
    expectTimes(34, 146);
    final updatedTransport = tester
        .widgetList<MornyePlaybackButton>(find.byType(MornyePlaybackButton))
        .toList();
    for (var i = 0; i < transport.length; i++) {
      expect(updatedTransport[i], same(transport[i]));
    }

    await positionAt(35000);
    await tester.pump(const Duration(milliseconds: 80));
    expectTimes(35, 145);
    double incomingOffset(Finder label) => tester
        .widget<FractionalTranslation>(
          find
              .ancestor(
                of: find.descendant(of: label, matching: find.text('5')),
                matching: find.byType(FractionalTranslation),
              )
              .first,
        )
        .translation
        .dy;
    expect(incomingOffset(elapsed), greaterThan(0));
    expect(incomingOffset(remaining), -incomingOffset(elapsed));

    // Another position report within this second must not restart either
    // roll, which ends on the first 30 Hz clock tick past its 280 ms.
    await positionAt(35200);
    await tester.pump(const Duration(milliseconds: 240));
    expect(incomingOffset(elapsed), 0);
    expect(incomingOffset(remaining), 0);
    await positionAt(35900);
    expectTimes(35, 145);
    await positionAt(36000);
    expectTimes(36, 144);
    await settlePlayer(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Mornye position ticks and lyric control fades stay local', (
    tester,
  ) async {
    metadataOverrides['lyrics'] = List.generate(
      20,
      (index) => '[0${index ~/ 3}:${index % 3 * 2}0.00]Lyric $index',
    ).join('\n');
    final playbackEvents = StreamController<PlaybackState>();
    addTearDown(playbackEvents.close);
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.dark),
      size: const Size(393, 780),
      playbackEvents: playbackEvents.stream,
    );
    mediaItems.add(item('many'));
    Future<void> positionAt(int milliseconds, {bool playing = false}) async {
      playbackEvents.add(
        PlaybackState(
          processingState: AudioProcessingState.ready,
          playing: playing,
          updatePosition: Duration(milliseconds: milliseconds),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    await positionAt(10000);
    await settlePlayer(tester);
    // The header and transport do not change with the position.
    final unchanged = {
      ...tester.renderObjectList(find.text('Second')),
      ...tester.renderObjectList(find.byType(MornyePlaybackButton)),
    };
    var unchangedPaints = 0;
    final seekTrack = tester.renderObject(find.byType(PlaybackSeekSlider));
    var trackPaints = 0;
    var lyricBuilds = 0;
    debugOnProfilePaint = (object) {
      if (unchanged.contains(object)) unchangedPaints++;
      if (object == seekTrack) trackPaints++;
    };
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is SyncedLyricsView) lyricBuilds++;
    };
    try {
      await positionAt(10500);
      expect(unchangedPaints, 0);
      expect(trackPaints, greaterThan(0));
      // The digits roll between reports without repainting the seek track.
      await positionAt(11000);
      await tester.pump(const Duration(milliseconds: 16));
      unchangedPaints = 0;
      trackPaints = 0;
      for (var frame = 0; frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(unchangedPaints, 0);
      expect(trackPaints, 0);

      // Synced lyrics ignore the covered height that animates while the
      // controls fade out, so only the hiding rebuild reaches the list.
      await positionAt(20000, playing: true);
      await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
      await settlePlayer(tester);
      final hidden = find.byWidgetPredicate(
        (widget) => widget is PlayerLyricsControlsVisibility && widget.hidden,
      );
      expect(hidden, findsNothing);
      lyricBuilds = 0;
      await tester.pump(const Duration(seconds: 5));
      for (var frame = 0; frame < 16; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(hidden, findsWidgets);
      expect(lyricBuilds, lessThanOrEqualTo(1));
    } finally {
      debugOnProfilePaint = null;
      debugOnRebuildDirtyWidget = null;
    }
    expect(tester.takeException(), isNull);
  });

  // The bars a cover screen keeps, at the size of a status bar with a cutout.
  void coverScreenBars(WidgetTester tester) {
    tester.view.viewPadding = const FakeViewPadding(top: 52, bottom: 24);
    tester.view.padding = const FakeViewPadding(top: 52, bottom: 24);
    addTearDown(tester.view.resetViewPadding);
    addTearDown(tester.view.resetPadding);
  }

  // A flip phone's cover screen, upright and sideways, and a larger one.
  for (final size in const [Size(360, 374), Size(374, 360), Size(406, 410)]) {
    testWidgets('Mornye shows the song and its transport on a small squarish '
        'window without scrolling ($size)', (tester) async {
      coverScreenBars(tester);
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(
          Brightness.dark,
        ).copyWith(platform: TargetPlatform.android),
        size: size,
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      // The full screen cover style has no room here either.
      ProviderScope.containerOf(
        tester.element(find.byType(NowPlayingScreen)),
      ).read(settingsProvider.notifier).setPlayerCoverStyle('fullscreen');
      await settlePlayer(tester);
      expect(tester.takeException(), isNull);

      final screen = Offset.zero & size;
      final lyricsButton = tester.getRect(
        findAppIcon(CupertinoIcons.quote_bubble),
      );
      final transport = [
        for (final icon in [
          CupertinoIcons.backward_fill,
          CupertinoIcons.play_fill,
          CupertinoIcons.forward_fill,
        ])
          tester.getRect(find.widgetWithIcon(MornyePlaybackButton, icon)),
      ];
      for (final button in transport) {
        expect(screen.contains(button.topLeft), isTrue, reason: '$button');
        expect(button.right, lessThanOrEqualTo(size.width));
        // Above the bottom actions, never under them.
        expect(button.bottom, lessThanOrEqualTo(lyricsButton.top));
      }
      expect(transport[0].right, lessThanOrEqualTo(transport[1].left));
      expect(transport[1].right, lessThanOrEqualTo(transport[2].left));
      final seek = tester.getRect(find.byType(PlaybackSeekSlider));
      expect(seek.top, greaterThanOrEqualTo(0));
      expect(seek.bottom, lessThanOrEqualTo(transport[1].top));
      // The title is whole, beside the small cover and above the timeline.
      final title = tester.getRect(find.text('First').hitTestable().first);
      expect(title.top, greaterThanOrEqualTo(0));
      expect(title.bottom, lessThanOrEqualTo(seek.top));
      expect(title.width, greaterThan(80));
      expect(lyricsButton.bottom, lessThanOrEqualTo(size.height));

      // The queue takes the transport's room instead of hiding behind it.
      await tester.tap(findAppIcon(CupertinoIcons.list_bullet));
      await settlePlayer(tester);
      expect(tester.takeException(), isNull);
      expect(
        find
            .widgetWithIcon(MornyePlaybackButton, CupertinoIcons.play_fill)
            .hitTestable(),
        findsNothing,
      );
      final queue = tester.getRect(find.byType(MornyePlayerQueue));
      final queueButton = tester.getRect(
        findAppIcon(CupertinoIcons.list_bullet),
      );
      expect(queueButton.top - queue.top, greaterThan(100));

      // Back on the player page the transport returns.
      await tester.tap(findAppIcon(CupertinoIcons.list_bullet));
      await settlePlayer(tester);
      expect(
        find
            .widgetWithIcon(MornyePlaybackButton, CupertinoIcons.play_fill)
            .hitTestable(),
        findsOneWidget,
      );
    });
  }

  for (final size in const [Size(360, 374), Size(374, 360), Size(406, 410)]) {
    testWidgets('Material shows the song and its transport on a small '
        'squarish window without scrolling ($size)', (tester) async {
      coverScreenBars(tester);
      await pumpNowPlaying(tester, theme: AppTheme.dark(), size: size);
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      // The full screen cover style has no room here either.
      ProviderScope.containerOf(
        tester.element(find.byType(NowPlayingScreen)),
      ).read(settingsProvider.notifier).setPlayerCoverStyle('fullscreen');
      await settlePlayer(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(Hero), findsOneWidget);

      final transport = find.descendant(
        of: find.byType(ExpressivePlaybackTransport),
        matching: find.byType(IconButton),
      );
      expect(transport, findsNWidgets(3));
      final seek = tester.getRect(find.byType(PlaybackSeekSlider));
      expect(seek.top, greaterThanOrEqualTo(0));
      for (final element in transport.evaluate()) {
        final button = tester.getRect(find.byWidget(element.widget));
        expect(button.left, greaterThanOrEqualTo(0));
        expect(button.right, lessThanOrEqualTo(size.width));
        expect(button.top, greaterThanOrEqualTo(seek.bottom - 1));
        expect(button.bottom, lessThanOrEqualTo(size.height));
        expect(button.width, greaterThanOrEqualTo(48));
      }
      final title = tester.getRect(find.text('First').hitTestable().first);
      expect(title.top, greaterThanOrEqualTo(0));
      expect(title.bottom, lessThanOrEqualTo(seek.top));
      expect(title.width, greaterThan(80));
      final lyricsToggle = tester.getRect(
        find.byKey(const ValueKey('material-lyrics-toggle')),
      );
      expect(lyricsToggle.bottom, lessThanOrEqualTo(size.height));

      // The lyrics take the whole player, and leaving them brings it back.
      await tester.tap(find.byKey(const ValueKey('material-lyrics-toggle')));
      await settlePlayer(tester);
      expect(tester.takeException(), isNull);
      expect(transport.hitTestable(), findsNothing);
      await tester.tap(find.byKey(const ValueKey('material-lyrics-toggle')));
      await settlePlayer(tester);
      expect(transport.hitTestable(), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Mornye volume stays above the bottom actions on a phone', (
    tester,
  ) async {
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.dark),
      size: const Size(393, 700),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);

    final volume = find.byType(PlayerVolumeControl);
    final lyricsButton = findAppIcon(CupertinoIcons.quote_bubble);
    final slider = find.descendant(of: volume, matching: find.byType(Slider));
    expect(
      tester.getRect(volume).bottom,
      lessThan(tester.getRect(lyricsButton).top),
    );
    expect(tester.getSize(slider).height, greaterThanOrEqualTo(44));
    final gesture = await tester.startGesture(tester.getCenter(slider));
    await gesture.moveBy(const Offset(60, 0));
    await tester.pump(const Duration(milliseconds: 16));
    expect(volumeWrites, isNotEmpty);
    expect(volumeWrites.last, greaterThan(0.5));
    await gesture.up();
    await settlePlayer(tester, const Duration(milliseconds: 16));
    expect(volumeWrites, isNotEmpty);
    expect(volumeWrites.last, greaterThan(0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Mornye landscape opens the player and reveals hidden lyric actions on a bottom tap',
    (tester) async {
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        size: const Size(393, 852),
        playback: PlaybackState(playing: true),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);

      tester.view.physicalSize = const Size(852, 393);
      tester.view.padding = FakeViewPadding(left: 59, right: 59, bottom: 21);
      addTearDown(tester.view.resetPadding);
      await settlePlayer(tester);

      final artwork = find.byType(Hero);
      final volume = find.byType(PlayerVolumeControl);
      final artRect = tester.getRect(artwork);
      expect(artRect.width, closeTo(artRect.height, 0.1));
      expect(artRect.width, greaterThan(140));
      expect(artRect.top, greaterThanOrEqualTo(36));
      final header = find.text('First').hitTestable();
      final lyric = find.text('First lyric').hitTestable();
      expect(header, findsOneWidget);
      expect(lyric, findsNothing);
      expect(tester.getRect(header).left, greaterThan(artRect.right));
      expect(volume.hitTestable(), findsOneWidget);
      expect(
        findAppIcon(CupertinoIcons.quote_bubble).hitTestable(),
        findsOneWidget,
      );
      expect(
        findAppIcon(CupertinoIcons.list_bullet).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      expect(
        findAppIcon(CupertinoIcons.pause_fill).hitTestable(),
        findsOneWidget,
      );
      final volumeSlider = find.descendant(
        of: volume,
        matching: find.byType(Slider),
      );
      final drag = await tester.startGesture(tester.getCenter(volumeSlider));
      await drag.moveBy(const Offset(30, 0));
      await tester.pump(const Duration(seconds: 5));
      expect(volume.hitTestable(), findsOneWidget);
      expect(volumeWrites, isNotEmpty);
      await drag.up();
      await tester.pump(const Duration(seconds: 4));
      await settlePlayer(tester);
      expect(volume.hitTestable(), findsOneWidget);

      await tester.tap(findAppIcon(CupertinoIcons.quote_bubble).hitTestable());
      await settlePlayer(tester);
      expect(volume, findsNothing);
      expect(find.text('First lyric').hitTestable(), findsOneWidget);
      expect(tester.getRect(lyric).left, greaterThan(artRect.right));
      expect(
        tester.getRect(lyric).top,
        greaterThan(tester.getRect(header).bottom),
      );
      await tester.pump(const Duration(seconds: 5));
      await settlePlayer(tester);
      expect(
        findAppIcon(CupertinoIcons.quote_bubble).hitTestable(),
        findsNothing,
      );
      expect(
        findAppIcon(CupertinoIcons.list_bullet).hitTestable(),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('landscape-actions-reveal')));
      await settlePlayer(tester);
      expect(
        findAppIcon(CupertinoIcons.quote_bubble).hitTestable(),
        findsOneWidget,
      );
      await tester.tap(findAppIcon(CupertinoIcons.quote_bubble).hitTestable());
      await settlePlayer(tester);
      expect(volume.hitTestable(), findsOneWidget);
      expect(lyric, findsNothing);
      await tester.tap(findAppIcon(CupertinoIcons.quote_bubble).hitTestable());
      await settlePlayer(tester);

      mediaItems.add(item('second'));
      await settlePlayer(tester);
      expect(find.text('Second lyric').hitTestable(), findsOneWidget);
      expect(find.text('First lyric'), findsNothing);
      tester.view.physicalSize = const Size(393, 852);
      tester.view.resetPadding();
      await settlePlayer(tester);
      expect(
        findAppIcon(CupertinoIcons.quote_bubble).hitTestable(),
        findsOneWidget,
      );
      expect(
        findAppIcon(CupertinoIcons.list_bullet).hitTestable(),
        findsOneWidget,
      );
      expect(
        tester.getRect(artwork).bottom,
        lessThan(tester.getRect(volume).top),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Mornye grows and restores the same motion artwork', (
    tester,
  ) async {
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.dark),
      size: const Size(393, 852),
      motionArtwork: const MotionArtwork('file:///cover.mp4', aspectRatio: 1),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    ProviderScope.containerOf(
      tester.element(find.byType(NowPlayingScreen)),
    ).read(settingsProvider.notifier).setFullScreenMotionArtwork(true);
    await settlePlayer(tester);
    final artwork = find.descendant(
      of: find.byType(MornyePlayerBackground),
      matching: find.byType(MornyePlayerArtwork),
    );
    double height() => tester.getSize(artwork).height;
    expect(height(), 393);
    expect(
      tester.widget<MornyeCoverGlow>(find.byType(MornyeCoverGlow)).preload,
      isFalse,
    );
    for (final growing in [true, false]) {
      await tester.tapAt(const Offset(190, 160));
      await tester.pump();
      final covers = <Widget>{};
      final glows = <Widget>{};
      var previous = height();
      for (var frame = 0; frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(height(), growing ? greaterThan(previous) : lessThan(previous));
        covers.add(tester.widget(artwork));
        glows.add(tester.widget(find.byType(MornyeCoverGlow)));
        previous = height();
      }
      expect(covers, hasLength(1));
      expect(glows, hasLength(1));
      await settlePlayer(tester);
      expect(height(), growing ? 852 : 393);
    }
  });

  testWidgets(
    'Mornye motion cover stays attached throughout opening and closing',
    (tester) async {
      tester.view.padding = FakeViewPadding(top: 59, bottom: 34);
      tester.view.viewPadding = FakeViewPadding(top: 59, bottom: 34);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        size: const Size(393, 852),
        motionArtwork: const MotionArtwork('file:///cover.mp4', aspectRatio: 1),
        wrapPlayer: (_) => Consumer(
          builder: (context, ref, _) {
            ref.watch(currentMediaItemProvider);
            return Scaffold(
              body: Align(
                alignment: Alignment.bottomLeft,
                child: TextButton(
                  onPressed: () => Navigator.of(
                    context,
                  ).push(NowPlayingRoute(child: playerScreen())),
                  child: const Hero(
                    tag: kNowPlayingArtworkHeroTag,
                    child: SizedBox.square(dimension: 38, child: Text('Open')),
                  ),
                ),
              ),
            );
          },
        ),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      await tester.tap(find.text('Open'));
      await tester.pump();

      void expectAttached() {
        final panel = tester.getRect(find.byType(MornyePlayerBackground));
        final artwork = tester.getRect(
          find.descendant(
            of: find.byType(MornyePlayerBackground),
            matching: find.byType(MornyePlayerArtwork),
          ),
        );
        expect(artwork.left, closeTo(panel.left, 0.01));
        expect(artwork.top, closeTo(panel.top, 0.01));
        expect(artwork.width, closeTo(393, 0.01));
        expect(artwork.height, closeTo(393, 0.01));
      }

      for (var frame = 0; frame < 8; frame++) {
        await tester.pump(const Duration(milliseconds: 40));
        expectAttached();
      }
      await settlePlayer(tester);
      expectAttached();
      Navigator.of(tester.element(find.byType(NowPlayingScreen))).pop();
      await tester.pump();
      for (var frame = 0; frame < 5; frame++) {
        await tester.pump(const Duration(milliseconds: 40));
        expectAttached();
        expect(
          tester.getTopLeft(find.byType(MornyePlayerBackground)).dy,
          greaterThan(0),
        );
      }
      await settlePlayer(tester);
      expect(find.byType(NowPlayingScreen), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Mornye keeps the motion cover layout while the next song looks up its '
    'artwork',
    (tester) async {
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        size: const Size(393, 852),
        motionArtwork: const MotionArtwork('file:///cover.mp4', aspectRatio: 1),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      MornyePlayerBackground background() =>
          tester.widget(find.byType(MornyePlayerBackground));
      MornyeControlsDim dim() => tester.widget(find.byType(MornyeControlsDim));
      expect(background().artwork, isNotNull);
      expect(dim().strength, 1);

      // The gradient and its fade must not fall back to the still cover's
      // layout for the frames the lookup takes, and then return.
      mediaItems.add(item('second'));
      for (var frame = 0; frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(background().artwork, isNotNull, reason: 'frame $frame');
        expect(dim().strength, 1, reason: 'frame $frame');
      }
      await settlePlayer(tester);
      expect(dim().strength, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Mornye keeps the outgoing motion cover shape until the next video '
    'measures itself',
    (tester) async {
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        size: const Size(393, 852),
        // A cover.mp4 in a song's folder has no stored shape.
        motionArtworkOf: (album) => album.album == 'Album'
            ? const MotionArtwork('file:///first.mp4', aspectRatio: 1)
            : const MotionArtwork('file:///other.mp4'),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      double artworkHeight() => tester
          .getSize(
            find.descendant(
              of: find.byType(MornyePlayerBackground),
              matching: find.byType(MornyePlayerArtwork),
            ),
          )
          .height;
      expect(artworkHeight(), closeTo(393, 0.01));

      mediaItems.add(
        const MediaItem(
          id: 'other',
          title: 'Other',
          artist: 'Artist',
          album: 'Other album',
          duration: Duration(minutes: 3),
          extras: {'source': 'content://library/other.flac'},
        ),
      );
      for (var frame = 0; frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(artworkHeight(), closeTo(393, 0.01), reason: 'frame $frame');
      }
      await settlePlayer(tester);
      expect(artworkHeight(), closeTo(393, 0.01));
      expect(tester.takeException(), isNull);
    },
  );

  for (final motion in [false, true]) {
    for (final drag in [false, true]) {
      testWidgets(
        'Mornye minimizes into the current mini player (motion: $motion, drag: $drag)',
        (tester) async {
          await pumpNowPlaying(
            tester,
            theme: MornyeTheme.build(Brightness.dark),
            size: const Size(393, 852),
            playback: PlaybackState(playing: true),
            motionArtwork: motion
                ? const MotionArtwork('file:///cover.mp4', aspectRatio: 1)
                : null,
            wrapPlayer: (_) => const Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(12, 0, 12, 90),
                  child: MiniPlayer(),
                ),
              ),
            ),
          );
          mediaItems.add(item('first'));
          await settlePlayer(tester);
          final mini = find.byType(MiniPlayer);
          final miniCover = find.descendant(
            of: mini,
            matching: find.byType(Hero),
          );
          final destination = tester.getRect(miniCover);
          await tester.tap(
            find.descendant(of: mini, matching: find.text('First')),
          );
          await settlePlayer(tester);
          final player = find.byType(NowPlayingScreen);
          final route =
              ModalRoute.of(tester.element(player))! as NowPlayingRoute;
          final fullCover = find.descendant(
            of: player,
            matching: find.byType(MornyePlayerArtwork),
          );
          if (drag) {
            route.startDrag();
            route.updateDrag(
              DragUpdateDetails(
                globalPosition: const Offset(0, 300),
                delta: const Offset(0, 300),
                primaryDelta: 300,
              ),
              852,
            );
            await tester.pump();
          }
          final releasedCover = tester.getRect(fullCover);
          final releasedPanel = tester.getRect(
            find.byType(MornyePlayerBackground),
          );
          if (drag) {
            route.endDrag(DragEndDetails(primaryVelocity: 0), 852);
          } else {
            Navigator.of(tester.element(player)).pop();
          }
          await tester.pump();
          final flyingCover = find.byKey(
            const ValueKey('player-minimize-artwork'),
          );
          final surface = find.byKey(const ValueKey('player-surface'));
          expect(tester.getRect(flyingCover), releasedCover);
          expect(tester.getRect(surface), releasedPanel);
          var previousDistance =
              (releasedCover.center - destination.center).distance;
          for (var frame = 0; frame < 5; frame++) {
            await tester.pump(const Duration(milliseconds: 25));
            final bounds = tester.getRect(flyingCover);
            final distance = (bounds.center - destination.center).distance;
            expect(distance, lessThan(previousDistance));
            expect(
              bounds.width,
              inExclusiveRange(destination.width, releasedCover.width),
            );
            previousDistance = distance;
          }
          await settlePlayer(tester);
          expect(player, findsNothing);
          expect(tester.getRect(miniCover), destination);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  for (final liquid in [false, true]) {
    testWidgets('a Mornye animated cover lands as the mini player shows it '
        '(liquid glass: $liquid)', (tester) async {
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        size: const Size(393, 852),
        playback: PlaybackState(playing: true),
        liquidGlass: liquid,
        motionArtwork: const MotionArtwork('file:///cover.mp4', aspectRatio: 1),
        wrapPlayer: (_) => const Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.fromLTRB(12, 0, 12, 90),
              child: MiniPlayer(),
            ),
          ),
        ),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      final mini = find.byType(MiniPlayer);
      await tester.tap(find.descendant(of: mini, matching: find.text('First')));
      await settlePlayer(tester);
      final player = find.byType(NowPlayingScreen);
      Navigator.of(tester.element(player)).pop();
      await tester.pump();
      final turn = find.descendant(
        of: find.byKey(const ValueKey('player-minimize-artwork')),
        matching: find.byKey(const ValueKey('player-landing-cover-turn')),
      );
      if (liquid) {
        // The bar plays the same video, so the cover lands as it is.
        expect(turn, findsNothing);
      } else {
        // The bar shows the still cover, which the landing one turns into.
        double opacity() => tester.widget<FadeTransition>(turn).opacity.value;
        expect(opacity(), 0);
        var shown = 0.0;
        for (
          var frame = 0;
          frame < 120 && turn.evaluate().isNotEmpty;
          frame++
        ) {
          shown = math.max(shown, opacity());
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(shown, greaterThan(0.9));
      }
      await settlePlayer(tester);
      expect(player, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final mornye in [false, true]) {
    testWidgets('a sheet over the player leaves the player unbuilt '
        '(Mornye: $mornye)', (tester) async {
      await pumpNowPlaying(
        tester,
        theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
        size: const Size(393, 852),
        wrapPlayer: (_) => const Scaffold(
          body: Align(alignment: Alignment.bottomCenter, child: MiniPlayer()),
        ),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(MiniPlayer),
          matching: find.text('First'),
        ),
      );
      await settlePlayer(tester);
      final player = find.byType(NowPlayingScreen);
      expect(player, findsOneWidget);
      final rebuilt = <Type, int>{};
      debugOnRebuildDirtyWidget = (element, _) => rebuilt.update(
        element.widget.runtimeType,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      final navigator = Navigator.of(tester.element(player));
      navigator.push(
        ModalBottomSheetRoute<void>(
          builder: (_) => const SizedBox(height: 200),
          isScrollControlled: false,
        ),
      );
      await settlePlayer(tester);
      navigator.pop();
      await settlePlayer(tester);
      debugOnRebuildDirtyWidget = null;
      // Only the sheet and the route's own frame build again.
      for (final type in [
        NowPlayingScreen,
        Scaffold,
        MaterialPlayerLayout,
        MaterialPlayerBackdrop,
        MornyePlayerLayout,
        PlayerArtworkDragRegion,
        PlayerTransitionArtwork,
      ]) {
        expect(rebuilt[type], isNull, reason: '$type');
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final mornye in [false, true]) {
    testWidgets('Cover size makes the card cover smaller (Mornye: $mornye)', (
      tester,
    ) async {
      await pumpNowPlaying(
        tester,
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        size: const Size(393, 852),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      final settings = ProviderScope.containerOf(
        tester.element(find.byType(NowPlayingScreen)),
      ).read(settingsProvider.notifier);
      settings.setPlayerCoverStyle('default');
      await settlePlayer(tester);
      // The card is the widest cover the layout draws.
      double coverWidth() => find
          .descendant(
            of: find.byType(mornye ? MornyePlayerLayout : MaterialPlayerLayout),
            matching: find.byType(
              mornye ? PlayerTransitionArtwork : PlayerArtwork,
            ),
          )
          .evaluate()
          .map((element) => element.size!.width)
          .reduce(math.max);
      // Mornye rests the cover of a paused song at a smaller size.
      final full = coverWidth();
      expect(full, greaterThan(240));

      settings.setPlayerCoverSize(0.5);
      await settlePlayer(tester);
      expect(coverWidth(), closeTo(full / 2, 1));
      expect(tester.takeException(), isNull);
    });
  }

  for (final mornye in [false, true]) {
    testWidgets('swiping up the mini player opens the player '
        '(Mornye: $mornye)', (tester) async {
      await pumpNowPlaying(
        tester,
        theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
        size: const Size(393, 852),
        // Paused, so the Material progress bar lets the frames settle.
        wrapPlayer: (_) => const Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.fromLTRB(12, 0, 12, 90),
              child: MiniPlayer(),
            ),
          ),
        ),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      final title = find.descendant(
        of: find.byType(MiniPlayer),
        matching: find.text('First'),
      );
      final player = find.byType(NowPlayingScreen);

      // A downward drag never opens the player.
      await tester.drag(title, const Offset(0, 120));
      await settlePlayer(tester);
      expect(player, findsNothing);

      // A nudge, or a pull taken back down, leaves it closed.
      for (final moves in [
        [const Offset(0, -30)],
        [const Offset(0, -120), const Offset(0, 110)],
      ]) {
        final gesture = await tester.startGesture(tester.getCenter(title));
        for (final move in moves) {
          await gesture.moveBy(move);
        }
        await tester.pump(const Duration(milliseconds: 200));
        await gesture.up();
        await settlePlayer(tester);
        expect(player, findsNothing);
      }

      // A slow pull that stops before release opens it.
      final gesture = await tester.startGesture(tester.getCenter(title));
      await gesture.moveBy(const Offset(0, -150));
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      await settlePlayer(tester);
      expect(player, findsOneWidget);
      expect(tester.getTopLeft(player).dy, 0);
      Navigator.of(tester.element(player)).pop();
      await settlePlayer(tester);
      expect(player, findsNothing);

      await tester.fling(title, const Offset(0, -60), 1500);
      await settlePlayer(tester);
      expect(player, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final lyrics in [true, false]) {
    testWidgets(
      'tapping the compact motion cover returns from ${lyrics ? 'lyrics' : 'queue'}',
      (tester) async {
        tester.view.padding = FakeViewPadding(top: 59, bottom: 34);
        tester.view.viewPadding = FakeViewPadding(top: 59, bottom: 34);
        addTearDown(tester.view.resetPadding);
        addTearDown(tester.view.resetViewPadding);
        await pumpNowPlaying(
          tester,
          theme: MornyeTheme.build(Brightness.dark),
          size: const Size(393, 852),
          motionArtwork: const MotionArtwork(
            'file:///cover.mp4',
            aspectRatio: 0.75,
          ),
        );
        mediaItems.add(item('first'));
        await settlePlayer(tester);
        final fullCover = find.descendant(
          of: find.byType(MornyePlayerBackground),
          matching: find.byType(MornyePlayerArtwork),
        );
        final fullBounds = tester.getRect(fullCover);
        final toggle = findAppIcon(
          lyrics ? CupertinoIcons.quote_bubble : CupertinoIcons.list_bullet,
        );
        final compact = find.byKey(const ValueKey('compact-player-artwork'));
        final playback = find.widgetWithIcon(
          MornyePlaybackButton,
          CupertinoIcons.play_fill,
        );
        await tester.tap(toggle);
        await tester.pump();
        expect(tester.getRect(compact), fullBounds);
        var previous = fullBounds;
        for (var frame = 0; frame < 3; frame++) {
          await tester.pump(const Duration(milliseconds: 80));
          final bounds = tester.getRect(compact);
          expect(bounds.width, lessThan(previous.width));
          expect(bounds.center.dy, lessThan(previous.center.dy));
          expect(playback.hitTestable(), findsOneWidget);
          previous = bounds;
        }
        await settlePlayer(tester);
        final compactBounds = tester.getRect(compact);
        expect(compactBounds.size, const Size(72, 72));
        final header = find.byKey(const ValueKey('player-track-header'));
        expect(tester.getRect(header).left, compactBounds.right + 12);
        expect(tester.getRect(header).center.dy, compactBounds.center.dy);
        await tester.tap(compact);
        await tester.pump();
        expect(tester.getRect(compact), compactBounds);
        previous = compactBounds;
        for (var frame = 0; frame < 3; frame++) {
          await tester.pump(const Duration(milliseconds: 80));
          final bounds = tester.getRect(compact);
          expect(bounds.width, greaterThan(previous.width));
          expect(bounds.center.dy, greaterThan(previous.center.dy));
          expect(playback.hitTestable(), findsOneWidget);
          previous = bounds;
        }
        await settlePlayer(tester);
        expect(compact, findsNothing);
        expect(tester.getRect(fullCover), fullBounds);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'one header travels to and from ${lyrics ? 'lyrics' : 'queue'} beside the cover',
      (tester) async {
        await pumpNowPlaying(
          tester,
          theme: MornyeTheme.build(Brightness.dark),
          size: const Size(393, 852),
        );
        mediaItems.add(item('first'));
        await settlePlayer(tester);
        final toggle = findAppIcon(
          lyrics ? CupertinoIcons.quote_bubble : CupertinoIcons.list_bullet,
        );
        final header = find.byKey(const ValueKey('player-track-header'));
        final element = tester.element(header);
        final expandedBounds = tester.getRect(header);
        final play = find.widgetWithIcon(
          MornyePlaybackButton,
          CupertinoIcons.play_fill,
        );
        final controlsBounds = tester.getRect(play);
        final favorite = find.byType(MornyePlayerFavoriteButton);
        final favoriteState = tester.state(favorite);
        for (var visit = 0; visit < 2; visit++) {
          await tester.tap(toggle);
          await tester.pump();
          expect(tester.getRect(header), expandedBounds);
          final title = find.descendant(
            of: header,
            matching: find.byType(PlayerMetadataTitle),
          );
          final preview = find.descendant(
            of: header,
            matching: find.byType(PlayerLyricPreview),
          );
          final titles = <Widget>{};
          final previews = <Widget>{};
          final actions = <Widget>{};
          final more = find.descendant(
            of: header,
            matching: findAppIcon(CupertinoIcons.ellipsis),
          );
          final moreButton = find.ancestor(
            of: more,
            matching: find.byType(IconButton),
          );
          var previous = expandedBounds;
          for (var frame = 0; frame < 3; frame++) {
            await tester.pump(const Duration(milliseconds: 80));
            titles.add(tester.widget(title));
            previews.add(tester.widget(preview));
            actions.add(tester.widget(moreButton));
            final bounds = tester.getRect(header);
            expect(bounds.top, lessThan(previous.top));
            expect(bounds.left, greaterThan(previous.left));
            expect(header.hitTestable(), findsOneWidget);
            expect(tester.element(header), same(element));
            expect(tester.state(favorite), same(favoriteState));
            expect(tester.getRect(play), controlsBounds);
            previous = bounds;
          }
          expect(titles, hasLength(1));
          expect(previews, hasLength(1));
          expect(actions, hasLength(1));
          await settlePlayer(tester);
          final cover = tester.getRect(
            find.byKey(const ValueKey('compact-player-artwork')),
          );
          final compactBounds = tester.getRect(header);
          expect(compactBounds.left, cover.right + 12);
          expect(compactBounds.center.dy, cover.center.dy);
          final track = seekTrackBounds(tester);
          expect(cover.left, closeTo(track.left, 0.01));
          expect(tester.getRect(more).right, closeTo(track.right, 0.01));
          expect(tester.getSize(moreButton), const Size(48, 48));
          await tester.tap(toggle);
          await tester.pump();
          expect(tester.getRect(header), compactBounds);
          previous = compactBounds;
          for (var frame = 0; frame < 3; frame++) {
            await tester.pump(const Duration(milliseconds: 80));
            final bounds = tester.getRect(header);
            expect(bounds.top, greaterThan(previous.top));
            expect(bounds.left, lessThan(previous.left));
            expect(header.hitTestable(), findsOneWidget);
            expect(tester.element(header), same(element));
            expect(tester.state(favorite), same(favoriteState));
            expect(tester.getRect(play), controlsBounds);
            previous = bounds;
          }
          await settlePlayer(tester);
          expect(tester.getRect(header), expandedBounds);
          expect(
            find.byKey(const ValueKey('full-player-artwork')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
      },
    );
  }

  for (final playing in [false, true]) {
    testWidgets(
      'tapping the lyrics cover returns to its resting size (playing: $playing)',
      (tester) async {
        await pumpNowPlaying(
          tester,
          theme: MornyeTheme.build(Brightness.dark),
          size: const Size(393, 852),
          playback: PlaybackState(
            playing: playing,
            processingState: AudioProcessingState.ready,
            updatePosition: const Duration(seconds: 2),
          ),
        );
        mediaItems.add(item('first'));
        await settlePlayer(tester);
        final artwork = find.byType(MornyePlayerArtwork);
        final restingBounds = tester.getRect(artwork);
        final lyrics = findAppIcon(CupertinoIcons.quote_bubble);
        final compact = find.byKey(const ValueKey('compact-player-artwork'));
        await tester.tap(lyrics);
        await settlePlayer(tester);
        final compactBounds = tester.getRect(compact);
        await tester.tap(compact);
        await tester.pump();
        expect(tester.getRect(artwork), compactBounds);
        var previous = compactBounds;
        for (var frame = 0; frame < 4; frame++) {
          await tester.pump(const Duration(milliseconds: 80));
          final bounds = tester.getRect(artwork);
          expect(bounds.width, greaterThan(previous.width));
          expect(bounds.width, lessThanOrEqualTo(restingBounds.width));
          expect(tester.getRect(compact), bounds);
          previous = bounds;
        }
        await settlePlayer(tester);
        expect(tester.getRect(artwork), restingBounds);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  for (final landscape in [false, true]) {
    testWidgets(
      'outgoing lyrics keep their scroll state while queue fades in (landscape: $landscape)',
      (tester) async {
        metadataOverrides['lyrics'] = List.generate(
          16,
          (index) =>
              '[00:${(index * 2).toString().padLeft(2, '0')}.00]Line $index',
        ).join('\n');
        await pumpNowPlaying(
          tester,
          theme: MornyeTheme.build(Brightness.dark),
          size: landscape ? const Size(852, 393) : const Size(393, 852),
          playback: PlaybackState(
            processingState: AudioProcessingState.ready,
            updatePosition: const Duration(seconds: 20),
          ),
        );
        mediaItems.add(item('first'));
        await settlePlayer(tester);
        await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
        await settlePlayer(tester);
        final scrollable = find
            .ancestor(
              of: find.text('Line 10'),
              matching: find.byType(Scrollable),
            )
            .first;
        final state = tester.state<ScrollableState>(scrollable);
        final offset = state.position.pixels;
        expect(offset, greaterThan(0));
        await tester.tap(findAppIcon(CupertinoIcons.list_bullet));
        await tester.pump();
        for (var frame = 0; frame < 3; frame++) {
          expect(state.mounted, isTrue);
          expect(tester.state<ScrollableState>(scrollable), same(state));
          expect(state.position.pixels, offset);
          await tester.pump(const Duration(milliseconds: 50));
        }
        await settlePlayer(tester);
        expect(state.mounted, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('header reverses in place and stays beside cover across panels', (
    tester,
  ) async {
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.dark),
      size: const Size(393, 852),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    final header = find.byKey(const ValueKey('player-track-header'));
    final element = tester.element(header);
    final expandedBounds = tester.getRect(header);
    final lyrics = findAppIcon(CupertinoIcons.quote_bubble);
    final queue = findAppIcon(CupertinoIcons.list_bullet);
    await tester.tap(lyrics);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    final interruptedBounds = tester.getRect(header);
    await tester.tap(lyrics);
    await tester.pump();
    expect(tester.getRect(header), interruptedBounds);
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getRect(header).top, greaterThan(interruptedBounds.top));
    expect(tester.getRect(header).left, lessThan(interruptedBounds.left));
    await settlePlayer(tester);
    expect(tester.getRect(header), expandedBounds);

    await tester.tap(lyrics);
    await settlePlayer(tester);
    final compactBounds = tester.getRect(header);
    await tester.tap(queue);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    expect(tester.getRect(header), compactBounds);
    expect(tester.element(header), same(element));
    await settlePlayer(tester);
    expect(tester.getRect(header), compactBounds);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shared header respects reduced motion and large text', (
    tester,
  ) async {
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.dark),
      size: const Size(393, 852),
      wrapPlayer: (player) => Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: true,
            textScaler: const TextScaler.linear(1.6),
          ),
          child: player,
        ),
      ),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    final header = find.byKey(const ValueKey('player-track-header'));
    final expandedBounds = tester.getRect(header);
    final lyrics = findAppIcon(CupertinoIcons.quote_bubble);
    await tester.tap(lyrics);
    await tester.pump();
    final compactBounds = tester.getRect(header);
    final cover = tester.getRect(
      find.byKey(const ValueKey('compact-player-artwork')),
    );
    expect(compactBounds.left, cover.right + 12);
    expect(compactBounds.top, cover.top);
    expect(compactBounds.top, lessThan(expandedBounds.top));
    await tester.tap(lyrics);
    await tester.pump();
    expect(tester.getRect(header), expandedBounds);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Mornye lyrics replace artwork while controls stay in place', (
    tester,
  ) async {
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.dark),
      size: const Size(393, 700),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);

    final artwork = find.byType(Hero);
    final fullArtwork = tester.getRect(artwork);
    expect(fullArtwork.height, fullArtwork.width);
    final volume = find.byType(PlayerVolumeControl);
    final volumeRect = tester.getRect(volume);
    final play = findAppIcon(CupertinoIcons.play_fill);
    final playRect = tester.getRect(play);
    final lyricsButton = findAppIcon(CupertinoIcons.quote_bubble);
    await tester.tap(lyricsButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    final fullCover = find.byKey(const ValueKey('full-player-artwork'));
    double fullCoverOpacity() => tester
        .widget<FadeTransition>(
          find
              .ancestor(of: fullCover, matching: find.byType(FadeTransition))
              .first,
        )
        .opacity
        .value;
    expect(fullCover, findsOneWidget);
    expect(fullCoverOpacity(), inExclusiveRange(0.0, 1.0));
    await settlePlayer(tester);

    expect(find.byType(PageView), findsNothing);
    expect(find.text('First lyric').hitTestable(), findsOneWidget);
    expect(tester.getSize(artwork).width, lessThan(fullArtwork.width));
    expect(fullArtwork.top, greaterThan(0));
    expect(fullArtwork.width, lessThan(393));
    expect(tester.getRect(volume), volumeRect);
    expect(tester.getRect(play), playRect);

    mediaItems.add(item('second'));
    await settlePlayer(tester);
    expect(find.text('Second lyric').hitTestable(), findsOneWidget);
    expect(find.text('First lyric'), findsNothing);

    await tester.tap(lyricsButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(fullCoverOpacity(), inExclusiveRange(0.0, 1.0));
    expect(
      find.descendant(of: fullCover, matching: find.byType(Hero)),
      findsOneWidget,
    );
    await settlePlayer(tester);
    expect(tester.getRect(artwork), fullArtwork);
    expect(find.text('Second lyric').hitTestable(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sharing reads document lyrics before opening the lyrics page', (
    tester,
  ) async {
    await pumpNowPlaying(tester);
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    expect(metadataReads, isEmpty);

    await tester.tap(findAppIcon(Icons.more_vert));
    await settlePlayer(tester);
    await tester.tap(find.text('Share lyrics'));
    await settlePlayer(tester);

    expect(metadataReads, ['content://library/first.flac']);
    expect(find.byType(LyricsShareScreen), findsOneWidget);
    expect(find.text('First lyric'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';
    testWidgets('$style Share lyrics selects the line being sung', (
      tester,
    ) async {
      await pumpNowPlaying(
        tester,
        theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
        size: const Size(393, 852),
        playback: PlaybackState(
          processingState: AudioProcessingState.ready,
          updatePosition: const Duration(milliseconds: 4500),
        ),
      );
      mediaItems.add(item('many'));
      await settlePlayer(tester);

      await tester.tap(
        findAppIcon(
          mornye ? CupertinoIcons.ellipsis : Icons.more_vert,
        ).hitTestable(),
      );
      await settlePlayer(tester);
      await tester.tap(find.text('Share lyrics'));
      await settlePlayer(tester);

      final screen = tester.widget<LyricsShareScreen>(
        find.byType(LyricsShareScreen),
      );
      expect(screen.initialSelection, {2});
      // The card already quotes it, so Share is one tap away.
      expect(
        find.descendant(
          of: find.byType(LyricsShareCard),
          matching: find.text('Third line'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Share lyrics with plain lyrics selects nothing', (tester) async {
    metadataOverrides = {'lyrics': 'Plain verse\nAnother verse'};
    await pumpNowPlaying(
      tester,
      size: const Size(393, 852),
      playback: PlaybackState(
        processingState: AudioProcessingState.ready,
        updatePosition: const Duration(milliseconds: 4500),
      ),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);

    await tester.tap(findAppIcon(Icons.more_vert).hitTestable());
    await settlePlayer(tester);
    await tester.tap(find.text('Share lyrics'));
    await settlePlayer(tester);

    final screen = tester.widget<LyricsShareScreen>(
      find.byType(LyricsShareScreen),
    );
    expect(screen.lines.map((line) => line.text), [
      'Plain verse',
      'Another verse',
    ]);
    expect(screen.initialSelection, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a track change cancels a pending lyrics share', (tester) async {
    await pumpNowPlaying(tester);
    mediaItems.add(item('first'));
    await settlePlayer(tester);

    await tester.tap(findAppIcon(Icons.more_vert));
    await settlePlayer(tester);
    await tester.tap(find.text('Share lyrics'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(lyricsRequests, isNotEmpty);

    mediaItems.add(item('second'));
    await tester.pump();
    await settlePlayer(tester);

    expect(find.byType(LyricsShareScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('network lyrics use shared metadata instead of the audio URL', (
    tester,
  ) async {
    final storage = NetworkStorageService.instance;
    final source = NetworkStorageService.source('lyrics-test', 'song.flac');
    await tester.runAsync(() async {
      await storage.save(
        const NetworkConnection(
          id: 'lyrics-test',
          name: 'Lyrics test',
          protocol: NetworkProtocol.http,
          address: 'https://nas.test/music/',
        ),
      );
      await NetworkMetadataService.instance.read(source);
    });
    addTearDown(() async {
      await storage.remove('lyrics-test');
      await storage.dispose();
    });
    expect(metadataReads, hasLength(1));
    await pumpNowPlaying(tester);
    mediaItems.add(
      MediaItem(
        id: source,
        title: 'Network song',
        extras: {
          'source': source,
          'resolvedSource': 'http://127.0.0.1:9999/playback-only',
        },
      ),
    );
    await settlePlayer(tester);
    await tester.tap(find.byKey(const ValueKey('material-lyrics-toggle')));
    await settlePlayer(tester);
    expect(find.text('First lyric'), findsOneWidget);
    expect(metadataReads, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'automatic SAF track change refreshes lyrics while Lyrics page is active',
    (tester) async {
      await pumpNowPlaying(tester);

      mediaItems.add(item('first'));
      await settlePlayer(tester);
      await tester.tap(find.byKey(const ValueKey('material-lyrics-toggle')));
      await settlePlayer(tester);
      expect(find.text('First lyric'), findsOneWidget);

      mediaItems.add(item('second'));
      await settlePlayer(tester);

      expect(find.text('Second lyric'), findsOneWidget);
      expect(find.text('First lyric'), findsNothing);
    },
  );

  testWidgets(
    'lyrics end with writer and provider credits and clear them on track change',
    (tester) async {
      metadataOverrides['composer'] = 'Example Composer';
      metadataOverrides['lyrics'] =
          '[by:SpotiFLAC-Mobile via Example Lyrics API (source: upstream)]\n[00:01]Last lyric';
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        size: const Size(390, 844),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
      await settlePlayer(tester);
      final credit = find.text(
        'Written by: Example Composer\nLyrics: Example Lyrics',
      );
      expect(credit, findsOneWidget);
      expect(
        tester.getTopLeft(credit).dy,
        greaterThan(tester.getBottomLeft(find.text('Last lyric')).dy),
      );
      metadataOverrides.clear();
      mediaItems.add(item('second'));
      await settlePlayer(tester);
      expect(credit, findsNothing);
      expect(find.text('Second lyric'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('language toggles keep a later active lyric anchored in every frame', (
    tester,
  ) async {
    metadataOverrides['lyrics'] = [
      for (var i = 0; i < 12; i++) ...[
        '[x-romaji:${(i + 1) * 10000}:${base64.encode(utf8.encode('Pronunciation $i'))}]',
        '[x-translation:${(i + 1) * 10000}:${base64.encode(utf8.encode('Translation $i'))}]',
        '[${((i + 1) * 10 ~/ 60).toString().padLeft(2, '0')}:${((i + 1) * 10 % 60).toString().padLeft(2, '0')}.000]Original $i',
      ],
    ].join('\n');
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.dark),
      size: const Size(390, 844),
      playback: PlaybackState(
        processingState: AudioProcessingState.ready,
        updatePosition: const Duration(seconds: 45),
      ),
    );
    mediaItems.add(item('anchored-supplements'));
    await settlePlayer(tester);
    await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
    await settlePlayer(tester);
    final original = find.text('Original 3');
    final anchor = tester.getTopLeft(original).dy;
    for (final action in [
      'Hide Pronunciation',
      'Show Pronunciation',
      'Hide Translation',
      'Show Translation',
    ]) {
      await tester.tap(find.byKey(const ValueKey('lyrics-language-options')));
      await settlePlayer(tester);
      await tester.tap(find.text(action));
      await tester.pump();
      for (var frame = 0; frame < 32; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(
          tester.getTopLeft(original).dy,
          closeTo(anchor, 1),
          reason: '$action frame $frame',
        );
      }
    }
    expect(tester.takeException(), isNull);
  });

  for (final supplement in ['none', 'pronunciation', 'translation']) {
    testWidgets('language menu only offers available $supplement', (
      tester,
    ) async {
      metadataOverrides['lyrics'] =
          '${supplement == 'pronunciation' ? '[x-romaji:1009:${base64.encode(utf8.encode('Pronunciation'))}]\n' : ''}'
          '${supplement == 'translation' ? '[x-translation:1009:${base64.encode(utf8.encode('Translation'))}]\n' : ''}'
          '[00:01.009]Original';
      await pumpNowPlaying(
        tester,
        theme: MornyeTheme.build(Brightness.dark),
        size: const Size(390, 844),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
      await settlePlayer(tester);
      // A translation can be written by hand, so the menu is there with
      // neither supplement too; it then offers nothing to show or hide.
      await tester.tap(find.byKey(const ValueKey('lyrics-language-options')));
      await settlePlayer(tester);
      final glass = tester.widget<MornyeGlassPanel>(
        find.byType(MornyeGlassPanel).last,
      );
      expect(
        find.descendant(
          of: find.byType(MornyeGlassPanel).last,
          matching: find.byType(BackdropFilter),
        ),
        findsOneWidget,
      );
      expect(glass.tintOpacity, inExclusiveRange(0, 1));
      for (final action in ['Hide', 'Show']) {
        expect(
          find.text('$action Pronunciation'),
          action == 'Hide' && supplement == 'pronunciation'
              ? findsOneWidget
              : findsNothing,
        );
        expect(
          find.text('$action Translation'),
          action == 'Hide' && supplement == 'translation'
              ? findsOneWidget
              : findsNothing,
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final landscape in [false, true]) {
    testWidgets(
      'language menu respects reduced motion and idle controls (landscape: $landscape)',
      (tester) async {
        metadataOverrides['lyrics'] =
            '[x-romaji:1009:${base64.encode(utf8.encode('Pronunciation'))}]\n'
            '[00:01.009]Original';
        await pumpNowPlaying(
          tester,
          theme: MornyeTheme.build(Brightness.dark),
          size: landscape ? const Size(844, 390) : const Size(390, 844),
          playback: PlaybackState(playing: true),
          wrapPlayer: (player) => Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: player,
            ),
          ),
        );
        mediaItems.add(item('first'));
        await settlePlayer(tester);
        await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
        await settlePlayer(tester);
        final options = find.byKey(const ValueKey('lyrics-language-options'));
        await tester.tap(options);
        await settlePlayer(tester);
        await tester.pump(const Duration(seconds: 6));
        expect(find.text('Hide Pronunciation').hitTestable(), findsOneWidget);
        await tester.tap(find.text('Hide Pronunciation'));
        await tester.pump();
        await tester.pump();
        expect(find.text('Pronunciation'), findsNothing);
        expect(options.hitTestable(), findsOneWidget);

        await tester.pump(const Duration(seconds: 5));
        await settlePlayer(tester);
        expect(options.hitTestable(), findsNothing);
        if (landscape) {
          await tester.tap(
            find.byKey(const ValueKey('landscape-actions-reveal')),
          );
        } else {
          final bounds = tester.getRect(find.bySubtype<ListView>());
          await tester.tapAt(Offset(bounds.right - 6, bounds.top + 10));
        }
        await settlePlayer(tester);
        await tester.tap(options);
        await settlePlayer(tester);
        await tester.tap(find.text('Show Pronunciation'));
        await tester.pump();
        await tester.pump();
        expect(find.text('Pronunciation'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final mornye in [false, true]) {
    testWidgets(
      'TTML V3 without group metadata keeps the primary side ($mornye)',
      (tester) async {
        metadataOverrides['lyrics'] = '''
<tt xmlns="http://www.w3.org/ns/ttml" xmlns:m="http://www.w3.org/ns/ttml#metadata">
<head><metadata><m:agent xml:id="v1" type="person"/><m:agent xml:id="v3" type="person"/><m:agent xml:id="v2" type="person"/></metadata></head>
<body><p begin="1s" end="3s" m:agent="v2">Guest</p><p begin="3s" end="6s" m:agent="v3">Together</p><p begin="6s" end="9s" m:agent="v2">Guest returns</p></body></tt>
''';
        final playback = StreamController<PlaybackState>.broadcast();
        addTearDown(playback.close);
        await pumpNowPlaying(
          tester,
          theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
          size: const Size(390, 1100),
          playbackEvents: playback.stream,
        );
        mediaItems.add(item('first'));
        await settlePlayer(tester);
        if (mornye) {
          await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
        } else {
          await tester.tap(
            find.byKey(const ValueKey('material-lyrics-toggle')),
          );
        }
        await settlePlayer(tester);
        for (final seconds in [0, 2, 4, 7, 4]) {
          playback.add(
            PlaybackState(
              playing: false,
              processingState: AudioProcessingState.ready,
              updatePosition: Duration(seconds: seconds),
            ),
          );
          await settlePlayer(tester);
          expect(
            tester.widget<Text>(find.text('Together')).textAlign,
            TextAlign.start,
          );
          expect(
            tester.widget<Text>(find.text('Guest returns')).textAlign,
            TextAlign.end,
          );
        }
        expect(tester.takeException(), isNull);
      },
    );

    for (final ttml in [false, true]) {
      testWidgets(
        'backing vocals stay smaller under the lead with independent timing (Mornye: $mornye, TTML: $ttml)',
        (tester) async {
          metadataOverrides['lyrics'] = ttml
              ? '''
<tt xmlns="http://www.w3.org/ns/ttml" xmlns:m="http://www.w3.org/ns/ttml#metadata">
<head><metadata><m:agent xml:id="v1" type="person"/><m:agent xml:id="v2" type="person"/></metadata></head>
<body><p begin="1s" end="7s" m:agent="v2"><span begin="1s" end="6s">Lead</span><span m:role="x-bg" m:agent="v1" begin="3s" end="7s">Echo</span></p><p begin="8s" end="10s">Next</p></body></tt>
'''
              : '''
[00:01.00]v2:<00:01.00>Lead<00:06.00>
[bg:v1:<00:03.00>Echo<00:07.00>]
[00:08.00]<00:08.00>Next<00:10.00>
''';
          final playback = StreamController<PlaybackState>.broadcast();
          addTearDown(playback.close);
          await pumpNowPlaying(
            tester,
            theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
            size: const Size(390, 1100),
            playbackEvents: playback.stream,
          );
          mediaItems.add(item('first'));
          await settlePlayer(tester);
          if (mornye) {
            await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
          } else {
            await tester.tap(
              find.byKey(const ValueKey('material-lyrics-toggle')),
            );
          }
          await settlePlayer(tester);
          final lead = tester.widget<Text>(find.text('Lead'));
          expect(find.text('Echo'), findsNothing);
          expect(find.textContaining('[bg:'), findsNothing);
          expect(find.textContaining('v1:'), findsNothing);

          Finder timed(String text) => find.descendant(
            of: find.byWidgetPredicate(
              (widget) =>
                  widget is Semantics && widget.properties.label == text,
            ),
            matching: find.byType(CustomPaint),
          );
          Future<void> seek(int milliseconds) async {
            playback.add(
              PlaybackState(
                playing: false,
                processingState: AudioProcessingState.ready,
                updatePosition: Duration(milliseconds: milliseconds),
              ),
            );
            await settlePlayer(tester);
          }

          double offset() => tester
              .widget<ListView>(find.bySubtype<ListView>())
              .controller!
              .offset;

          await seek(2000);
          expect(timed('Lead'), findsOneWidget);
          // The echo is there to read before it is sung.
          expect(timed('Echo'), findsNothing);
          expect(find.text('Echo'), findsOneWidget);
          final leadOffset = offset();
          final leadTop = tester.getTopLeft(timed('Lead')).dy;
          final nextTop = tester.getTopLeft(find.text('Next')).dy;
          playback.add(
            PlaybackState(
              processingState: AudioProcessingState.ready,
              updatePosition: const Duration(seconds: 3),
            ),
          );
          await tester.pump();
          await tester.pump();
          for (var frame = 0; frame < 4; frame++) {
            await tester.pump(const Duration(milliseconds: 80));
            expect(tester.getTopLeft(timed('Lead')).dy, closeTo(leadTop, 0.1));
            final top = tester.getTopLeft(find.text('Next')).dy;
            expect(top, closeTo(nextTop, 0.1));
          }
          await seek(4000);
          expect(timed('Lead'), findsOneWidget);
          expect(timed('Echo'), findsOneWidget);
          expect(offset(), closeTo(leadOffset, 0.1));
          expect(
            tester.getSize(timed('Echo')).height,
            lessThan(tester.getSize(timed('Lead')).height * 0.8),
          );
          await seek(6500);
          expect(timed('Lead'), findsOneWidget);
          expect(timed('Echo'), findsOneWidget);
          expect(offset(), closeTo(leadOffset, 0.1));
          await seek(7500);
          final backing = tester.widget<Text>(find.text('Echo'));
          expect(
            backing.style!.fontSize,
            lessThan(lead.style!.fontSize! * 0.85),
          );
          expect(backing.textAlign, TextAlign.end);
          if (mornye) {
            // Inactive vocals shrink around their center. Check the row gap
            // before that paint transform, rather than the scaled text bounds.
            Finder lyricScale(Finder content) => find
                .ancestor(of: content, matching: find.byType(AnimatedScale))
                .first;
            expect(
              tester.getTopLeft(lyricScale(find.text('Echo'))).dy -
                  tester.getBottomLeft(lyricScale(timed('Lead'))).dy,
              closeTo(6, 0.1),
            );
          }
          await seek(2000);
          expect(timed('Lead'), findsOneWidget);
          expect(timed('Echo'), findsNothing);
          expect(offset(), closeTo(leadOffset, 0.1));
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'simultaneous wrapped lyrics stay inside the viewport ($mornye)',
      (tester) async {
        const lead =
            'The first singer has a long line that wraps across several rows';
        const guest = 'The second singer starts at exactly the same timestamp';
        metadataOverrides['lyrics'] =
            '[00:01.00]v1:$lead\n[00:01.00]v2:$guest\n[00:08.00]Next';
        final playback = StreamController<PlaybackState>.broadcast();
        addTearDown(playback.close);
        await pumpNowPlaying(
          tester,
          theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
          size: const Size(390, 1100),
          playbackEvents: playback.stream,
        );
        mediaItems.add(item('first'));
        await settlePlayer(tester);
        await tester.tap(
          mornye
              ? findAppIcon(CupertinoIcons.quote_bubble)
              : find.byKey(const ValueKey('material-lyrics-toggle')),
        );
        await settlePlayer(tester);
        playback.add(
          PlaybackState(
            processingState: AudioProcessingState.ready,
            playing: false,
            updatePosition: const Duration(seconds: 2),
          ),
        );
        await settlePlayer(tester);
        final scrollable = find
            .ancestor(of: find.text(lead), matching: find.byType(Scrollable))
            .first;
        final viewport = tester.getRect(scrollable);
        for (final text in [lead, guest]) {
          final bounds = tester.getRect(find.text(text));
          expect(bounds.top, greaterThanOrEqualTo(viewport.top));
          expect(bounds.bottom, lessThanOrEqualTo(viewport.bottom));
          final opacity = tester.widget<AnimatedOpacity>(
            find
                .ancestor(
                  of: find.text(text),
                  matching: find.byType(AnimatedOpacity),
                )
                .first,
          );
          expect(opacity.opacity, 1);
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'singers keep their side before and during overlapping vocals ($mornye)',
      (tester) async {
        metadataOverrides['lyrics'] =
            '[x-romaji:2000:${base64.encode(utf8.encode('Guest reading'))}]\n'
            '[x-translation:2000:${base64.encode(utf8.encode('Guest translation'))}]\n'
            '[00:01.00]v1:<00:01.00>Lead<00:08.00>\n'
            '[00:02.00]v2:<00:02.00>Guest<00:06.00>';
        final playback = StreamController<PlaybackState>.broadcast();
        addTearDown(playback.close);
        await pumpNowPlaying(
          tester,
          theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
          size: const Size(390, 1100),
          playbackEvents: playback.stream,
        );
        mediaItems.add(item('first'));
        await settlePlayer(tester);
        if (mornye) {
          await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
        } else {
          await tester.tap(
            find.byKey(const ValueKey('material-lyrics-toggle')),
          );
        }
        await settlePlayer(tester);
        expect(
          tester.widget<Text>(find.text('Lead')).textAlign,
          TextAlign.start,
        );
        for (final text in ['Guest', 'Guest reading', 'Guest translation']) {
          expect(tester.widget<Text>(find.text(text)).textAlign, TextAlign.end);
        }
        expect(find.textContaining('v1:'), findsNothing);
        expect(find.textContaining('v2:'), findsNothing);

        Finder timed(String text) => find.descendant(
          of: find.byWidgetPredicate(
            (widget) => widget is Semantics && widget.properties.label == text,
          ),
          matching: find.byType(CustomPaint),
        );
        playback.add(
          PlaybackState(
            processingState: AudioProcessingState.ready,
            playing: false,
            updatePosition: const Duration(seconds: 3),
          ),
        );
        await settlePlayer(tester);
        for (final text in ['Lead', 'Guest']) {
          final paint = timed(text);
          expect(
            paint,
            findsOneWidget,
            reason: 'Both overlapping parts stay highlighted',
          );
          final painter = tester.widget<CustomPaint>(paint).painter!;
          final size = tester.getSize(paint);
          final bounds = await tester.runAsync(() async {
            final recorder = ui.PictureRecorder();
            painter.paint(Canvas(recorder), size);
            final picture = recorder.endRecording();
            final image = await picture.toImage(
              size.width.ceil(),
              size.height.ceil(),
            );
            final bytes = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            var left = image.width;
            var right = 0;
            for (var y = 0; y < image.height; y++) {
              for (var x = 0; x < image.width; x++) {
                if (bytes.getUint8((y * image.width + x) * 4 + 3) > 10) {
                  if (x < left) left = x;
                  if (x > right) right = x;
                }
              }
            }
            image.dispose();
            picture.dispose();
            return (left, right);
          });
          if (text == 'Lead') {
            expect(bounds!.$1, lessThan(5));
          } else {
            expect(bounds!.$2, greaterThan(size.width - 5));
          }
        }
        expect(
          tester.widget<Text>(find.text('Guest translation')).textAlign,
          TextAlign.end,
        );
        playback.add(
          PlaybackState(
            processingState: AudioProcessingState.ready,
            playing: false,
            updatePosition: const Duration(seconds: 7),
          ),
        );
        await settlePlayer(tester);
        expect(timed('Guest'), findsOneWidget);
        expect(find.text('Lead'), findsNothing);
        playback.add(
          PlaybackState(
            processingState: AudioProcessingState.ready,
            playing: false,
            updatePosition: const Duration(seconds: 9),
          ),
        );
        await settlePlayer(tester);
        expect(find.text('Lead'), findsOneWidget);
        expect(timed('Guest'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('player shows original, romanization and English ($mornye)', (
      tester,
    ) async {
      metadataOverrides['lyrics'] =
          '[x-romaji:1009:${base64.encode(utf8.encode('Romanized text'))}]\n'
          '[x-translation:1009:${base64.encode(utf8.encode('English text'))}]\n'
          '[00:01.01]Original text';
      await pumpNowPlaying(
        tester,
        theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
        size: const Size(390, 844),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      if (mornye) {
        await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
      } else {
        await tester.tap(find.byKey(const ValueKey('material-lyrics-toggle')));
      }
      await settlePlayer(tester);
      for (final text in ['Original text', 'Romanized text', 'English text']) {
        expect(find.text(text), findsOneWidget);
      }
      if (mornye) {
        final pronunciation = tester.widget<Text>(find.text('Romanized text'));
        final translation = tester.widget<Text>(find.text('English text'));
        expect(pronunciation.style?.fontSize, 22);
        expect(pronunciation.style?.fontWeight, FontWeight.bold);
        expect(translation.style?.fontSize, 18);
      }
      expect(
        tester.getTopLeft(find.text('Romanized text')).dy,
        greaterThan(tester.getBottomLeft(find.text('Original text')).dy),
      );
      expect(
        tester.getTopLeft(find.text('English text')).dy,
        greaterThan(tester.getBottomLeft(find.text('Romanized text')).dy),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'lyric language toggles fade, resize and remember choices ($mornye)',
      (tester) async {
        metadataOverrides['lyrics'] =
            '[x-romaji:1009:${base64.encode(utf8.encode('Romanized text'))}]\n'
            '[x-translation:1009:${base64.encode(utf8.encode('English text'))}]\n'
            '[00:01.009]Original text\n[00:10.000]Next line';
        Future<void> openPlayer(String id) async {
          await pumpNowPlaying(
            tester,
            theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
            size: const Size(390, 844),
            playback: PlaybackState(
              processingState: AudioProcessingState.ready,
              updatePosition: const Duration(milliseconds: 1500),
            ),
          );
          mediaItems.add(item(id));
          await settlePlayer(tester);
          if (mornye) {
            await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
          } else {
            await tester.tap(
              find.byKey(const ValueKey('material-lyrics-toggle')),
            );
          }
          await settlePlayer(tester);
        }

        final options = find.byKey(const ValueKey('lyrics-language-options'));
        Future<void> choose(String label) async {
          await tester.tap(options);
          await settlePlayer(tester);
          await tester.tap(find.text(label));
          await tester.pump();
        }

        double gap() =>
            tester.getTopLeft(find.text('Next line')).dy -
            tester.getTopLeft(find.text('Original text')).dy;
        double pronunciationOpacity() => tester
            .widget<Opacity>(
              find
                  .ancestor(
                    of: find.text('Romanized text'),
                    matching: find.byType(Opacity),
                  )
                  .first,
            )
            .opacity;

        await openPlayer('first');
        final expandedGap = gap();
        await choose('Hide Pronunciation');
        await tester.pump(const Duration(milliseconds: 100));
        expect(pronunciationOpacity(), inExclusiveRange(0, 1));
        final intermediateGap = gap();
        expect(intermediateGap, lessThan(expandedGap));
        await settlePlayer(tester);
        expect(find.text('Romanized text'), findsNothing);
        expect(find.text('English text'), findsOneWidget);
        expect(gap(), lessThan(intermediateGap));

        await choose('Show Pronunciation');
        await tester.pump(const Duration(milliseconds: 100));
        expect(pronunciationOpacity(), inExclusiveRange(0, 1));
        await settlePlayer(tester);
        expect(gap(), closeTo(expandedGap, 1));
        await choose('Hide Translation');
        await settlePlayer(tester);
        expect(find.text('English text'), findsNothing);
        expect(find.text('Romanized text'), findsOneWidget);
        await choose('Hide Pronunciation');
        await settlePlayer(tester);
        expect(find.text('Original text'), findsOneWidget);
        expect(find.text('Romanized text'), findsNothing);
        expect(options.hitTestable(), findsOneWidget);

        await tester.pumpWidget(const SizedBox());
        await openPlayer('second');
        expect(find.text('English text'), findsNothing);
        expect(find.text('Romanized text'), findsNothing);
        await choose('Show Translation');
        await settlePlayer(tester);
        expect(find.text('English text'), findsOneWidget);
        expect(find.text('Romanized text'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('finished lyric stays bright until the next lead ($mornye)', (
      tester,
    ) async {
      metadataOverrides['lyrics'] =
          '[00:01.00]v1:<00:01.00>Held<00:02.00>\n'
          '[00:07.00]v2:<00:07.00>Next<00:08.00>';
      final playback = StreamController<PlaybackState>.broadcast();
      addTearDown(playback.close);
      await pumpNowPlaying(
        tester,
        theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
        size: const Size(390, 844),
        playbackEvents: playback.stream,
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      await tester.tap(
        mornye
            ? findAppIcon(CupertinoIcons.quote_bubble)
            : find.byKey(const ValueKey('material-lyrics-toggle')),
      );
      await settlePlayer(tester);

      Finder timed(String text) => find.descendant(
        of: find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.label == text,
        ),
        matching: find.byType(CustomPaint),
      );
      // The next lead comes 400 ms before it is sung.
      for (final milliseconds in [1500, 2500, 6599, 6600, 8000, 6599]) {
        playback.add(
          PlaybackState(
            playing: false,
            processingState: AudioProcessingState.ready,
            updatePosition: Duration(milliseconds: milliseconds),
          ),
        );
        await settlePlayer(tester);
        final text = milliseconds < 6600 ? 'Held' : 'Next';
        expect(timed(text), findsOneWidget);
        final opacity = tester.widget<AnimatedOpacity>(
          find
              .ancestor(of: timed(text), matching: find.byType(AnimatedOpacity))
              .first,
        );
        expect(opacity.opacity, 1, reason: 'At $milliseconds ms');
        expect(timed(text == 'Held' ? 'Next' : 'Held'), findsNothing);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('an unfinished line holds the view while the next starts '
        '($mornye)', (tester) async {
      metadataOverrides['lyrics'] =
          '[00:01.00]<00:01.00>Long <00:02.00>held<00:06.00>\n'
          '[00:04.00]<00:04.00>Next<00:05.00>\n'
          '[00:09.00]<00:09.00>Later<00:10.00>';
      final playback = StreamController<PlaybackState>.broadcast();
      addTearDown(playback.close);
      await pumpNowPlaying(
        tester,
        theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
        size: const Size(390, 844),
        playbackEvents: playback.stream,
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      await tester.tap(
        mornye
            ? findAppIcon(CupertinoIcons.quote_bubble)
            : find.byKey(const ValueKey('material-lyrics-toggle')),
      );
      await settlePlayer(tester);

      Finder timed(String text) => find.descendant(
        of: find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.label == text,
        ),
        matching: find.byType(CustomPaint),
      );
      Future<void> seek(int milliseconds) async {
        playback.add(
          PlaybackState(
            playing: false,
            processingState: AudioProcessingState.ready,
            updatePosition: Duration(milliseconds: milliseconds),
          ),
        );
        await settlePlayer(tester);
      }

      await seek(3500);
      final held = tester.getTopLeft(timed('Long held')).dy;
      await seek(4500);
      // Both lines keep their word sweep, and the view does not move.
      expect(timed('Long held'), findsOneWidget);
      expect(timed('Next'), findsOneWidget);
      expect(tester.getTopLeft(timed('Long held')).dy, held);
      await seek(6500);
      expect(timed('Long held'), findsNothing);
      expect(timed('Next'), findsOneWidget);
      expect(tester.getTopLeft(timed('Next')).dy, lessThan(held + 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'original and romanization follow word timing and pauses ($mornye)',
      (tester) async {
        final romanizationWords = base64.encode(
          utf8.encode(
            jsonEncode([
              {'text': 'Firsu ', 'startTimeMs': 1009, 'endTimeMs': 1307},
              {'text': 'secondu', 'startTimeMs': 2003, 'endTimeMs': 2497},
            ]),
          ),
        );
        metadataOverrides['lyrics'] =
            '[x-romaji:1009:${base64.encode(utf8.encode('Firsu secondu'))}]\n'
            '[x-romaji-words:1009:$romanizationWords]\n'
            '[00:01.009]<00:01.009>First <00:01.307>'
            '<00:02.003>second<00:02.497>';
        final playback = StreamController<PlaybackState>.broadcast();
        addTearDown(playback.close);
        await pumpNowPlaying(
          tester,
          theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
          size: const Size(390, 844),
          playbackEvents: playback.stream,
        );
        mediaItems.add(item('first'));
        await settlePlayer(tester);
        if (mornye) {
          await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
        } else {
          await tester.tap(
            find.byKey(const ValueKey('material-lyrics-toggle')),
          );
        }
        await settlePlayer(tester);

        Future<List<int>> pixelsAt(int milliseconds, String text) async {
          playback.add(
            PlaybackState(
              processingState: AudioProcessingState.ready,
              playing: false,
              updatePosition: Duration(milliseconds: milliseconds),
            ),
          );
          await settlePlayer(tester);
          final pixels = <int>[];
          for (final phrase in mornye ? text.split(' ') : [text]) {
            final paint = find.descendant(
              of: find.byWidgetPredicate(
                (widget) =>
                    widget is Semantics && widget.properties.label == phrase,
              ),
              matching: find.byType(CustomPaint),
            );
            expect(
              paint,
              findsOneWidget,
              reason: '$phrase at $milliseconds ms',
            );
            final painter = tester.widget<CustomPaint>(paint).painter!;
            final size = tester.getSize(paint);
            pixels.addAll(
              (await tester.runAsync(() async {
                final recorder = ui.PictureRecorder();
                painter.paint(Canvas(recorder), size);
                final picture = recorder.endRecording();
                final image = await picture.toImage(
                  size.width.ceil(),
                  size.height.ceil(),
                );
                final bytes = (await image.toByteData(
                  format: ui.ImageByteFormat.rawRgba,
                ))!;
                final result = bytes.buffer.asUint8List().toList();
                image.dispose();
                picture.dispose();
                return result;
              }))!,
            );
          }
          return pixels;
        }

        for (final text in ['First second', 'Firsu secondu']) {
          final singingFirst = await pixelsAt(1100, text);
          final moves = mornye && text == 'First second';
          final firstEnded = await pixelsAt(moves ? 1800 : 1307, text);
          expect(firstEnded, isNot(orderedEquals(singingFirst)));
          if (moves) {
            expect(
              await pixelsAt(1307, text),
              isNot(orderedEquals(firstEnded)),
              reason: 'Movement trails the finished color sweep',
            );
          }
          expect(await pixelsAt(1820, text), orderedEquals(firstEnded));
          final singingLast = await pixelsAt(2150, text);
          final lastEnded = await pixelsAt(moves ? 3100 : 2497, text);
          expect(lastEnded, isNot(orderedEquals(singingLast)));
          expect(await pixelsAt(3400, text), orderedEquals(lastEnded));
          expect(await pixelsAt(1100, text), orderedEquals(singingFirst));
        }
        final originalPixels = await pixelsAt(1100, 'First second');
        final options = find.byKey(const ValueKey('lyrics-language-options'));
        if (mornye && options.hitTestable().evaluate().isEmpty) {
          final bounds = tester.getRect(find.bySubtype<ListView>());
          await tester.tapAt(Offset(bounds.right - 6, bounds.top + 10));
          await settlePlayer(tester);
        }
        await tester.tap(options);
        await settlePlayer(tester);
        await tester.tap(find.text('Hide Pronunciation'));
        await settlePlayer(tester);
        expect(find.bySemanticsLabel('Firsu secondu'), findsNothing);
        expect(
          await pixelsAt(1100, 'First second'),
          orderedEquals(originalPixels),
        );
        await tester.tap(options);
        await settlePlayer(tester);
        await tester.tap(find.text('Show Pronunciation'));
        await settlePlayer(tester);
        await pixelsAt(2150, 'Firsu secondu');
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final reducedMotion in [false, true]) {
    testWidgets(
      'timed words lift and settle without moving layout (reduced motion: $reducedMotion)',
      (tester) async {
        const text = 'AAAA BBBB';
        metadataOverrides['lyrics'] =
            '[00:00.500]<00:01.000>AAAA <00:01.500>'
            '<00:03.000>BBBB<00:06.000>';
        final playback = StreamController<PlaybackState>.broadcast();
        addTearDown(playback.close);
        await pumpNowPlaying(
          tester,
          theme: MornyeTheme.build(Brightness.dark),
          size: const Size(390, 844),
          playbackEvents: playback.stream,
          wrapPlayer: (player) => Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: reducedMotion),
              child: player,
            ),
          ),
        );
        mediaItems.add(item('first'));
        await settlePlayer(tester);
        await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
        await settlePlayer(tester);
        final paintFinder = find.descendant(
          of: find.bySemanticsLabel(text),
          matching: find.byType(CustomPaint),
        );

        Future<(double, double)> paintedHeights({
          bool firstWordLetters = false,
        }) async {
          final painter = tester.widget<CustomPaint>(paintFinder).painter!;
          final size = tester.getSize(paintFinder);
          return (await tester.runAsync(() async {
            final recorder = ui.PictureRecorder();
            final canvas = Canvas(recorder)..translate(0, 8);
            painter.paint(canvas, size);
            final picture = recorder.endRecording();
            final image = await picture.toImage(
              size.width.ceil(),
              size.height.ceil() + 16,
            );
            final bytes = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            double centerFor(int from, int to) {
              var top = image.height;
              var bottom = -1;
              for (var y = 0; y < image.height; y++) {
                for (var x = from; x < to; x++) {
                  if (bytes.getUint8((y * image.width + x) * 4 + 3) < 16) {
                    continue;
                  }
                  if (y < top) top = y;
                  if (y > bottom) bottom = y;
                }
              }
              expect(bottom, greaterThan(top));
              return (top + bottom) / 2;
            }

            final result = firstWordLetters
                ? (
                    centerFor(0, (image.width * 0.1).floor()),
                    centerFor(
                      (image.width * 0.31).ceil(),
                      (image.width * 0.39).floor(),
                    ),
                  )
                : (
                    centerFor(0, (image.width * 0.4).floor()),
                    centerFor((image.width * 0.6).ceil(), image.width),
                  );
            image.dispose();
            picture.dispose();
            return result;
          }))!;
        }

        Future<(double, double)> seek(int milliseconds) async {
          playback.add(
            PlaybackState(
              processingState: AudioProcessingState.ready,
              updatePosition: Duration(milliseconds: milliseconds),
            ),
          );
          await settlePlayer(tester);
          return paintedHeights();
        }

        final pending = await seek(800);
        final bounds = tester.getRect(paintFinder);
        await seek(1300);
        final letters = await paintedHeights(firstWordLetters: true);
        expect(
          letters.$1,
          letters.$2,
          reason: 'Letters in one timed word must rise together',
        );
        final firstEnded = await seek(1900);
        expect(firstEnded.$2, pending.$2);
        if (reducedMotion) {
          expect(firstEnded, pending);
        } else {
          expect(pending.$1 - firstEnded.$1, inInclusiveRange(1, 2.5));
        }
        final held = await seek(5500);
        final settled = await seek(6000);
        expect(held.$1, firstEnded.$1);
        if (reducedMotion) {
          expect(held, pending);
          expect(settled, pending);
        } else {
          expect(settled.$2 - held.$2, greaterThan(0));
          expect(pending.$2 - settled.$2, inInclusiveRange(1, 2.5));
        }
        expect(tester.getRect(paintFinder), bounds);
        expect(await seek(5500), held);
        await tester.pump(const Duration(seconds: 1));
        expect(
          await paintedHeights(),
          held,
          reason: 'Paused words must stay still',
        );
        expect(await seek(800), pending);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('timed lyric fills text fragments in reading order', (
    tester,
  ) async {
    const lyricText = 'AAAA BBBB CCCC DDDD EEEE FFFF GGGG HHHH';
    metadataOverrides['lyrics'] =
        '<tt xmlns="http://www.w3.org/ns/ttml"><body><div>'
        '<p begin="00:00.000" end="00:08.000">'
        '<span begin="00:00.000">$lyricText</span>'
        '</p></div></body></tt>';
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.dark),
      size: const Size(320, 844),
      playback: PlaybackState(
        processingState: AudioProcessingState.ready,
        playing: false,
        updatePosition: const Duration(seconds: 2),
      ),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    await tester.tap(findAppIcon(CupertinoIcons.quote_bubble));
    await settlePlayer(tester);

    final paintFinder = find.descendant(
      of: find.bySemanticsLabel(lyricText),
      matching: find.byType(CustomPaint),
    );
    final painter = tester.widget<CustomPaint>(paintFinder).painter!;
    final size = tester.getSize(paintFinder);
    final highlightedPixels = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      painter.paint(Canvas(recorder), size);
      final picture = recorder.endRecording();
      final image = await picture.toImage(
        size.width.ceil(),
        size.height.ceil(),
      );
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      var upper = 0;
      var lower = 0;
      for (var y = 0; y < image.height; y++) {
        for (var x = 0; x < image.width; x++) {
          if (bytes.getUint8((y * image.width + x) * 4 + 3) < 230) continue;
          if (y < image.height ~/ 2) {
            upper++;
          } else {
            lower++;
          }
        }
      }
      image.dispose();
      picture.dispose();
      return (upper, lower);
    });
    expect(highlightedPixels!.$1, greaterThan(0));
    expect(highlightedPixels.$2, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('short timed lyric starts at the lyrics inset', (tester) async {
    await pumpNowPlaying(tester);

    mediaItems.add(item('timed'));
    await settlePlayer(tester);
    await tester.tap(find.byKey(const ValueKey('material-lyrics-toggle')));
    await settlePlayer(tester);

    // Material lines start-align as Mornye's do, at Material's own inset.
    final lyric = find.bySemanticsLabel('Short');
    expect(lyric, findsOneWidget);
    expect(tester.getRect(lyric).left, closeTo(24, 1));
  });

  testWidgets('Now Playing menu exposes Go to Album when album is known', (
    tester,
  ) async {
    await pumpNowPlaying(tester);
    mediaItems.add(item('first'));
    await settlePlayer(tester);

    await tester.tap(findAppIcon(Icons.more_vert));
    await settlePlayer(tester);

    expect(find.text('Go to Album'), findsOneWidget);
    expect(findAppIcon(Icons.album_outlined), findsOneWidget);
  });

  testWidgets('Now Playing menu exposes sleep timer duration choices', (
    tester,
  ) async {
    await pumpNowPlaying(tester);
    mediaItems.add(item('first'));
    await settlePlayer(tester);

    await tester.tap(findAppIcon(Icons.more_vert));
    await settlePlayer(tester);
    await tester.tap(find.text('Sleep timer'));
    await settlePlayer(tester);

    expect(find.text('15 min'), findsOneWidget);
    expect(find.text('30 min'), findsOneWidget);
    expect(find.text('45 min'), findsOneWidget);
    expect(find.text('60 min'), findsOneWidget);
    expect(find.text('End of song'), findsOneWidget);
    expect(find.text('Turn off'), findsNothing);
  });

  testWidgets('the sleep timer sheet says when a running timer ends', (
    tester,
  ) async {
    await pumpNowPlaying(tester, controller: _SleepingController());
    mediaItems.add(item('first'));
    await settlePlayer(tester);

    await tester.tap(findAppIcon(Icons.more_vert));
    await settlePlayer(tester);
    await tester.tap(find.text('Sleep timer'));
    await settlePlayer(tester);

    expect(find.text('15 min'), findsOneWidget);
    expect(find.text('Playback pauses when this song ends'), findsOneWidget);
    expect(find.text('Turn off'), findsOneWidget);
    expect(
      tester.getSemantics(find.text('End of song')),
      isSemantics(isButton: true, isSelected: true),
    );
  });

  testWidgets('Now Playing menu opens Speed and pitch with its value', (
    tester,
  ) async {
    await pumpNowPlaying(tester);
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    ProviderScope.containerOf(
        tester.element(find.byType(NowPlayingScreen)),
      ).read(settingsProvider.notifier)
      ..setPlaybackSpeed(1.25)
      ..setPlaybackPitch(2);
    await settlePlayer(tester);

    await tester.tap(findAppIcon(Icons.more_vert));
    await settlePlayer(tester);
    final row = find.text('Speed and pitch');
    await tester.ensureVisible(row);
    expect(find.text('1.25x, +2 semitones'), findsOneWidget);
    await tester.tap(row);
    await settlePlayer(tester);
    expect(find.byType(PlaybackTempoControls), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (form, size) in [
    ('phone', const Size(411, 890)),
    ('tablet', const Size(1180, 820)),
  ]) {
    testWidgets('a $form keeps the Now Playing menu for what its rows open', (
      tester,
    ) async {
      await pumpNowPlaying(
        tester,
        theme: AppTheme.dark(),
        size: size,
        controller: _SleepingController(),
      );
      mediaItems.add(item('first'));
      await settlePlayer(tester);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(NowPlayingScreen)),
      );
      await tester.tap(findAppIcon(Icons.more_vert));
      await settlePlayer(tester);
      final open = openSurfaces();
      for (final (row, page) in [
        (l10n.nowPlayingSleepTimer, find.text('15 min')),
        (l10n.playbackTempoTitle, find.byType(PlaybackTempoControls)),
        (l10n.nowPlayingDetails, find.text(l10n.trackMetadata)),
        (l10n.trackMetadataShare, find.text(l10n.shareSongName)),
      ]) {
        final line = find.text(row).hitTestable();
        await tester.ensureVisible(find.text(row).first);
        await tester.pump();
        await tester.tap(line.first);
        await settlePlayer(tester);
        expect(page.hitTestable(), findsOneWidget, reason: row);
        expect(openSurfaces(), open, reason: row);
        await tester.tap(backButton());
        await settlePlayer(tester);
        expect(page.hitTestable(), findsNothing, reason: row);
        expect(line, findsWidgets, reason: row);
        expect(openSurfaces(), open, reason: row);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the sleep timer closes its menu, but not once left', (
    tester,
  ) async {
    await pumpNowPlaying(
      tester,
      theme: AppTheme.dark(),
      size: const Size(411, 890),
      controller: _SleepingController(),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    await tester.tap(findAppIcon(Icons.more_vert));
    await settlePlayer(tester);
    final open = openSurfaces();
    await tester.tap(find.text('Sleep timer'));
    await settlePlayer(tester);
    await tester.tap(find.text('15 min'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(backButton());
    await turnPage(tester);
    await turnPage(tester);
    expect(openSurfaces(), open);

    await tester.tap(find.text('Sleep timer'));
    await settlePlayer(tester);
    await tester.tap(find.text('15 min'));
    await turnPage(tester);
    await turnPage(tester);
    expect(openSurfaces(), open - 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the chapters are a page of the Now Playing menu', (
    tester,
  ) async {
    await pumpNowPlaying(
      tester,
      theme: AppTheme.dark(),
      size: const Size(411, 890),
      controller: _SleepingController(),
      chapters: const [
        MediaChapter(title: 'Opening', start: Duration.zero),
        MediaChapter(title: 'Middle', start: Duration(minutes: 1)),
      ],
    );
    mediaItems.add(
      item(
        'first',
      ).copyWith(extras: const {'kind': 'episode', 'collectionId': 'show-1'}),
    );
    await settlePlayer(tester);
    await tester.tap(findAppIcon(Icons.more_vert));
    await settlePlayer(tester);
    final open = openSurfaces();
    final row = find.text('Chapters').hitTestable();
    await tester.tap(row.last);
    await settlePlayer(tester);
    expect(find.text('Middle').hitTestable(), findsOneWidget);
    expect(openSurfaces(), open);
    await tester.tap(backButton());
    await settlePlayer(tester);
    expect(openSurfaces(), open);

    // A chapter picked there closes the whole menu.
    await tester.tap(row.last);
    await settlePlayer(tester);
    await tester.tap(find.text('Middle').hitTestable());
    await settlePlayer(tester);
    expect(openSurfaces(), open - 1);
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets(
      '${mornye ? 'Mornye' : 'Material'} shows a changed speed and pitch '
      'beside the timeline',
      (tester) async {
        await pumpNowPlaying(
          tester,
          theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
          size: mornye ? const Size(393, 852) : const Size(1080, 1920),
        );
        mediaItems.add(item('first'));
        await settlePlayer(tester);
        const badge = ValueKey('playback-tempo-badge');
        expect(find.byKey(badge), findsNothing);

        final settings = ProviderScope.containerOf(
          tester.element(find.byType(NowPlayingScreen)),
        ).read(settingsProvider.notifier);
        settings
          ..setPlaybackSpeed(1.25)
          ..setPlaybackPitch(-2);
        await settlePlayer(tester);
        expect(find.byKey(badge).hitTestable(), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(PlayerPlaybackControls),
            matching: find.text('1.25x · −2'),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(badge));
        await settlePlayer(tester);
        expect(find.byType(PlaybackTempoControls), findsOneWidget);
        if (mornye) {
          expect(
            Theme.of(
              tester.element(find.byType(PlaybackTempoControls)),
            ).brightness,
            Brightness.dark,
          );
        }
        // On a phone the sheet may have to scroll to its last row.
        await tester.ensureVisible(find.text('Reset'));
        await settlePlayer(tester);
        await tester.tap(find.text('Reset'));
        await settlePlayer(tester);
        await tester.tapAt(const Offset(10, 10));
        await settlePlayer(tester);
        expect(find.byType(PlaybackTempoControls), findsNothing);
        expect(find.byKey(badge), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Mornye player menu opens Speed and pitch', (tester) async {
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.dark),
      size: const Size(393, 780),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    ProviderScope.containerOf(
      tester.element(find.byType(NowPlayingScreen)),
    ).read(settingsProvider.notifier).setPlaybackKeepPitch(false);
    await settlePlayer(tester);

    await tester.tap(findAppIcon(CupertinoIcons.ellipsis).hitTestable());
    await settlePlayer(tester);
    final menu = find.byType(MornyePlayerActionsSheet);
    final row = find.descendant(
      of: menu,
      matching: find.text('Speed and pitch'),
    );
    await tester.ensureVisible(row);
    expect(
      find.descendant(of: menu, matching: find.text('Pitch follows speed')),
      findsOneWidget,
    );
    expect(findAppIcon(CupertinoIcons.gauge), findsOneWidget);
    await tester.tap(row);
    await settlePlayer(tester);
    expect(find.byType(PlaybackTempoControls), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Now Playing menu scrolls to its last action on a short screen', (
    tester,
  ) async {
    await pumpNowPlaying(tester, size: const Size(360, 560));
    mediaItems.add(item('first'));
    await settlePlayer(tester);

    await tester.tap(findAppIcon(Icons.more_vert));
    await settlePlayer(tester);
    expect(tester.takeException(), isNull);

    final last = find.text('Open in external player');
    await tester.scrollUntilVisible(
      last,
      100,
      scrollable: find
          .descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(last.hitTestable(), findsOneWidget);
    // The song title stays above the list it scrolled.
    expect(
      find
          .descendant(
            of: find.byType(BottomSheet),
            matching: find.text('First'),
          )
          .hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets(
      '${mornye ? 'Mornye' : 'Material'} player menu opens the cover viewer',
      (tester) async {
        await pumpNowPlaying(
          tester,
          theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
          size: const Size(393, 780),
        );
        mediaItems.add(
          item('first').copyWith(artUri: Uri.file('/no/such/cover.jpg')),
        );
        await settlePlayer(tester);

        await tester.tap(
          findAppIcon(
            mornye ? CupertinoIcons.ellipsis : Icons.more_vert,
          ).hitTestable(),
        );
        await settlePlayer(tester);
        final row = find.text('View Cover');
        await tester.ensureVisible(row);
        await tester.tap(row);
        await tester.pump(const Duration(milliseconds: 300));
        await settlePlayer(tester);
        expect(find.byType(CoverViewer), findsOneWidget);
        // The player's own cover gestures stay as they were.
        expect(find.byType(NowPlayingScreen), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await settlePlayer(tester);
        expect(find.byType(CoverViewer), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a Material phone header ends in More alone, without a title', (
    tester,
  ) async {
    await pumpNowPlaying(
      tester,
      theme: AppTheme.light(),
      size: const Size(412, 915),
      paired: true,
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    final appBar = tester.widget<AppBar>(find.byType(AppBar));
    // Only a running sleep timer shows there.
    expect(
      appBar.title,
      isA<SleepTimerPill>().having((pill) => pill.title, 'title', isNull),
    );
    expect(
      find.descendant(
        of: find.byType(SleepTimerPill),
        matching: find.byType(Text),
      ),
      findsNothing,
    );
    // The foot of the player and More open its queue.
    expect(appBar.actions, hasLength(1));
    expect(findAppIcon(Icons.queue_music), findsNothing);
    // The paired computer is one of the output button's routes instead.
    expect(find.byType(LinkDevicesButton), findsNothing);
    expect(
      tester.widget<AudioOutputButton>(find.byType(AudioOutputButton)),
      isA<AudioOutputButton>().having((b) => b.linkDevices, 'link', isTrue),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Material phone keeps its controls in tonal shapes, the '
      'transport across the content width', (tester) async {
    await pumpNowPlaying(
      tester,
      theme: AppTheme.light(),
      size: const Size(412, 915),
      playback: PlaybackState(shuffleMode: AudioServiceShuffleMode.all),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    // Previous and next sit in their tonal shapes beside the play button,
    // stretched so the group's ends meet the footer's.
    final transport = find.descendant(
      of: find.byType(ExpressivePlaybackTransport),
      matching: find.byType(IconButton),
    );
    expect(transport, findsNWidgets(3));
    expect(
      tester
          .widgetList<IconButton>(transport)
          .map((b) => b.style!.shapeVariant),
      [
        ButtonShapeVariant.square,
        ButtonShapeVariant.round,
        ButtonShapeVariant.square,
      ],
    );
    for (final button in transport.evaluate()) {
      expect(
        IconButtonTheme.variantOf(button),
        StyleVariant.material3Expressive,
      );
      expect(
        (button.widget as IconButton).style!.backgroundColor!.resolve({}),
        isNotNull,
      );
    }
    final previous = tester.getRect(transport.first);
    final next = tester.getRect(transport.last);
    expect(previous.left, 28);
    expect(next.right, 412 - 28);
    expect(
      previous.left,
      tester.getRect(find.byKey(const ValueKey('material-lyrics-toggle'))).left,
    );
    expect(next.right, tester.getRect(find.byType(AudioOutputButton)).right);
    expect(tester.getRect(find.text('0:00')).left, previous.left);
    expect(previous.width, greaterThan(68));
    // The footer's controls keep their containers; shuffle and repeat are
    // one connected pair, shuffle filled while on.
    expect(
      tester
          .widget<ExpressiveIconButton>(
            find.byKey(const ValueKey('material-lyrics-toggle')),
          )
          .backgroundColor,
      isNotNull,
    );
    expect(
      tester
          .widget<AudioOutputButton>(find.byType(AudioOutputButton))
          .backgroundColor,
      isNotNull,
    );
    final segments = tester
        .widgetList<Material>(
          find.descendant(
            of: find.byType(PlayerPlaybackModeToolbar),
            matching: find.byType(Material),
          ),
        )
        .toList();
    expect(segments, hasLength(2));
    expect(segments.first.color, isNot(segments.last.color));
    expect(tester.takeException(), isNull);
  });

  // The backdrop under the controls is the scheme's surface with the
  // blurred cover at 28% (MaterialPlayerBackdrop). Every control shape
  // stands at least 1.3:1 from it, its icon 3:1 from the shape, and a
  // selected shape 1.5:1 from a resting one, whatever the cover.
  for (final (name, cover) in const [
    ('gray', Color(0xFFC8C8C8)),
    ('near-black', Color(0xFF101010)),
    ('near-white', Color(0xFFF4F4F4)),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('a Material phone keeps its control shapes off a $name '
          'cover\'s backdrop (${brightness.name})', (tester) async {
        final scheme = ColorScheme.fromSeed(
          seedColor: cover,
          brightness: brightness,
          dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
        );
        PlayerArtworkTheme.debugPalette = _SchemePalette(scheme);
        addTearDown(() => PlayerArtworkTheme.debugPalette = null);
        await pumpNowPlaying(
          tester,
          theme: brightness == Brightness.dark
              ? AppTheme.dark()
              : AppTheme.light(),
          size: const Size(412, 915),
          playback: PlaybackState(shuffleMode: AudioServiceShuffleMode.all),
        );
        mediaItems.add(
          item('first').copyWith(artUri: Uri.file('/covers/$name.png')),
        );
        await settlePlayer(tester);
        final transport = tester.widget<ExpressivePlaybackTransport>(
          find.byType(ExpressivePlaybackTransport),
        );
        expect(transport.colorScheme.primary, scheme.primary);

        final sides = find.descendant(
          of: find.byType(ExpressivePlaybackTransport),
          matching: find.byType(IconButton),
        );
        (Color, Color) side(Finder button) {
          final decoration = tester.widget<IconButton>(button).style!;
          return (
            decoration.backgroundColor!.resolve({})!,
            decoration.foregroundColor!.resolve({})!,
          );
        }

        final lyrics = tester.widget<ExpressiveIconButton>(
          find.byKey(const ValueKey('material-lyrics-toggle')),
        );
        final output = tester.widget<AudioOutputButton>(
          find.byType(AudioOutputButton),
        );
        // Shuffle is on, repeat off.
        (Color, Color) segment(int index) {
          final segment = find
              .descendant(
                of: find.byType(PlayerPlaybackModeToolbar),
                matching: find.byType(Material),
              )
              .at(index);
          return (
            tester.widget<Material>(segment).color!,
            tester
                .widget<AppIcon>(
                  find.descendant(of: segment, matching: find.byType(AppIcon)),
                )
                .color!,
          );
        }

        final resting = {
          'previous': side(sides.first),
          'next': side(sides.last),
          'lyrics': (lyrics.backgroundColor!, lyrics.foregroundColor!),
          'output': (output.backgroundColor!, output.color!),
          'repeat': segment(1),
        };
        final selected = segment(0);
        for (final backdrop in [
          scheme.surface,
          Color.alphaBlend(cover.withValues(alpha: 0.28), scheme.surface),
        ]) {
          Color shown(Color fill) => Color.alphaBlend(fill, backdrop);
          for (final MapEntry(key: label, value: (fill, icon)) in {
            ...resting,
            'shuffle': selected,
          }.entries) {
            expect(
              _contrast(shown(fill), backdrop),
              greaterThanOrEqualTo(1.3),
              reason: '$label on $backdrop',
            );
            expect(
              _contrast(icon, shown(fill)),
              greaterThanOrEqualTo(3),
              reason: '$label icon on $backdrop',
            );
          }
          expect(
            _contrast(shown(selected.$1), shown(resting['repeat']!.$1)),
            greaterThanOrEqualTo(1.5),
          );
          // The play button stays the strongest shape.
          expect(
            _contrast(scheme.primary, backdrop),
            greaterThan(_contrast(shown(selected.$1), backdrop)),
          );
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('a Material phone shows the volume until its menu hides it', (
    tester,
  ) async {
    await pumpNowPlaying(
      tester,
      theme: AppTheme.light(),
      size: const Size(412, 915),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    expect(find.byType(PlayerVolumeControl), findsOneWidget);

    await tester.tap(findAppIcon(Icons.more_vert));
    await settlePlayer(tester);
    await tester.ensureVisible(find.text('Hide volume'));
    await tester.tap(find.text('Hide volume'));
    await settlePlayer(tester);
    expect(find.byType(PlayerVolumeControl), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Now Playing menu hides and restores the volume', (tester) async {
    await pumpNowPlaying(tester);
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    expect(find.byType(PlayerVolumeControl), findsOneWidget);

    await tester.tap(findAppIcon(Icons.more_vert));
    await settlePlayer(tester);
    await tester.tap(find.text('Hide volume'));
    await settlePlayer(tester);
    expect(find.byType(PlayerVolumeControl), findsNothing);
    expect(find.byType(PlayerPlaybackControls), findsOneWidget);

    await tester.tap(findAppIcon(Icons.more_vert));
    await settlePlayer(tester);
    await tester.tap(find.text('Show volume'));
    await settlePlayer(tester);
    expect(find.byType(PlayerVolumeControl), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Mornye player menu hides the volume in both orientations', (
    tester,
  ) async {
    await pumpNowPlaying(
      tester,
      theme: MornyeTheme.build(Brightness.dark),
      size: const Size(393, 780),
    );
    mediaItems.add(item('first'));
    await settlePlayer(tester);
    expect(find.byType(PlayerVolumeControl), findsOneWidget);

    await tester.tap(findAppIcon(CupertinoIcons.ellipsis).hitTestable());
    await settlePlayer(tester);
    await tester.ensureVisible(find.text('Hide volume'));
    await tester.tap(find.text('Hide volume'));
    await settlePlayer(tester);
    expect(find.byType(PlayerVolumeControl), findsNothing);
    final transport = find.byType(PlayerPlaybackControls);
    expect(
      tester.getRect(transport).bottom,
      lessThan(tester.getRect(findAppIcon(CupertinoIcons.quote_bubble)).top),
    );

    tester.view.physicalSize = const Size(844, 390);
    await settlePlayer(tester);
    expect(find.byType(PlayerVolumeControl), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

Map<String, dynamic> _lyricsDto(ParsedLyrics value) => {
  'synced': value.synced,
  'wordSynced': value.wordSynced,
  'plainText': value.plainText,
  'writers': value.writers,
  'provider': value.provider,
  'lines': [
    for (final line in value.lines)
      {
        'timeMs': line.time.inMilliseconds,
        'endMs': line.end?.inMilliseconds,
        'text': line.text,
        'words': [for (final word in line.words) _wordDto(word)],
        'romanization': line.romanization,
        'romanizationWords': [
          for (final word in line.romanizationWords) _wordDto(word),
        ],
        'translation': line.translation,
        'voice': line.voice == null
            ? null
            : {
                'id': line.voice!.id,
                'index': line.voice!.index,
                'isGroup': line.voice!.isGroup,
              },
        'isBackground': line.isBackground,
        'vocalGroup': line.vocalGroup,
      },
  ],
};

Map<String, dynamic> _wordDto(LyricWord word) => {
  'timeMs': word.time.inMilliseconds,
  'endMs': word.end?.inMilliseconds,
  'text': word.text,
};

class _QueueController extends MusicPlayerController {
  _QueueController(this.onSelected);
  final void Function(int) onSelected;
  final selected = <int>[];

  @override
  Future<void> jumpTo(int index) async {
    selected.add(index);
    onSelected(index);
  }
}

class _SleepingController extends MusicPlayerController {
  @override
  SleepTimerMode get sleepTimerMode => SleepTimerMode.endOfItem;

  @override
  bool get sleepAtEndOfSong => true;

  @override
  void setSleepTimer(Duration duration) {}

  @override
  Future<void> skipToChapter(int index) async {}
}

class _SeekController extends MusicPlayerController {
  final seeks = <Duration>[];
  final completions = <Completer<void>>[];

  @override
  Future<void> seek(Duration position) {
    seeks.add(position);
    final completion = Completer<void>();
    completions.add(completion);
    return completion.future;
  }
}

/// A computer playing in the phone's place; the player reads only its name
/// and the song on its way there.
class _TestRemote implements RemotePlayback {
  @override
  String get name => 'Studio PC';

  @override
  Stream<RemoteTransfer?> get transfers => Stream.value(null);

  @override
  Stream<double> get volumes => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Notes each cover a scheme is asked for, and knows none ahead.
class _RecordingPalette extends PlayerArtworkPalette {
  final asked = <String>[];

  @override
  ColorScheme? peek(String source, Brightness brightness) => null;

  @override
  Future<ColorScheme?> resolve(String source, Brightness brightness) async {
    asked.add(source);
    return null;
  }
}

/// Gives every cover [scheme].
class _SchemePalette extends PlayerArtworkPalette {
  _SchemePalette(this.scheme);

  final ColorScheme scheme;

  @override
  ColorScheme? peek(String source, Brightness brightness) => scheme;

  @override
  Future<ColorScheme?> resolve(String source, Brightness brightness) async =>
      scheme;
}

/// The WCAG contrast ratio of two opaque colours.
double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05;
  final y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

class _TestCollections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);

  @override
  Future<bool> toggleLoved(Track track) async {
    final key = trackCollectionKey(track);
    final added = !state.isLoved(track);
    state = state.copyWith(
      loved: added
          ? [
              ...state.loved,
              CollectionTrackEntry(
                key: key,
                track: track,
                addedAt: DateTime.now(),
              ),
            ]
          : state.loved.where((entry) => entry.key != key).toList(),
    );
    return added;
  }
}
