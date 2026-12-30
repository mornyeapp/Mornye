import 'dart:ui' show SemanticsAction;

import 'package:audio_service/audio_service.dart';
import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart'
    show M3EButtonGroup;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_mixer_provider.dart';
import 'package:mornye/providers/song_parts_model_provider.dart';
import 'package:mornye/screens/now_playing_screen.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/services/song_parts_model.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/widgets/desktop/desktop_inspector.dart';
import 'package:mornye/widgets/desktop/desktop_now_playing.dart';
import 'package:mornye/widgets/desktop/desktop_shortcuts.dart';
import 'package:mornye/widgets/lyrics_options_button.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/player_volume_control.dart';
import 'package:mornye/widgets/song_mixer/mixer_faders.dart';
import 'package:mornye/widgets/song_mixer/mixer_painter.dart';
import 'package:mornye/widgets/song_mixer/mixer_pane.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/empty_lyrics_sidecar.dart';
import 'support/fixed_settings.dart';
import 'support/song_parts_fakes.dart';

const _song = MediaItem(
  id: 'song',
  title: 'Tidewater',
  artist: 'Example Artist',
  duration: Duration(minutes: 3),
  extras: {'source': '/music/song.flac'},
);

const _phone = Size(393, 852);
const _title = 'Vocals and instruments';

final _button = find.byType(LyricsOptionsButton);
final _mixer = find.byType(SongMixerFaders);
final _vocals = find.byKey(const ValueKey('song-mixer-vocals'));
final _music = find.byKey(const ValueKey('song-mixer-music'));
final _split = find.byKey(const ValueKey('song-mixer-split'));
final _done = find.byKey(const ValueKey('song-mixer-done'));

/// The mixer in the real players, opened from the menu beside the lyrics.
void main() {
  late SongPartsState state;
  late int asked;
  late FakeSongPartsStore store;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    state = SongPartsState.ready;
    asked = 0;
    store = FakeSongPartsStore();
    playbackTakesSongsApart.value = true;
  });

  tearDown(() {
    playbackTakesSongsApart.value = false;
    playbackSongLevels.value = SongLevels.whole;
    playbackSongLevelsArmed.value = false;
    playbackSongPartsModel.value = null;
    desktopInspectorPanel.value = null;
    desktopNowPlayingOpen.value = false;
  });

  Future<void> pass(WidgetTester tester, int ms) async {
    for (var t = 0; t < ms; t += 16) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> showPlayer(
    WidgetTester tester, {
    Size size = _phone,
    bool mornye = false,
    bool computer = false,
    bool lyrics = true,
    bool builtIn = true,
    bool fast = false,
    bool still = false,
    bool upright = false,
    double textScale = 1,
    TextDirection direction = TextDirection.ltr,
  }) async {
    debugDesktopPlatformOverride = computer;
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final meter = SongPartsMeter(() async {
      asked++;
      return SongPartsReading(state, vocals: 0.2, drums: 0.1, other: 0.2);
    }, stopwatch: clock.stopwatch());
    PlayerMetadataController metadata() => PlayerMetadataController(
      readMetadata: (_) async => {
        if (lyrics)
          'lyrics': [
            for (var i = 0; i < 9; i++) '[00:0$i.00]Line number $i',
          ].join('\n'),
      },
      parseLyrics: (raw) async => LyricsParser.parse(raw ?? ''),
      sidecar: const EmptyLyricsSidecar(),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          songPartsBuiltInProvider.overrideWithValue(builtIn),
          songPartsModelStoreProvider.overrideWithValue(store),
          songPartsBenchProvider.overrideWithValue(
            FakeSongPartsBench(fast: fast),
          ),
          songPartsMeterProvider.overrideWithValue(meter),
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream.value(_song),
          ),
          playQueueProvider.overrideWith((ref) => Stream.value([_song])),
          playbackStateProvider.overrideWith(
            (ref) => Stream.value(
              PlaybackState(processingState: AudioProcessingState.ready),
            ),
          ),
          systemVolumeProvider.overrideWith((ref) => Stream.value(0.5)),
          settingsProvider.overrideWith(
            () => FixedSettingsNotifier(AppSettings(songMixerUpright: upright)),
          ),
          playerCollectionTrackProvider.overrideWith(
            (ref, item) => Track(
              id: item.id,
              name: item.title,
              artistName: item.artist ?? '',
              albumName: '',
              duration: 180,
              source: 'local',
            ),
          ),
        ],
        child: MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: still,
            ),
            child: Directionality(
              textDirection: direction,
              child: computer ? DesktopShortcuts(child: child!) : child!,
            ),
          ),
          home: computer
              ? Scaffold(
                  body: DesktopNowPlaying(metadataControllerFactory: metadata),
                )
              : NowPlayingScreen(
                  initialPage: 1,
                  metadataControllerFactory: metadata,
                ),
        ),
      ),
    );
    await pass(tester, 200);
    if (computer) desktopInspectorPanel.value = DesktopInspectorPanel.lyrics;
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await pass(tester, 160);
    }
    await pass(tester, 400);
  }

  Future<void> openMixer(WidgetTester tester) async {
    await tester.tap(_button.hitTestable().last);
    await pass(tester, 700);
    if (_mixer.evaluate().isEmpty) {
      await tester.tap(find.text(_title).hitTestable());
    }
    await pass(tester, 1600);
  }

  /// Lets the timers of the player run out before the test ends.
  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(minutes: 2));
    debugDesktopPlatformOverride = null;
  }

  for (final (name, size, computer) in [
    ('phone', _phone, false),
    ('small phone', const Size(360, 640), false),
    ('phone on its side', const Size(852, 393), false),
    ('tablet', const Size(1210, 834), false),
    ('upright tablet', const Size(834, 1210), false),
    ('computer', const Size(1280, 800), true),
    ('small window', const Size(1067, 667), true),
    ('narrow window', const Size(480, 760), true),
  ]) {
    for (final mornye in [false, true]) {
      testWidgets('the mixer has its place on a $name'
          '${mornye ? ', Mornye style' : ''}', (tester) async {
        await showPlayer(
          tester,
          size: size,
          mornye: mornye,
          computer: computer,
        );
        expect(_button.hitTestable(), findsOneWidget);
        expect(_mixer, findsNothing);

        await openMixer(tester);
        final page = Offset.zero & size;
        for (final slider in [_vocals, _music]) {
          final rect = tester.getRect(slider);
          expect(page.contains(rect.topLeft), isTrue, reason: '$rect');
          expect(page.contains(rect.bottomRight), isTrue, reason: '$rect');
          expect(rect.width, greaterThan(2 * rect.height), reason: '$rect');
          expect(rect.height, greaterThan(48));
        }
        expect(
          tester.getRect(_vocals).bottom,
          lessThan(tester.getRect(_music).top + 1),
        );
        expect(playbackSongLevelsArmed.value, isTrue);

        await tester.tap(_done.hitTestable());
        await pass(tester, 1400);
        expect(_mixer, findsNothing);
        expect(playbackSongLevelsArmed.value, isFalse);
        expect(tester.takeException(), isNull);
        await leave(tester);
      });
    }
  }

  for (final size in [_phone, const Size(852, 393), const Size(1210, 834)]) {
    testWidgets('upright sliders have their place on $size', (tester) async {
      await showPlayer(tester, size: size, upright: true);
      await openMixer(tester);
      final vocals = tester.getRect(_vocals);
      expect(vocals.height, greaterThan(100));
      expect(vocals.right, lessThan(tester.getRect(_music).left + 1));
      expect(tester.takeException(), isNull);
      await leave(tester);
    });
  }

  testWidgets('one button holds the mixer and the lyrics options', (
    tester,
  ) async {
    await showPlayer(tester);
    expect(find.byKey(const ValueKey('lyrics-options')), findsOneWidget);
    await tester.tap(_button);
    await pass(tester, 700);
    expect(find.text(_title), findsOneWidget);
    expect(find.text('Whole song'), findsOneWidget);
    expect(find.text('Lyrics timing'), findsOneWidget);
    await tester.tap(find.text(_title));
    await pass(tester, 1600);
    expect(_mixer, findsOneWidget);

    // Lit, it closes what it opened.
    await tester.tap(_button);
    await pass(tester, 1400);
    expect(_mixer, findsNothing);
    await leave(tester);
  });

  testWidgets('without lyrics the button opens the mixer itself', (
    tester,
  ) async {
    await showPlayer(tester, lyrics: false);
    await tester.tap(_button);
    await pass(tester, 1600);
    expect(find.text(_title), findsNothing);
    expect(_vocals, findsOneWidget);
    await leave(tester);
  });

  testWidgets('a device that cannot keeps its lyrics menu', (tester) async {
    await showPlayer(tester, builtIn: false);
    expect(
      find.byKey(const ValueKey('lyrics-language-options')),
      findsOneWidget,
    );
    await tester.tap(_button);
    await pass(tester, 700);
    expect(find.text(_title), findsNothing);
    expect(asked, 0);
    await leave(tester);
  });

  for (final (name, upright, direction) in [
    ('lying', false, TextDirection.ltr),
    ('lying, read from the right', false, TextDirection.rtl),
    ('upright', true, TextDirection.ltr),
  ]) {
    testWidgets('the sliders follow the finger and their marks mute, $name', (
      tester,
    ) async {
      await showPlayer(tester, upright: upright, direction: direction);
      await openMixer(tester);
      final rect = tester.getRect(_vocals).deflate(4);

      /// [along] pixels from the quiet end, or as far as the [level] is.
      Offset at({double? level, double? along}) {
        final from = along ?? (upright ? rect.height : rect.width) * level!;
        if (upright) return Offset(rect.center.dx, rect.bottom - from);
        return Offset(
          direction == TextDirection.ltr ? rect.left + from : rect.right - from,
          rect.center.dy,
        );
      }

      double drawn() {
        final paint = tester.widget<CustomPaint>(
          find.byWidgetPredicate(
            (widget) => widget is CustomPaint && widget.painter is MixerPainter,
          ),
        );
        final scene = (paint.painter! as MixerPainter).scene;
        return scene.of(SongPart.vocals).level.value;
      }

      // The slider comes to the finger, and its ends catch it.
      final finger = await tester.startGesture(at(level: 0.5));
      expect(playbackSongLevels.value.vocals, closeTo(0.5, 0.02));
      await pass(tester, 400);
      // Then it stays under the finger, however fast that goes.
      for (final level in [0.62, 0.8, 0.45]) {
        await finger.moveTo(at(level: level));
        await tester.pump(const Duration(milliseconds: 16));
        expect(drawn(), closeTo(level, 0.012));
      }
      await finger.moveTo(at(along: 3));
      expect(playbackSongLevels.value, SongLevels.musicOnly);
      await finger.moveTo(at(level: 0.6));
      await finger.up();
      await pass(tester, 600);
      expect(playbackSongLevels.value.vocals, closeTo(0.6, 0.02));
      expect(playbackSongLevels.value.music, 1);

      await tester.tapAt(at(along: 32));
      await pass(tester, 600);
      expect(playbackSongLevels.value.vocals, 0);
      // The mark now waits over the handle, and brings the level back.
      await tester.tapAt(at(along: 34));
      await pass(tester, 600);
      expect(playbackSongLevels.value.vocals, closeTo(0.6, 0.02));

      // Closed, the button still says so, and it does not fade away.
      await tester.tap(_done);
      await pass(tester, 7000);
      expect(_button.hitTestable(), findsOneWidget);
      await tester.tap(_button);
      await pass(tester, 700);
      expect(find.text('Vocals 60%'), findsOneWidget);
      await leave(tester);
    });
  }

  testWidgets('the choices set both parts', (tester) async {
    await showPlayer(tester);
    await openMixer(tester);
    for (final (label, levels) in [
      ('Music only', SongLevels.musicOnly),
      ('Vocals only', SongLevels.vocalsOnly),
      ('Whole song', SongLevels.whole),
    ]) {
      await tester.tap(find.text(label).hitTestable());
      await pass(tester, 400);
      expect(playbackSongLevels.value, levels, reason: label);
    }
    await leave(tester);
  });

  for (final mornye in [false, true]) {
    testWidgets('only moving mixer parts rebuild, Cupertino $mornye', (
      tester,
    ) async {
      await showPlayer(tester, mornye: mornye, lyrics: false);
      await tester.tap(_button);
      await pass(tester, 120);
      expect(_mixer, findsOneWidget);
      final previous = debugOnRebuildDirtyWidget;
      var faders = 0;
      var presets = 0;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        previous?.call(element, builtOnce);
        final widget = element.widget;
        if (widget is SongMixerFaders) faders++;
        if ((widget is M3EButtonGroup || widget is MornyeSegmentedControl) &&
            element.findAncestorWidgetOfExactType<SongMixerPane>() != null) {
          presets++;
        }
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
      final opening = (faders, presets);
      await pass(tester, 1400);
      final rect = tester.getRect(_vocals).deflate(4);
      final finger = await tester.startGesture(rect.center);
      await pass(tester, 450);
      faders = presets = 0;
      for (var frame = 1; frame <= 20; frame++) {
        await finger.moveTo(rect.center + Offset(frame * 4, 0));
        await tester.pump(const Duration(microseconds: 8333));
      }
      await finger.up();
      expect(playbackSongLevels.value.vocals, greaterThan(.7));
      expect([opening, (faders, presets)], [(0, 0), (0, 0)]);
      await leave(tester);
    });

    testWidgets('with the model every part has a slider'
        '${mornye ? ', Mornye style' : ''}', (tester) async {
      store.path = '/model';
      await showPlayer(tester, mornye: mornye, fast: true);
      await openMixer(tester);
      expect(_music, findsNothing);
      final sliders = [
        for (final name in ['vocals', 'drums', 'bass', 'other'])
          tester.getRect(find.byKey(ValueKey('song-mixer-$name'))),
      ];
      for (var i = 0; i < 3; i++) {
        expect(sliders[i].bottom, lessThan(sliders[i + 1].top + 1));
        expect(sliders[i].height, closeTo(sliders[i + 1].height, 0.01));
      }
      await tester.tapAt(sliders[1].center);
      await pass(tester, 600);
      final drums = playbackSongLevels.value.drums;
      expect(drums, closeTo(0.5, 0.02));
      expect(playbackSongLevels.value, SongLevels(drums: drums));

      // One slider for the music again, at the level of its parts.
      await tester.tap(_split);
      await pass(tester, 900);
      expect(_music, findsOneWidget);
      expect(find.byKey(const ValueKey('song-mixer-drums')), findsNothing);
      expect(playbackSongLevels.value.music, closeTo((2 + drums) / 3, 0.001));
      await tester.tapAt(tester.getCenter(_music));
      await pass(tester, 600);
      expect(playbackSongLevels.value.isJoined, isTrue);
      expect(playbackSongLevels.value.bass, closeTo(0.5, 0.02));

      await tester.tap(_split);
      await pass(tester, 900);
      expect(_music, findsNothing);
      expect(tester.takeException(), isNull);
      await leave(tester);
    });
  }

  testWidgets('the system can do two parts, the model is offered for more', (
    tester,
  ) async {
    await showPlayer(tester, fast: true);
    await openMixer(tester);
    expect(_music, findsOneWidget);
    await tester.tap(_split);
    await pass(tester, 900);
    expect(find.text('Split the music too'), findsOneWidget);

    await tester.tap(find.text('Download'));
    await pass(tester, 400);
    expect(find.textContaining('Keep listening'), findsOneWidget);
    store.arriving!.complete();
    await pass(tester, 1400);
    expect(find.text('Split the music too'), findsNothing);
    expect(find.byKey(const ValueKey('song-mixer-bass')), findsOneWidget);
    await leave(tester);
  });

  testWidgets('without the system the model comes before the mixer', (
    tester,
  ) async {
    await showPlayer(tester, builtIn: false, fast: true);
    Future<void> ask() async {
      await tester.tap(_button);
      await pass(tester, 700);
      await tester.tap(find.text(_title).hitTestable());
      await pass(tester, 900);
      expect(find.text('Mix the song yourself'), findsOneWidget);
      expect(_mixer, findsNothing);
    }

    // Not wanted: nothing opens.
    await ask();
    await tester.tapAt(const Offset(200, 40));
    await pass(tester, 900);
    expect(find.text('Mix the song yourself'), findsNothing);
    expect(_mixer, findsNothing);

    // Hidden, the download goes on, and the mixer opens after it.
    await ask();
    await tester.tap(find.text('Download'));
    await pass(tester, 400);
    await tester.tap(find.text('Hide'));
    await pass(tester, 900);
    expect(find.text('Mix the song yourself'), findsNothing);
    expect(_mixer, findsNothing);
    store.progress!(songPartsModelFile.size ~/ 4);
    await pass(tester, 400);
    expect(find.byTooltip('Downloading, 25%'), findsOneWidget);
    store.arriving!.complete();
    await pass(tester, 1800);
    expect(find.byKey(const ValueKey('song-mixer-drums')), findsOneWidget);
    await leave(tester);
  });

  testWidgets('keys and screen readers set the sliders', (tester) async {
    final semantics = tester.ensureSemantics();
    await showPlayer(tester, size: const Size(1280, 800), computer: true);
    await openMixer(tester);
    Focus.of(
      tester.element(
        find.descendant(of: _vocals, matching: find.byType(MouseRegion)),
      ),
    ).requestFocus();
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    }
    expect(playbackSongLevels.value.vocals, closeTo(0.8, 0.001));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(playbackSongLevels.value.vocals, closeTo(0.75, 0.001));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(playbackSongLevels.value.vocals, closeTo(0.8, 0.001));
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    expect(playbackSongLevels.value.vocals, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(playbackSongLevels.value.vocals, closeTo(0.8, 0.001));
    await tester.pump();

    final slider = find.semantics.byLabel('Music');
    expect(
      slider,
      isSemantics(
        isSlider: true,
        value: '100%',
        hasIncreaseAction: true,
        hasDecreaseAction: true,
      ),
    );
    tester.semantics.performAction(slider, SemanticsAction.decrease);
    expect(playbackSongLevels.value.music, closeTo(0.9, 0.001));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await pass(tester, 1400);
    expect(_mixer, findsNothing);
    semantics.dispose();
    await leave(tester);
  });

  testWidgets('Escape closes the mixer before the player', (tester) async {
    await showPlayer(tester, size: const Size(1280, 800), computer: true);
    desktopNowPlayingOpen.value = true;
    await openMixer(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await pass(tester, 1400);
    expect(_mixer, findsNothing);
    expect(desktopNowPlayingOpen.value, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(desktopNowPlayingOpen.value, isFalse);
    await leave(tester);
  });

  testWidgets('the song comes together while the app is hidden', (
    tester,
  ) async {
    await showPlayer(tester);
    await openMixer(tester);
    void app(List<AppLifecycleState> states) =>
        states.forEach(tester.binding.handleAppLifecycleStateChanged);

    app([AppLifecycleState.inactive, AppLifecycleState.hidden]);
    expect(playbackSongLevelsArmed.value, isFalse);
    final before = asked;
    await tester.pump(const Duration(seconds: 1));
    expect(asked, before);

    app([AppLifecycleState.inactive, AppLifecycleState.resumed]);
    await pass(tester, 300);
    expect(playbackSongLevelsArmed.value, isTrue);
    expect(asked, greaterThan(before));
    expect(_vocals, findsOneWidget);
    await leave(tester);
  });

  testWidgets('covering the mixer rests its meter without losing the mix', (
    tester,
  ) async {
    await showPlayer(tester);
    await openMixer(tester);
    await tester.tapAt(tester.getCenter(_vocals));
    await pass(tester, 100);
    final vocals = playbackSongLevels.value.vocals;
    expect(vocals, lessThan(1));
    final navigator = Navigator.of(tester.element(_mixer));
    final page = navigator.push<void>(
      MaterialPageRoute(builder: (_) => const SizedBox.expand()),
    );
    await pass(tester, 900);
    final before = asked;
    await pass(tester, 300);
    expect(asked, before);
    expect(playbackSongLevelsArmed.value, isFalse);
    expect(playbackSongLevels.value.vocals, vocals);
    navigator.pop();
    await pass(tester, 900);
    await page;
    expect(asked, greaterThan(before));
    expect(playbackSongLevelsArmed.value, isTrue);
    expect(playbackSongLevels.value.vocals, vocals);
    await leave(tester);
  });

  testWidgets('a song that cannot be taken apart says so', (tester) async {
    state = SongPartsState.unavailable;
    await showPlayer(tester);
    await openMixer(tester);
    expect(_mixer, findsOneWidget);
    expect(_vocals, findsNothing);
    expect(
      find.bySemanticsLabel("This song can't be taken apart"),
      findsOneWidget,
    );
    await leave(tester);
  });

  testWidgets('it opens at once without animations', (tester) async {
    await showPlayer(tester, still: true);
    await tester.tap(_button);
    await pass(tester, 100);
    await tester.tap(find.text(_title).hitTestable());
    await pass(tester, 200);
    expect(_vocals, findsOneWidget);
    await leave(tester);
  });

  testWidgets('large text and a language read from the right fit', (
    tester,
  ) async {
    for (final (mornye, upright) in [
      (false, false),
      (true, false),
      (false, true),
      (true, true),
    ]) {
      await showPlayer(
        tester,
        mornye: mornye,
        upright: upright,
        textScale: 1.8,
        direction: TextDirection.rtl,
      );
      await openMixer(tester);
      expect(
        tester.getCenter(_vocals).dx,
        upright
            ? greaterThan(tester.getCenter(_music).dx)
            : tester.getCenter(_music).dx,
      );
      expect(tester.takeException(), isNull);
      await leave(tester);
    }
  });

  testWidgets('a slim panel shows the choices whole', (tester) async {
    debugDesktopPlatformOverride = true;
    final theme = MornyeTheme.build(Brightness.dark);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          songPartsModelStoreProvider.overrideWithValue(
            FakeSongPartsStore(path: '/model'),
          ),
          songPartsBenchProvider.overrideWithValue(FakeSongPartsBench()),
        ],
        child: MaterialApp(
          theme: theme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 210,
                height: 320,
                child: SongMixerPane(open: 1, colorScheme: theme.colorScheme),
              ),
            ),
          ),
        ),
      ),
    );
    await pass(tester, 200);
    final choices = [
      for (final text in ['Whole song', 'Music only', 'Vocals only'])
        tester.getRect(find.text(text)),
    ];
    expect(choices[0].right, lessThan(choices[1].left - 6));
    expect(choices[1].right, lessThan(choices[2].left - 6));
    // Splitting has a row of its own, in words.
    expect(tester.getSize(_split).width, 210);
    expect(find.text('One slider for the music'), findsOneWidget);
    // The button beside the lyrics closes it there.
    expect(_done, findsNothing);
    await leave(tester);
  });

  testWidgets('another output takes the mixer away', (tester) async {
    await showPlayer(tester);
    await openMixer(tester);
    playbackTakesSongsApart.value = false;
    await pass(tester, 1600);
    expect(_mixer, findsNothing);
    expect(playbackSongLevelsArmed.value, isFalse);
    expect(
      find.byKey(const ValueKey('lyrics-language-options')),
      findsOneWidget,
    );
    await leave(tester);
  });
}
