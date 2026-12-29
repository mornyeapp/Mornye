import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/transcript_provider.dart';
import 'package:mornye/services/lyrics_translation.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/desktop/desktop_inspector.dart';
import 'package:mornye/widgets/desktop/desktop_now_playing.dart';
import 'package:mornye/widgets/desktop/desktop_shortcuts.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show DesktopWindowMode, desktopWindowFullScreen, desktopWindowMode;
import 'package:mornye/widgets/mornye_player_queue.dart';
import 'package:mornye/widgets/playback_tempo_sheet.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_kinds/player_transcript.dart';
import 'package:mornye/widgets/player_lyrics.dart';
import 'package:mornye/widgets/player_playback_controls.dart';
import 'package:mornye/widgets/player_volume_control.dart';

import 'support/app_icon_finder.dart';
import 'support/empty_lyrics_sidecar.dart';
import 'support/fixed_settings.dart';
import 'support/tooltip_finder.dart';

const _track = MediaItem(
  id: 'track',
  title: 'A song',
  artist: 'An artist',
  duration: Duration(minutes: 4),
  extras: {'source': '/music/song.flac'},
);

String _timestamp(int seconds) =>
    '[${(seconds ~/ 60).toString().padLeft(2, '0')}:'
    '${(seconds % 60).toString().padLeft(2, '0')}.00]';

final _lrc = [
  for (var i = 0; i < 80; i++) '${_timestamp(i * 3)}Lyric line $i',
].join('\n');

/// Looping animations elsewhere in the player keep pumpAndSettle busy.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

const _ttml = '''
<tt xmlns="http://www.w3.org/ns/ttml"><body><div>
<p begin="0s" end="120s"><span begin="0s" end="60s">Timed </span><span begin="60s" end="120s">words</span></p>
</div></body></tt>
''';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    debugDesktopPlatformOverride = true;
    desktopInspectorPanel.value = null;
    DesktopNowPlaying.debugResetRestingPanel();
  });

  tearDown(() {
    debugDesktopPlatformOverride = null;
    desktopInspectorPanel.value = null;
  });

  for (final mornye in [false, true]) {
    testWidgets(
      'desktop opens bilingual transcripts without chapters ($mornye)',
      (tester) async {
        tester.view.physicalSize = const Size(1520, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final episode = _track.copyWith(
          extras: const {'kind': 'episode', 'source': '/episode.mp3'},
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentMediaItemProvider.overrideWithBuild(
                (ref, notifier) => Stream.value(episode),
              ),
              playbackStateProvider.overrideWith(
                (ref) => Stream.value(PlaybackState()),
              ),
              playQueueProvider.overrideWith((ref) => Stream.value([episode])),
              systemVolumeProvider.overrideWith((ref) => Stream.value(0.5)),
              transcriptProvider.overrideWith(
                (ref, item) async => LyricsParser.parse('[00:01.00]The train'),
              ),
              translatedTranscriptProvider.overrideWith(
                (ref, request) async =>
                    const LyricsTranslationResult(['Kereta']),
              ),
              speechModelInstalledProvider.overrideWith((ref) async => false),
            ],
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.dark)
                  : AppTheme.dark(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(body: DesktopNowPlaying()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(PlayerTranscript), findsNothing);
        await tester.tap(findByTooltip('Transcript').first);
        await tester.pumpAndSettle();
        SyncedLyricsView reader() =>
            tester.widget(find.byType(SyncedLyricsView));
        expect(reader().lyrics.lines.single.text, 'The train');
        expect(reader().lyrics.lines.single.translation, 'Kereta');
        expect(reader().showTranslation, isTrue);
        // The translation toggle sits in the menu, as in the lyrics menu.
        await tester.tap(find.byKey(const ValueKey('transcript-options')));
        await tester.pumpAndSettle();
        expect(find.text('Chapters'), findsNothing);
        await tester.tap(find.text('Hide Translation').last);
        await tester.pumpAndSettle();
        expect(reader().showTranslation, isFalse);
      },
    );

    testWidgets(
      '${mornye ? 'Mornye' : 'Material'} hidden lyrics stop word sweep frames',
      (tester) async {
        tester.view.physicalSize = const Size(1520, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final playback = StreamController<PlaybackState>();
        addTearDown(playback.close);
        void reportPosition(int seconds, {bool playing = false}) =>
            playback.add(
              PlaybackState(
                playing: playing,
                processingState: AudioProcessingState.ready,
                updatePosition: Duration(seconds: seconds),
              ),
            );
        reportPosition(1);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentMediaItemProvider.overrideWithBuild(
                (ref, notifier) => Stream.value(_track),
              ),
              playbackStateProvider.overrideWith((ref) => playback.stream),
              playQueueProvider.overrideWith(
                (ref) => Stream.value(const [_track]),
              ),
              systemVolumeProvider.overrideWith((ref) => Stream.value(0.5)),
            ],
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.dark)
                  : AppTheme.dark(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: DesktopNowPlaying(
                  metadataControllerFactory: () => PlayerMetadataController(
                    readMetadata: (_) async => {'lyrics': _ttml},
                    parseLyrics: (raw) async => LyricsParser.parse(raw!),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        final view = find.byType(SyncedLyricsView);
        final retainedState = tester.state(view);
        expect(tester.widget<SyncedLyricsView>(view).animateWords, isFalse);
        reportPosition(90);
        await tester.pump();

        desktopInspectorPanel.value = DesktopInspectorPanel.lyrics;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        final paint = find.descendant(
          of: view,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is CustomPaint &&
                widget.painter.runtimeType.toString() ==
                    '_TimedLyricSweepPainter',
          ),
        );
        expect(paint, findsOneWidget);
        final painter = tester.widget<CustomPaint>(paint).painter!;
        // ignore: avoid_dynamic_calls
        final position = (painter as dynamic).currentPosition() as Duration;
        expect(position, const Duration(seconds: 90));
        var repaints = 0;
        void repaint() => repaints++;
        painter.addListener(repaint);
        addTearDown(() => painter.removeListener(repaint));
        await tester.pump(const Duration(milliseconds: 100));
        expect(repaints, 0);
        reportPosition(90, playing: true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(repaints, greaterThan(0));

        // Mornye closes the panel side and its words move while it fades
        // out; Material turns to Up next, which hides the lyrics at once.
        desktopInspectorPanel.value = null;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.widget<SyncedLyricsView>(view).animateWords, mornye);
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        expect(tester.widget<SyncedLyricsView>(view).animateWords, isFalse);
        final hiddenRepaints = repaints;
        await tester.pump(const Duration(seconds: 1));
        expect(repaints, hiddenRepaints);
        expect(tester.state(view), same(retainedState));

        desktopInspectorPanel.value = DesktopInspectorPanel.lyrics;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.widget<SyncedLyricsView>(view).animateWords, isTrue);
        expect(tester.state(view), same(retainedState));
        final resumedRepaints = repaints;
        await tester.pump(const Duration(milliseconds: 100));
        expect(repaints, greaterThan(resumedRepaints));

        desktopInspectorPanel.value = DesktopInspectorPanel.upNext;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.widget<SyncedLyricsView>(view).animateWords, isFalse);
        final queueRepaints = repaints;
        await tester.pump(const Duration(seconds: 1));
        expect(repaints, queueRepaints);
        expect(tester.state(view), same(retainedState));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('Material lyrics toggle paints only the playing line', (
    tester,
  ) async {
    // A Retina window, where a half logical pixel is a device pixel.
    tester.view.physicalSize = const Size(3024, 1964);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final playback = StreamController<PlaybackState>();
    addTearDown(playback.close);
    PlaybackState pausedAt(int seconds) => PlaybackState(
      processingState: AudioProcessingState.ready,
      updatePosition: Duration(seconds: seconds),
    );
    // Paused mid-song, on line 40.
    playback.add(pausedAt(121));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream.value(_track),
          ),
          playbackStateProvider.overrideWith((ref) => playback.stream),
          playQueueProvider.overrideWith((ref) => Stream.value(const [_track])),
          systemVolumeProvider.overrideWith((ref) => Stream.value(0.5)),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: DesktopNowPlaying(
              metadataControllerFactory: () => PlayerMetadataController(
                readMetadata: (_) async => {'lyrics': _lrc},
                parseLyrics: (raw) async => LyricsParser.parse(raw!),
              ),
            ),
          ),
        ),
      ),
    );
    // Looping animations elsewhere in the player keep pumpAndSettle busy.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    final view = find.byType(SyncedLyricsView);
    final cover = find.byWidgetPredicate(
      (widget) => widget is PlayerArtwork && widget.iconSize == 96,
    );
    final coverWidths = <int?>{};
    var playingLine = 40;
    expect(view, findsOneWidget);
    final lyricsState = tester.state(view);

    // Lets the hidden lyrics finish scrolling to the playing line.
    Future<void> followPlayback() async {
      for (var frame = 0; frame < 60; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    await followPlayback();

    bool listShown() {
      final list = find
          .descendant(of: view, matching: find.byType(Scrollable))
          .first;
      final hiding = find.descendant(
        of: view,
        matching: find.ancestor(of: list, matching: find.byType(Opacity)),
      );
      return tester
          .renderObjectList<RenderOpacity>(hiding)
          .every((opacity) => opacity.opacity > 0);
    }

    // Checks what the last frame painted: render objects keep the layout
    // and opacity of that frame even after a post-frame scroll jump.
    void checkFrame(String label) {
      coverWidths.add(tester.widget<PlayerArtwork>(cover).cacheWidth);
      expect(find.byType(AppLoadingIndicator), findsNothing, reason: label);
      expect(
        tester.state(view),
        same(lyricsState),
        reason: '$label rebuilt the lyrics',
      );

      final panel = tester.renderObject<RenderOpacity>(
        find.ancestor(of: view, matching: find.byType(Opacity)).first,
      );
      final layer = tester.renderObject<RenderAnimatedOpacity>(
        find.ancestor(of: view, matching: find.byType(AnimatedOpacity)).first,
      );
      final slide = tester.widget<Transform>(
        find.ancestor(of: view, matching: find.byType(Transform)).first,
      );
      final dx = slide.transform.getTranslation().x * 2;
      expect(dx, dx.roundToDouble(), reason: '$label slid between pixels');

      // The lyrics cross-fade with Up next, which the page rests on.
      if (panel.opacity == 0 || layer.opacity.value == 0) return;
      expect(listShown(), isTrue, reason: '$label hid the lyrics');
      final viewport = tester.getRect(
        find.descendant(of: view, matching: find.byType(Scrollable)).first,
      );
      final playing = find.descendant(
        of: view,
        matching: find.text('Lyric line $playingLine'),
      );
      expect(playing, findsOneWidget, reason: label);
      expect(
        tester.getCenter(playing).dy,
        moreOrLessEquals(viewport.center.dy, epsilon: 1),
        reason: '$label painted another line in the middle',
      );
    }

    for (var cycle = 0; cycle < 2; cycle++) {
      desktopInspectorPanel.value = DesktopInspectorPanel.lyrics;
      for (var frame = 0; frame < 40; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        checkFrame('open $cycle frame $frame');
      }
      // Hiding the lyrics turns the page to Up next.
      desktopInspectorPanel.value = null;
      for (var frame = 0; frame < 25; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        checkFrame('close $cycle frame $frame');
      }
      playingLine += 10;
      playback.add(pausedAt(playingLine * 3 + 1));
      await followPlayback();
    }
    // Another app's window takes focus: the lyrics stay on screen and keep
    // following playback.
    desktopInspectorPanel.value = DesktopInspectorPanel.lyrics;
    await followPlayback();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    playingLine += 5;
    playback.add(pausedAt(playingLine * 3 + 1));
    await followPlayback();
    checkFrame('unfocused window');

    // The cover column resizes with the panel but decodes its cover once.
    expect(coverWidths, hasLength(1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('the panel a page rests on', () {
    Future<void> pumpPage(
      WidgetTester tester, {
      required Future<Map<String, dynamic>> Function() readMetadata,
      bool mornye = false,
      Size window = const Size(1520, 1000),
      bool shortcuts = false,
    }) async {
      tester.view.physicalSize = window;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentMediaItemProvider.overrideWithBuild(
              (ref, notifier) => Stream.value(_track),
            ),
            playbackStateProvider.overrideWith(
              (ref) => Stream.value(
                PlaybackState(processingState: AudioProcessingState.ready),
              ),
            ),
            playQueueProvider.overrideWith(
              (ref) => Stream.value(const [_track]),
            ),
            systemVolumeProvider.overrideWith((ref) => Stream.value(0.5)),
            if (shortcuts) ...[
              downloadHistoryProvider.overrideWithBuild(
                (ref, notifier) => DownloadHistoryState(),
              ),
              libraryCollectionsProvider.overrideWithBuild(
                (ref, notifier) => LibraryCollectionsState(isLoaded: true),
              ),
              settingsProvider.overrideWith(FixedSettingsNotifier.new),
            ],
          ],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: shortcuts
                ? (context, child) => DesktopShortcuts(child: child!)
                : null,
            home: Scaffold(
              body: DesktopNowPlaying(
                metadataControllerFactory: () => PlayerMetadataController(
                  readMetadata: (_) => readMetadata(),
                  parseLyrics: (raw) async => LyricsParser.parse(raw ?? ''),
                  sidecar: const EmptyLyricsSidecar(),
                  lrcFile: const EmptyLyricsSidecar(),
                ),
              ),
            ),
          ),
        ),
      );
      await settle(tester);
    }

    const lyricsLayer = ValueKey('desktop-now-playing-lyrics');
    // The panel side's opacity: a hidden side may keep its panel built.
    bool sideShown(WidgetTester tester) =>
        tester
            .renderObject<RenderOpacity>(
              find
                  .ancestor(
                    of: find.byKey(lyricsLayer),
                    matching: find.byType(Opacity),
                  )
                  .first,
            )
            .opacity ==
        1;
    bool showsLyrics(WidgetTester tester) =>
        sideShown(tester) &&
        !tester.widget<IgnorePointer>(find.byKey(lyricsLayer)).ignoring;
    bool showsQueue(WidgetTester tester) =>
        sideShown(tester) &&
        find.byType(DesktopMaterialQueue).evaluate().isNotEmpty;
    // The player column, faded out under a panel in a one pane window.
    double playerOpacity(WidgetTester tester) => tester
        .renderObject<RenderOpacity>(
          find
              .ancestor(
                of: find.byType(PlayerPlaybackControls),
                matching: find.byType(Opacity),
              )
              .first,
        )
        .opacity;

    Future<Map<String, dynamic>> withLyrics() async => {'lyrics': _lrc};

    for (final mornye in [false, true]) {
      testWidgets('borderless controls leave the lyrics and artwork in place '
          '(Mornye: $mornye)', (tester) async {
        desktopWindowMode.value = DesktopWindowMode.borderless;
        desktopNowPlayingOpen.value = true;
        addTearDown(() {
          desktopWindowMode.value = DesktopWindowMode.windowed;
          desktopNowPlayingOpen.value = false;
        });
        await pumpPage(
          tester,
          readMetadata: withLyrics,
          mornye: mornye,
          shortcuts: true,
        );
        desktopInspectorPanel.value = DesktopInspectorPanel.lyrics;
        await settle(tester);
        expect(showsLyrics(tester), isTrue);
        final player = find.byType(DesktopNowPlaying);
        final controls = findByTooltip('Minimize window').hitTestable();
        expect(tester.getTopLeft(player), Offset.zero);
        expect(controls, findsNothing);
        expect(find.text('Borderless'), findsNothing);
        final positions = [
          player,
          find.byType(PlayerArtwork).first,
          find.byKey(lyricsLayer),
        ];
        final before = positions.map(tester.getRect).toList();
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: const Offset(500, 70));
        addTearDown(mouse.removePointer);
        await mouse.moveTo(const Offset(500, 1));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(positions.map(tester.getRect), before);
        await settle(tester);
        expect(controls, findsOneWidget);
        expect(positions.map(tester.getRect), before);
        final closePlayer = find.byKey(
          const ValueKey('desktop-now-playing-close'),
        );
        final volume = find.byType(PlayerVolumeControl);
        final toolbar = find
            .ancestor(of: controls, matching: find.byType(Row))
            .first;
        expect(
          tester.getCenter(toolbar).dx,
          closeTo(tester.getCenter(player).dx, 1),
        );
        expect(closePlayer.hitTestable(), findsOneWidget);
        expect(volume.hitTestable(), findsOneWidget);
        await mouse.moveTo(const Offset(500, 240));
        await tester.pump(const Duration(seconds: 1));
        await settle(tester);
        expect(controls, findsNothing);
        expect(positions.map(tester.getRect), before);
        expect(showsLyrics(tester), isTrue);
        expect(desktopWindowFullScreen.value, isFalse);
        // The smallest desktop window at 130% interface size.
        tester.view.physicalSize = const Size(615, 461);
        await settle(tester);
        await mouse.moveTo(const Offset(500, 9));
        await settle(tester);
        expect(controls, findsOneWidget);
        expect(closePlayer.hitTestable(), findsOneWidget);
        expect(volume.hitTestable(), findsOneWidget);
        expect(
          tester.getTopRight(findByTooltip('Close').hitTestable()).dx,
          lessThan(tester.getTopLeft(volume).dx),
        );
        await tester.tap(closePlayer);
        await settle(tester);
        expect(desktopNowPlayingOpen.value, isFalse);
        expect(find.text('Borderless'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });

      testWidgets('${mornye ? 'Mornye' : 'Material'} with none chosen', (
        tester,
      ) async {
        await pumpPage(tester, readMetadata: withLyrics, mornye: mornye);
        expect(showsLyrics(tester), isFalse);
        if (mornye) {
          // Mornye's cover column stands alone.
          expect(find.byType(MornyePlayerQueue), findsNothing);
        } else {
          // Material shows Up next beside the player.
          expect(showsQueue(tester), isTrue);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets('Material shows one pane at a time when the window cannot '
        'hold both', (tester) async {
      // The smallest window, with a larger Interface size: 800 x 600 at 1.3.
      await pumpPage(
        tester,
        readMetadata: withLyrics,
        window: const Size(615, 461),
      );
      expect(showsQueue(tester), isFalse);
      expect(showsLyrics(tester), isFalse);
      expect(playerOpacity(tester), 1);
      // A chosen panel takes the page; choosing it again brings the player
      // back.
      desktopInspectorPanel.value = DesktopInspectorPanel.upNext;
      await settle(tester);
      expect(showsQueue(tester), isTrue);
      expect(playerOpacity(tester), 0);
      expect(tester.takeException(), isNull);
      desktopInspectorPanel.value = null;
      await settle(tester);
      expect(showsQueue(tester), isFalse);
      expect(playerOpacity(tester), 1);
      await tester.pumpWidget(const SizedBox.shrink());

      // The smallest window at the default size holds both, and its short
      // cover leaves the transport its width.
      await pumpPage(
        tester,
        readMetadata: withLyrics,
        window: const Size(800, 600),
      );
      expect(showsQueue(tester), isTrue);
      expect(playerOpacity(tester), 1);
      final cover = tester.getSize(
        find.byWidgetPredicate(
          (widget) => widget is PlayerArtwork && widget.iconSize == 96,
        ),
      );
      expect(cover.width, cover.height);
      expect(cover.width, lessThan(272));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('Material keeps the player inside a tall, narrow window', (
      tester,
    ) async {
      for (final window in const [Size(420, 800), Size(360, 900)]) {
        await pumpPage(tester, readMetadata: withLyrics, window: window);
        final cover = tester.getRect(
          find.byWidgetPredicate(
            (widget) => widget is PlayerArtwork && widget.iconSize == 96,
          ),
        );
        for (final part in [
          cover,
          tester.getRect(find.byType(PlayerPlaybackControls)),
        ]) {
          expect(part.left, greaterThanOrEqualTo(16));
          expect(part.right, lessThanOrEqualTo(window.width - 16));
        }
        final buttons = tester.getRect(
          find.byKey(const ValueKey('desktop-now-playing-tempo')),
        );
        expect(
          tester.getRect(find.byType(PlayerPlaybackControls)).bottom,
          lessThan(buttons.top - 8),
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('Mornye keeps the player in its half beside the lyrics', (
      tester,
    ) async {
      // The smallest window at the default size, then at 1.3.
      for (final window in [const Size(800, 600), const Size(615, 461)]) {
        await pumpPage(
          tester,
          readMetadata: withLyrics,
          mornye: true,
          window: window,
        );
        desktopInspectorPanel.value = DesktopInspectorPanel.lyrics;
        await settle(tester);
        expect(showsLyrics(tester), isTrue);
        final controls = tester.getRect(
          find.byType(PlayerPlaybackControls).first,
        );
        expect(controls.left, greaterThanOrEqualTo(0));
        expect(controls.right, lessThanOrEqualTo(window.width / 2));
        expect(tester.takeException(), isNull);
        desktopInspectorPanel.value = null;
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('Material turns to Up next when the lyrics hide and keeps '
        'them across a full screen close', (tester) async {
      addTearDown(() => desktopWindowFullScreen.value = false);
      await pumpPage(tester, readMetadata: withLyrics);
      desktopInspectorPanel.value = DesktopInspectorPanel.lyrics;
      await settle(tester);
      expect(showsLyrics(tester), isTrue);
      desktopInspectorPanel.value = null;
      await settle(tester);
      expect(showsLyrics(tester), isFalse);
      expect(showsQueue(tester), isTrue);

      // Closing the page in full screen drops the chosen panel, not the
      // lyrics the next opening rests on.
      desktopInspectorPanel.value = DesktopInspectorPanel.lyrics;
      await settle(tester);
      desktopWindowFullScreen.value = true;
      desktopInspectorPanel.value = null;
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpPage(tester, readMetadata: withLyrics);
      expect(showsLyrics(tester), isTrue);
      expect(showsQueue(tester), isFalse);

      // Its button hides them as it hides chosen ones.
      await tester.tap(findByTooltip('Lyrics (Ctrl+Shift+L)').first);
      await settle(tester);
      expect(showsLyrics(tester), isFalse);
      expect(showsQueue(tester), isTrue);
      expect(desktopInspectorPanel.value, isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('one press of the lyrics shortcut hides lyrics the page '
        'rests on, and the page reports what it shows', (tester) async {
      addTearDown(() => desktopWindowFullScreen.value = false);
      addTearDown(() => desktopNowPlayingOpen.value = false);
      await pumpPage(tester, readMetadata: withLyrics);
      desktopInspectorPanel.value = DesktopInspectorPanel.lyrics;
      await settle(tester);
      // Closed in full screen, the next opening rests on the lyrics.
      desktopWindowFullScreen.value = true;
      desktopInspectorPanel.value = null;
      await tester.pumpWidget(const SizedBox.shrink());
      desktopNowPlayingOpen.value = true;
      await pumpPage(tester, readMetadata: withLyrics, shortcuts: true);
      expect(showsLyrics(tester), isTrue);
      expect(desktopPanelOnScreen(), DesktopInspectorPanel.lyrics);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await settle(tester);
      expect(showsLyrics(tester), isFalse);
      expect(showsQueue(tester), isTrue);
      expect(desktopPanelOnScreen(), DesktopInspectorPanel.upNext);
      // The stored choice stays, so the shell opens no panel after.
      expect(desktopInspectorPanel.value, isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('Material rests on lyrics while they load and leaves them '
        'for Up next when the song has none', (tester) async {
      addTearDown(() => desktopWindowFullScreen.value = false);
      await pumpPage(tester, readMetadata: withLyrics);
      desktopInspectorPanel.value = DesktopInspectorPanel.lyrics;
      await settle(tester);
      desktopWindowFullScreen.value = true;
      desktopInspectorPanel.value = null;
      await tester.pumpWidget(const SizedBox.shrink());
      final read = Completer<Map<String, dynamic>>();
      await pumpPage(tester, readMetadata: () => read.future);
      expect(showsLyrics(tester), isTrue);
      read.complete(const {});
      await settle(tester);
      expect(showsLyrics(tester), isFalse);
      expect(showsQueue(tester), isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    const upNextTip = 'Up next (Ctrl+Shift+U)';
    const lyricsTip = 'Lyrics (Ctrl+Shift+L)';
    bool lit(WidgetTester tester, String tip) =>
        tester
            .widget<IconButton>(
              find
                  .ancestor(
                    of: findByTooltip(tip).first,
                    matching: find.byType(IconButton),
                  )
                  .first,
            )
            .isSelected ??
        false;
    double columnCenter(WidgetTester tester) =>
        tester.getCenter(find.byType(PlayerPlaybackControls).first).dx;
    Future<void> press(WidgetTester tester, String tip) async {
      await tester.tap(findByTooltip(tip).first);
      await settle(tester);
    }

    testWidgets('Material hides the Up next it rests on and brings it back, '
        'leaving the inspector alone', (tester) async {
      await pumpPage(tester, readMetadata: withLyrics);
      expect(showsQueue(tester), isTrue);
      expect(lit(tester, upNextTip), isTrue);
      final beside = columnCenter(tester);
      expect(beside, lessThan(1520 / 2));

      await tester.tap(findByTooltip(upNextTip).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      // The panel's own motion carries the column to the middle.
      expect(columnCenter(tester), greaterThan(beside));
      expect(columnCenter(tester), lessThan(1520 / 2));
      await settle(tester);
      expect(sideShown(tester), isFalse);
      expect(lit(tester, upNextTip), isFalse);
      // As the released page shows no panel: the cover column alone, centred.
      expect(columnCenter(tester), 1520 / 2);
      expect(desktopInspectorPanel.value, isNull);

      await press(tester, upNextTip);
      expect(showsQueue(tester), isTrue);
      expect(lit(tester, upNextTip), isTrue);
      expect(columnCenter(tester), beside);
      expect(desktopInspectorPanel.value, isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a hidden Up next stays hidden when the page opens again', (
      tester,
    ) async {
      await pumpPage(tester, readMetadata: withLyrics);
      await press(tester, upNextTip);
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpPage(tester, readMetadata: withLyrics);
      expect(sideShown(tester), isFalse);
      expect(lit(tester, upNextTip), isFalse);
      expect(columnCenter(tester), 1520 / 2);

      // An Up next chosen in the shell hides from the page the same way, and
      // closes the inspector as it always did.
      desktopInspectorPanel.value = DesktopInspectorPanel.upNext;
      await settle(tester);
      expect(showsQueue(tester), isTrue);
      await press(tester, upNextTip);
      expect(sideShown(tester), isFalse);
      expect(desktopInspectorPanel.value, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpPage(tester, readMetadata: withLyrics);
      expect(sideShown(tester), isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('lyrics replace Up next and give back what showed before '
        'them', (tester) async {
      await pumpPage(tester, readMetadata: withLyrics);
      await press(tester, lyricsTip);
      expect(showsLyrics(tester), isTrue);
      expect(lit(tester, lyricsTip), isTrue);
      expect(lit(tester, upNextTip), isFalse);
      await press(tester, lyricsTip);
      expect(showsQueue(tester), isTrue);
      expect(lit(tester, upNextTip), isTrue);

      await press(tester, upNextTip);
      await press(tester, lyricsTip);
      expect(showsLyrics(tester), isTrue);
      await press(tester, lyricsTip);
      expect(sideShown(tester), isFalse);
      expect(lit(tester, lyricsTip), isFalse);
      expect(lit(tester, upNextTip), isFalse);
      expect(columnCenter(tester), 1520 / 2);
      expect(desktopInspectorPanel.value, isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('one press of the Up next shortcut hides the Up next the page '
        'shows', (tester) async {
      addTearDown(() => desktopNowPlayingOpen.value = false);
      desktopNowPlayingOpen.value = true;
      await pumpPage(tester, readMetadata: withLyrics, shortcuts: true);
      expect(desktopPanelOnScreen(), DesktopInspectorPanel.upNext);
      Future<void> shortcut() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyU);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
        await settle(tester);
      }

      await shortcut();
      expect(sideShown(tester), isFalse);
      expect(desktopPanelOnScreen(), isNull);
      expect(desktopInspectorPanel.value, isNull);
      await shortcut();
      expect(showsQueue(tester), isTrue);
      expect(desktopPanelOnScreen(), DesktopInspectorPanel.upNext);
      expect(desktopInspectorPanel.value, isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('Mornye and a one pane window keep Up next on the stored '
        'choice', (tester) async {
      await pumpPage(tester, readMetadata: withLyrics, mornye: true);
      expect(find.byType(MornyePlayerQueue), findsNothing);
      await press(tester, upNextTip);
      expect(desktopInspectorPanel.value, DesktopInspectorPanel.upNext);
      expect(find.byType(MornyePlayerQueue), findsWidgets);
      await press(tester, upNextTip);
      expect(desktopInspectorPanel.value, isNull);
      await tester.pumpWidget(const SizedBox.shrink());

      await pumpPage(
        tester,
        readMetadata: withLyrics,
        window: const Size(615, 461),
      );
      expect(sideShown(tester), isFalse);
      await press(tester, upNextTip);
      expect(desktopInspectorPanel.value, DesktopInspectorPanel.upNext);
      expect(showsQueue(tester), isTrue);
      expect(playerOpacity(tester), 0);
      await press(tester, upNextTip);
      expect(desktopInspectorPanel.value, isNull);
      expect(sideShown(tester), isFalse);
      expect(playerOpacity(tester), 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  for (final mornye in [false, true]) {
    testWidgets('${mornye ? 'Mornye' : 'Material'} desktop shows a changed '
        'speed and opens Speed and pitch as a dialog', (tester) async {
      tester.view.physicalSize = const Size(1520, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentMediaItemProvider.overrideWithBuild(
              (ref, notifier) => Stream.value(_track),
            ),
            playbackStateProvider.overrideWith(
              (ref) => Stream.value(
                PlaybackState(processingState: AudioProcessingState.ready),
              ),
            ),
            playQueueProvider.overrideWith(
              (ref) => Stream.value(const [_track]),
            ),
            systemVolumeProvider.overrideWith((ref) => Stream.value(0.5)),
          ],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: DesktopNowPlaying(
                metadataControllerFactory: () => PlayerMetadataController(
                  readMetadata: (_) async => const {},
                  parseLyrics: (raw) async => LyricsParser.parse(raw ?? ''),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      await settle();
      const badge = ValueKey('playback-tempo-badge');
      expect(find.byKey(badge), findsNothing);
      final settings = ProviderScope.containerOf(
        tester.element(find.byType(DesktopNowPlaying)),
      ).read(settingsProvider.notifier);
      settings.setPlaybackSpeed(0.75);
      await settle();
      expect(find.byKey(badge).hitTestable(), findsOneWidget);
      expect(find.text('0.75x'), findsOneWidget);

      await tester.tap(find.byKey(badge));
      await settle();
      expect(find.byType(PlaybackTempoControls), findsOneWidget);
      expect(find.byType(AppSheetDialog), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle();
      expect(find.byType(PlaybackTempoControls), findsNothing);

      if (mornye) {
        await tester.tap(findAppIcon(CupertinoIcons.ellipsis).hitTestable());
        await settle();
        expect(find.text('Speed and pitch'), findsOneWidget);
        expect(find.text('0.75x'), findsNWidgets(2));
        await tester.tap(find.text('Speed and pitch'));
        await settle();
        expect(find.byType(PlaybackTempoControls), findsOneWidget);
        expect(find.byType(AppSheetDialog), findsOneWidget);
      } else {
        // The Material player has no More menu; its Speed button opens it.
        const button = ValueKey('desktop-now-playing-tempo');
        await tester.tap(find.byKey(button).hitTestable());
        await settle();
        expect(find.byType(PlaybackTempoControls), findsOneWidget);
        expect(find.byType(AppSheetDialog), findsOneWidget);
      }
      expect(
        find.byKey(const ValueKey('desktop-now-playing-tempo')),
        mornye ? findsNothing : findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
