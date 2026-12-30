import 'dart:async';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/player_lyrics.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _text = 'AAAA BBBB';
const _lyrics = ParsedLyrics(
  synced: true,
  wordSynced: true,
  plainText: '',
  lines: [
    LyricLine(
      time: Duration.zero,
      end: Duration(seconds: 20),
      text: _text,
      words: [
        LyricWord(
          time: Duration.zero,
          end: Duration(seconds: 10),
          text: 'AAAA ',
        ),
        LyricWord(
          time: Duration(seconds: 10),
          end: Duration(seconds: 20),
          text: 'BBBB',
        ),
      ],
    ),
  ],
);

Finder get _paint => find.descendant(
  of: find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.label == _text,
  ),
  matching: find.byType(CustomPaint),
);

List<List<Rect>> _segmentBoxes(WidgetTester tester) {
  // Inspect the existing painter payload without adding production test hooks.
  // ignore: avoid_dynamic_calls
  return (tester.widget<CustomPaint>(_paint).painter as dynamic).segmentBoxes
      as List<List<Rect>>;
}

Future<List<int>> _pixels(WidgetTester tester) async {
  final painter = tester.widget<CustomPaint>(_paint).painter!;
  final size = tester.getSize(_paint);
  return (await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    painter.paint(Canvas(recorder), size);
    final picture = recorder.endRecording();
    final image = await picture.toImage(size.width.ceil(), size.height.ceil());
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final result = bytes.buffer.asUint8List().toList();
    image.dispose();
    picture.dispose();
    return result;
  }))!;
}

void main() {
  testWidgets('a hidden translation stops extending a completed word sweep', (
    tester,
  ) async {
    const lyrics = ParsedLyrics(
      synced: true,
      wordSynced: true,
      plainText: _text,
      lines: [
        LyricLine(
          time: Duration.zero,
          end: Duration(seconds: 10),
          text: _text,
          words: [
            LyricWord(
              time: Duration.zero,
              end: Duration(seconds: 1),
              text: _text,
            ),
          ],
          translation: 'Translated',
          translationWords: [
            LyricWord(
              time: Duration.zero,
              end: Duration(seconds: 10),
              text: 'Translated',
            ),
          ],
        ),
      ],
    );
    final show = ValueNotifier(false);
    final preview = ValueNotifier<Duration?>(null);
    addTearDown(show.dispose);
    addTearDown(preview.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackStateProvider.overrideWith(
            (ref) => Stream.value(
              PlaybackState(
                playing: true,
                processingState: AudioProcessingState.ready,
                updatePosition: const Duration(seconds: 2),
              ),
            ),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: show,
              builder: (context, visible, _) => SyncedLyricsView(
                lyrics: lyrics,
                seekPreview: preview,
                colorScheme: Theme.of(context).colorScheme,
                isActive: true,
                showPronunciation: false,
                showTranslation: visible,
              ),
            ),
          ),
        ),
      ),
    );
    for (final visible in [false, true, false]) {
      show.value = visible;
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      final painter = tester.widget<CustomPaint>(_paint).painter!;
      var ticks = 0;
      void count() => ticks++;
      painter.addListener(count);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      painter.removeListener(count);
      expect(ticks, visible ? greaterThan(0) : 0);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final mornye in [false, true]) {
    for (final reduction in ['none', 'disable', 'reduce']) {
      for (final milliseconds in [200, 650]) {
        testWidgets('short final word completes its lift clock '
            '(Mornye: $mornye, reduced: $reduction, ms: $milliseconds)', (
          tester,
        ) async {
          final playback = StreamController<PlaybackState>.broadcast();
          final preview = ValueNotifier<Duration?>(null);
          addTearDown(playback.close);
          addTearDown(preview.dispose);
          final theme = mornye
              ? MornyeTheme.build(Brightness.dark)
              : ThemeData.dark();
          final position = Duration(milliseconds: milliseconds);
          SharedPreferences.setMockInitialValues({});
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                playbackStateProvider.overrideWith((ref) => playback.stream),
              ],
              child: MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    disableAnimations: reduction == 'disable',
                    reduceMotion: reduction == 'reduce',
                  ),
                  child: child!,
                ),
                home: Scaffold(
                  body: WordTimedLyricLine(
                    line: const LyricLine(
                      time: Duration.zero,
                      end: Duration(milliseconds: 100),
                      text: _text,
                      words: [
                        LyricWord(
                          time: Duration.zero,
                          end: Duration(milliseconds: 100),
                          text: _text,
                        ),
                      ],
                    ),
                    initialPosition: position,
                    seekPreview: preview,
                    style: theme.textTheme.titleLarge!,
                  ),
                ),
              ),
            ),
          );
          playback.add(
            PlaybackState(
              playing: true,
              processingState: AudioProcessingState.ready,
              updatePosition: position,
            ),
          );
          await tester.pump();
          final painter = tester.widget<CustomPaint>(_paint).painter!;
          var paints = 0;
          void onPaint() => paints++;
          painter.addListener(onPaint);
          await tester.pump(const Duration(milliseconds: 16));
          expect(paints > 0, reduction == 'none' && milliseconds == 200);
          painter.removeListener(onPaint);
          if (paints > 0) {
            // Turning the effect off during the tail must retire its clock
            // even in a compact player that stays mounted across the change.
            final container = ProviderScope.containerOf(
              tester.element(find.byType(WordTimedLyricLine)),
              listen: false,
            );
            container.read(settingsProvider.notifier)
              ..setAnimationChoice(AnimationChoice.custom)
              ..setAnimationsIn(MotionArea.lyrics, false);
            await tester.pump();
            final after = tester.widget<CustomPaint>(_paint).painter!;
            paints = 0;
            after.addListener(onPaint);
            await tester.pump(const Duration(milliseconds: 16));
            after.removeListener(onPaint);
            expect(paints, 0);
          }
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }
    }
  }

  testWidgets('a cached word sweep rests outside the lyric viewport', (
    tester,
  ) async {
    final playback = StreamController<PlaybackState>.broadcast();
    final preview = ValueNotifier<Duration?>(null);
    addTearDown(playback.close);
    addTearDown(preview.dispose);
    final theme = ThemeData.dark();
    final lyrics = ParsedLyrics(
      synced: true,
      wordSynced: true,
      plainText: '',
      lines: [
        ..._lyrics.lines,
        for (var i = 0; i < 30; i++)
          LyricLine(
            time: Duration(seconds: 20 + i),
            text: 'Line $i',
          ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackStateProvider.overrideWith((ref) => playback.stream),
        ],
        child: MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 412,
                height: 260,
                child: SyncedLyricsView(
                  lyrics: lyrics,
                  seekPreview: preview,
                  colorScheme: theme.colorScheme,
                  isActive: true,
                  showPronunciation: false,
                  showTranslation: false,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Future<PlaybackState> play(int seconds) async {
      final state = PlaybackState(
        playing: true,
        processingState: AudioProcessingState.ready,
        updatePosition: Duration(seconds: seconds),
      );
      playback.add(state);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      return state;
    }

    await tester.pumpAndSettle();
    await play(2);
    final view = tester.getRect(find.byType(SyncedLyricsView));
    final box = tester.renderObject<RenderBox>(_paint);
    final painter = tester.widget<CustomPaint>(_paint).painter!;
    final early = await _pixels(tester);
    var ticks = 0;
    void count() => ticks++;
    painter.addListener(count);
    final finger = await tester.startGesture(view.center);
    await finger.moveBy(const Offset(0, -24));
    await tester.pump(const Duration(milliseconds: 16));
    expect(ticks, greaterThan(0));
    final out =
        box.localToGlobal(Offset(0, box.size.height)).dy - view.top + 32;
    await finger.moveBy(Offset(0, -out));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(box.attached, isTrue);
    expect(
      box.localToGlobal(Offset(0, box.size.height)).dy,
      lessThan(view.top),
    );
    ticks = 0;
    final report = await play(6);
    await tester.pump(const Duration(milliseconds: 350));
    expect(ticks, 0);

    await finger.moveBy(Offset(0, out));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.renderObject<RenderBox>(_paint), same(box));
    // A report can be several hundred milliseconds old by the time the
    // user comes back. The painter must not rewind to the last update.
    // ignore: avoid_dynamic_calls
    Duration position() => (painter as dynamic).currentPosition() as Duration;
    expect(position(), greaterThanOrEqualTo(report.position));
    expect(await _pixels(tester), isNot(orderedEquals(early)));
    // The viewport check runs after layout. The next frame enables the
    // ticker, which first advances on the following vsync.
    await tester.pump(const Duration(milliseconds: 16));
    expect(ticks, greaterThan(0));
    painter.removeListener(count);
    await finger.up();
    preview.value = const Duration(seconds: 9);
    await tester.pump();
    expect(position(), preview.value);
    preview.value = null;
    await tester.pump();
    expect(position(), greaterThanOrEqualTo(report.position));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final mornye in [false, true]) {
    testWidgets(
      'playing lyrics retain their painter and refresh stopped highlights ($mornye)',
      (tester) async {
        final playback = StreamController<PlaybackState>.broadcast();
        final preview = ValueNotifier<Duration?>(null);
        addTearDown(playback.close);
        addTearDown(preview.dispose);
        final theme = mornye
            ? MornyeTheme.build(Brightness.dark)
            : ThemeData.dark();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              playbackStateProvider.overrideWith((ref) => playback.stream),
            ],
            child: MaterialApp(
              theme: theme,
              home: Scaffold(
                body: SyncedLyricsView(
                  lyrics: _lyrics,
                  seekPreview: preview,
                  colorScheme: theme.colorScheme,
                  isActive: true,
                  showPronunciation: false,
                  showTranslation: false,
                ),
              ),
            ),
          ),
        );
        Future<void> report(
          int seconds, {
          bool playing = false,
          AudioProcessingState state = AudioProcessingState.ready,
        }) async {
          playback.add(
            PlaybackState(
              playing: playing,
              processingState: state,
              updatePosition: Duration(seconds: seconds),
            ),
          );
          await tester.pump();
          await tester.pump();
        }

        await report(2);
        await tester.pumpAndSettle();
        await report(2, playing: true);
        await tester.pump(const Duration(milliseconds: 500));
        final retained = tester.widget<CustomPaint>(_paint).painter!;
        final retainedBoxes = _segmentBoxes(tester);
        final early = await _pixels(tester);
        var repaintNotifications = 0;
        void repaint() => repaintNotifications++;
        retained.addListener(repaint);
        await report(6, playing: true);
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.widget<CustomPaint>(_paint).painter, same(retained));
        expect(repaintNotifications, greaterThan(0));
        expect(await _pixels(tester), isNot(orderedEquals(early)));
        retained.removeListener(repaint);

        await report(8);
        await tester.pumpAndSettle();
        expect(_segmentBoxes(tester), same(retainedBoxes));
        final paused = await _pixels(tester);
        await tester.pump(const Duration(seconds: 1));
        expect(await _pixels(tester), orderedEquals(paused));
        await report(3);
        await tester.pumpAndSettle();
        expect(await _pixels(tester), isNot(orderedEquals(paused)));

        await report(4, playing: true, state: AudioProcessingState.buffering);
        await tester.pumpAndSettle();
        if (mornye) {
          expect(_paint, findsNothing);
        } else {
          final buffered = await _pixels(tester);
          await tester.pump(const Duration(seconds: 1));
          expect(await _pixels(tester), orderedEquals(buffered));
          await report(7, playing: true, state: AudioProcessingState.buffering);
          await tester.pumpAndSettle();
          expect(await _pixels(tester), isNot(orderedEquals(buffered)));
        }

        preview.value = const Duration(seconds: 2);
        await tester.pumpAndSettle();
        final sought = await _pixels(tester);
        final soughtBoxes = _segmentBoxes(tester);
        preview.value = const Duration(seconds: 8);
        await tester.pumpAndSettle();
        expect(_segmentBoxes(tester), same(soughtBoxes));
        expect(await _pixels(tester), isNot(orderedEquals(sought)));
        preview.value = const Duration(seconds: 2);
        await tester.pumpAndSettle();
        expect(await _pixels(tester), orderedEquals(sought));
        await report(12, playing: true, state: AudioProcessingState.buffering);
        await tester.pumpAndSettle();
        expect(await _pixels(tester), orderedEquals(sought));
        preview.value = null;
        await report(2);
        await tester.pumpAndSettle();
        expect(await _pixels(tester), orderedEquals(sought));

        // The last lead remains visible during an outro, but its completed
        // highlight must stop scheduling frames after the glow has faded.
        await report(22, playing: true);
        await tester.pumpAndSettle();
        final completedPainter = tester.widget<CustomPaint>(_paint).painter!;
        var completedRepaints = 0;
        void completedRepaint() => completedRepaints++;
        completedPainter.addListener(completedRepaint);
        await tester.pump(const Duration(milliseconds: 500));
        expect(completedRepaints, 0);
        await report(25, playing: true);
        await tester.pump(const Duration(milliseconds: 16));
        expect(completedRepaints, 0);
        expect(
          tester.widget<CustomPaint>(_paint).painter,
          same(completedPainter),
        );
        await report(4, playing: true);
        await tester.pump(const Duration(milliseconds: 16));
        expect(completedRepaints, greaterThan(0));
        completedPainter.removeListener(completedRepaint);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('word sweep follows the AutoMix playback rate ($mornye)', (
      tester,
    ) async {
      final playback = StreamController<PlaybackState>.broadcast();
      final preview = ValueNotifier<Duration?>(null);
      addTearDown(playback.close);
      addTearDown(preview.dispose);
      final theme = mornye
          ? MornyeTheme.build(Brightness.dark)
          : ThemeData.dark();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playbackStateProvider.overrideWith((ref) => playback.stream),
          ],
          child: MaterialApp(
            theme: theme,
            home: Scaffold(
              body: WordTimedLyricLine(
                line: _lyrics.lines.single,
                initialPosition: const Duration(seconds: 2),
                seekPreview: preview,
                style: theme.textTheme.titleLarge!,
              ),
            ),
          ),
        ),
      );
      addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
      Duration position() {
        final painter = tester.widget<CustomPaint>(_paint).painter!;
        // Inspect the clock already supplied to the painter.
        // ignore: avoid_dynamic_calls
        return (painter as dynamic).currentPosition() as Duration;
      }

      // AutoMix changes rate while playing. No further report arrives between
      // these samples, so the word sweep must extrapolate at that rate itself.
      for (final speed in [2.0, 0.5]) {
        playback.add(
          PlaybackState(
            playing: true,
            processingState: AudioProcessingState.ready,
            updatePosition: const Duration(seconds: 2),
            speed: speed,
          ),
        );
        await tester.pump();
        final before = position();
        final elapsed = Stopwatch()..start();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 160)),
        );
        final advanced = (position() - before).inMicroseconds;
        elapsed.stop();
        expect(advanced, closeTo(elapsed.elapsedMicroseconds * speed, 40000));
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a playing word sweep is drawn a display delay ahead '
        '($mornye)', (tester) async {
      tester.view.display.refreshRate = 60;
      addTearDown(tester.view.display.reset);
      final playback = StreamController<PlaybackState>.broadcast();
      final preview = ValueNotifier<Duration?>(null);
      addTearDown(playback.close);
      addTearDown(preview.dispose);
      final theme = mornye
          ? MornyeTheme.build(Brightness.dark)
          : ThemeData.dark();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playbackStateProvider.overrideWith((ref) => playback.stream),
          ],
          child: MaterialApp(
            theme: theme,
            home: Scaffold(
              body: WordTimedLyricLine(
                line: _lyrics.lines.single,
                initialPosition: const Duration(seconds: 2),
                seekPreview: preview,
                style: theme.textTheme.titleLarge!,
              ),
            ),
          ),
        ),
      );
      addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
      int position() {
        final painter = tester.widget<CustomPaint>(_paint).painter!;
        // Inspect the clock already supplied to the painter.
        // ignore: avoid_dynamic_calls
        return ((painter as dynamic).currentPosition() as Duration)
            .inMicroseconds;
      }

      Future<void> report({required bool playing, double speed = 1}) async {
        playback.add(
          PlaybackState(
            playing: playing,
            processingState: AudioProcessingState.ready,
            updatePosition: const Duration(seconds: 2),
            speed: speed,
          ),
        );
        await tester.pump();
        await tester.pump();
      }

      await report(playing: false);
      expect(position(), 2000000, reason: 'A paused sweep is exact');
      // Two 60 Hz frames, in track time. The few milliseconds above are the
      // real time this test takes to read the clock.
      await report(playing: true);
      expect(position() - 2000000, inInclusiveRange(33333, 60000));
      await report(playing: true, speed: 2);
      expect(position() - 2000000, inInclusiveRange(66666, 120000));
      // Scrubbing previews the exact position under the finger.
      preview.value = const Duration(seconds: 7);
      await tester.pump();
      expect(position(), 7000000);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('a late position report slows the word sweep, never steps it '
      'back', (tester) async {
    final playback = StreamController<PlaybackState>.broadcast();
    final preview = ValueNotifier<Duration?>(null);
    addTearDown(playback.close);
    addTearDown(preview.dispose);
    final theme = ThemeData.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackStateProvider.overrideWith((ref) => playback.stream),
        ],
        child: MaterialApp(
          theme: theme,
          home: Scaffold(
            body: WordTimedLyricLine(
              line: _lyrics.lines.single,
              initialPosition: const Duration(seconds: 2),
              seekPreview: preview,
              style: theme.textTheme.titleLarge!,
            ),
          ),
        ),
      ),
    );
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    int position() {
      final painter = tester.widget<CustomPaint>(_paint).painter!;
      // Inspect the clock already supplied to the painter.
      // ignore: avoid_dynamic_calls
      return ((painter as dynamic).currentPosition() as Duration)
          .inMicroseconds;
    }

    Future<void> report(int milliseconds) async {
      playback.add(
        PlaybackState(
          playing: true,
          processingState: AudioProcessingState.ready,
          updatePosition: Duration(milliseconds: milliseconds),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    await report(2000);
    final before = position();
    // The engine says 0.1 s less than the sweep's own clock.
    await report(1900);
    final after = position();
    expect(after, greaterThanOrEqualTo(before));
    expect(after - before, lessThan(20000));

    // It runs 5% slow instead, which closes the gap in two seconds.
    final clock = Stopwatch()..start();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    final moved = position() - after;
    final elapsed = clock.elapsedMicroseconds;
    expect(
      moved,
      inInclusiveRange(elapsed * 0.95 - 5000, elapsed * 0.95 + 5000),
    );

    // A seek back is applied at once.
    await report(500);
    expect(position(), lessThan(600000));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('rapid Material phrases draw only one copy of each line', (
    tester,
  ) async {
    final playback = StreamController<PlaybackState>.broadcast();
    final preview = ValueNotifier<Duration?>(null);
    addTearDown(playback.close);
    addTearDown(preview.dispose);
    final theme = ThemeData.dark();
    final lyrics = ParsedLyrics(
      synced: true,
      wordSynced: true,
      plainText: '',
      lines: List.generate(5, (index) {
        final start = Duration(milliseconds: index * 300);
        final end = start + const Duration(milliseconds: 300);
        final text = 'Phrase $index';
        return LyricLine(
          time: start,
          end: end,
          text: text,
          words: [LyricWord(time: start, end: end, text: text)],
        );
      }),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackStateProvider.overrideWith((ref) => playback.stream),
        ],
        child: MaterialApp(
          theme: theme,
          home: Scaffold(
            body: SyncedLyricsView(
              lyrics: lyrics,
              seekPreview: preview,
              colorScheme: theme.colorScheme,
              isActive: true,
              showPronunciation: false,
              showTranslation: false,
            ),
          ),
        ),
      ),
    );
    Future<void> report(int millis) async {
      playback.add(
        PlaybackState(
          processingState: AudioProcessingState.ready,
          updatePosition: Duration(milliseconds: millis),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
    }

    Finder timed(int i) => find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == 'Phrase $i',
    );
    await report(75);
    await tester.pumpAndSettle();
    expect(timed(0), findsOneWidget);
    await report(375);
    expect(timed(1), findsOneWidget);
    expect(timed(0), findsNothing);
    expect(find.text('Phrase 1'), findsNothing);
    expect(find.text('Phrase 0'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a low tier draws the word sweep on the shared clock', (
    tester,
  ) async {
    tester.view.display.refreshRate = 120;
    addTearDown(tester.view.display.reset);
    addTearDown(DecorativePhase.debugResetClock);
    final playback = StreamController<PlaybackState>.broadcast();
    final preview = ValueNotifier<Duration?>(null);
    final tier = ValueNotifier(MaterialMotionTier.low);
    addTearDown(playback.close);
    addTearDown(preview.dispose);
    addTearDown(tier.dispose);
    final theme = ThemeData.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackStateProvider.overrideWith((ref) => playback.stream),
        ],
        child: MaterialApp(
          theme: theme,
          home: ValueListenableBuilder(
            valueListenable: tier,
            builder: (_, value, child) =>
                MaterialMotionScope(tier: value, child: child!),
            child: Scaffold(
              body: WordTimedLyricLine(
                line: _lyrics.lines.single,
                initialPosition: Duration.zero,
                seekPreview: preview,
                style: theme.textTheme.titleLarge!,
              ),
            ),
          ),
        ),
      ),
    );
    Future<void> report(int seconds, {bool playing = true, double speed = 1}) {
      playback.add(
        PlaybackState(
          playing: playing,
          processingState: AudioProcessingState.ready,
          updatePosition: Duration(seconds: seconds),
          speed: speed,
        ),
      );
      return tester.pump().then((_) => tester.pump());
    }

    Future<int> framesInOneSecond() async {
      var frames = 0;
      for (var vsync = 0; vsync < 120; vsync++) {
        await tester.binding.delayed(const Duration(microseconds: 8333));
        if (tester.binding.hasScheduledFrame) frames++;
        await tester.pump();
      }
      return frames;
    }

    int position() {
      final painter = tester.widget<CustomPaint>(_paint).painter!;
      // ignore: avoid_dynamic_calls
      return ((painter as dynamic).currentPosition() as Duration)
          .inMilliseconds;
    }

    await report(2);
    expect(DecorativePhase.debugClockRunning, isTrue);
    expect(await framesInOneSecond(), inInclusiveRange(27, 30));
    // Seek, speed and pause reach the sweep with the report itself.
    await report(12);
    expect(position(), inInclusiveRange(12000, 12200));
    await report(5, speed: 2);
    final before = position();
    final elapsed = Stopwatch()..start();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    expect(position() - before, closeTo(elapsed.elapsedMilliseconds * 2, 20));
    await report(6, playing: false);
    expect(position(), 6000);
    expect(DecorativePhase.debugClockRunning, isFalse);
    expect(await framesInOneSecond(), 0);
    await report(7);
    expect(DecorativePhase.debugClockRunning, isTrue);
    // The line is over: nothing is left to sing.
    await report(21);
    expect(DecorativePhase.debugClockRunning, isFalse);
    expect(await framesInOneSecond(), 0);

    await report(7);
    preview.value = const Duration(seconds: 3);
    await tester.pump();
    expect(DecorativePhase.debugClockRunning, isFalse);
    expect(position(), 3000);
    preview.value = null;
    await tester.pump();
    expect(DecorativePhase.debugClockRunning, isTrue);
    // Better devices keep a sweep at the display's own rate.
    tier.value = MaterialMotionTier.mid;
    await tester.pump();
    expect(DecorativePhase.debugClockRunning, isFalse);
    expect(await framesInOneSecond(), 120);
    tier.value = MaterialMotionTier.low;
    await tester.pump();
    expect(await framesInOneSecond(), inInclusiveRange(27, 30));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(DecorativePhase.debugClockRunning, isFalse);
  });

  testWidgets('a rebuild with an older position leaves the sweep alone', (
    tester,
  ) async {
    final playback = StreamController<PlaybackState>.broadcast();
    final preview = ValueNotifier<Duration?>(null);
    final held = ValueNotifier(const Duration(seconds: 2));
    addTearDown(playback.close);
    addTearDown(preview.dispose);
    addTearDown(held.dispose);
    final theme = ThemeData.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackStateProvider.overrideWith((ref) => playback.stream),
        ],
        child: MaterialApp(
          theme: theme,
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: held,
              builder: (_, position, _) => WordTimedLyricLine(
                line: _lyrics.lines.single,
                initialPosition: position,
                seekPreview: preview,
                style: theme.textTheme.titleLarge!,
              ),
            ),
          ),
        ),
      ),
    );
    playback.add(
      PlaybackState(
        playing: true,
        processingState: AudioProcessingState.ready,
        updatePosition: const Duration(seconds: 2),
      ),
    );
    await tester.pump();
    await tester.pump();
    held.value = const Duration(milliseconds: 1500);
    await tester.pump();
    int position() {
      final painter = tester.widget<CustomPaint>(_paint).painter!;
      // ignore: avoid_dynamic_calls
      return ((painter as dynamic).currentPosition() as Duration)
          .inMicroseconds;
    }

    final before = position();
    final elapsed = Stopwatch()..start();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    // Taken for a report, it would run the sweep a quarter slower.
    expect(position() - before, closeTo(elapsed.elapsedMicroseconds, 20000));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Material keeps the word sweep on tiers without lift', (
    tester,
  ) async {
    final playback = StreamController<PlaybackState>.broadcast();
    final preview = ValueNotifier<Duration?>(null);
    final tier = ValueNotifier(MaterialMotionTier.low);
    addTearDown(playback.close);
    addTearDown(preview.dispose);
    addTearDown(tier.dispose);
    final theme = ThemeData.dark();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackStateProvider.overrideWith((ref) => playback.stream),
          lowEndDeviceProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          theme: theme,
          home: ValueListenableBuilder(
            valueListenable: tier,
            builder: (_, value, child) =>
                MaterialMotionScope(tier: value, child: child!),
            child: Scaffold(
              body: SyncedLyricsView(
                lyrics: _lyrics,
                seekPreview: preview,
                colorScheme: theme.colorScheme,
                isActive: true,
                showPronunciation: false,
                showTranslation: false,
              ),
            ),
          ),
        ),
      ),
    );
    Future<void> at(int seconds) async {
      playback.add(
        PlaybackState(
          processingState: AudioProcessingState.ready,
          updatePosition: Duration(seconds: seconds),
        ),
      );
      await tester.pumpAndSettle();
    }

    await at(2);
    final early = await _pixels(tester);
    await at(7);
    final later = await _pixels(tester);
    expect(later, isNot(orderedEquals(early)));
    for (final value in MaterialMotionTier.values) {
      tier.value = value;
      await tester.pumpAndSettle();
      final painter = tester.widget<CustomPaint>(_paint).painter! as dynamic;
      // ignore: avoid_dynamic_calls
      final lift = painter.highlightLift as double;
      // With no wrapping or gaps, each height has a rectangular clip.
      final canvas = TestRecordingCanvas();
      (painter as CustomPainter).paint(canvas, tester.getSize(_paint));
      final calls = canvas.invocations.map(
        (call) => call.invocation.memberName,
      );
      expect(calls, contains(#clipRect));
      expect(calls, isNot(contains(#clipPath)), reason: value.name);
      if (value.atLeast(MaterialMotionTier.high)) {
        expect(lift, greaterThan(0));
      } else {
        expect(lift, 0);
        expect(await _pixels(tester), orderedEquals(later));
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (tier, liquid, lowEnd) in [
    ('standard', false, false),
    ('low', false, true),
  ]) {
    testWidgets('a $tier device skips the per-frame word effects', (
      tester,
    ) async {
      final playback = StreamController<PlaybackState>.broadcast();
      final preview = ValueNotifier<Duration?>(null);
      addTearDown(playback.close);
      addTearDown(preview.dispose);
      final theme = MornyeTheme.build(Brightness.dark);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playbackStateProvider.overrideWith((ref) => playback.stream),
            deviceSupportsLiquidGlassProvider.overrideWithValue(liquid),
            lowEndDeviceProvider.overrideWithValue(lowEnd),
          ],
          child: MaterialApp(
            theme: theme,
            home: Scaffold(
              body: SyncedLyricsView(
                lyrics: _lyrics,
                seekPreview: preview,
                colorScheme: theme.colorScheme,
                isActive: true,
                showPronunciation: false,
                showTranslation: false,
              ),
            ),
          ),
        ),
      );
      playback.add(
        PlaybackState(
          processingState: AudioProcessingState.ready,
          updatePosition: const Duration(seconds: 2),
        ),
      );
      await tester.pumpAndSettle();
      // ignore: avoid_dynamic_calls
      final painter = tester.widget<CustomPaint>(_paint).painter! as dynamic;
      // ignore: avoid_dynamic_calls
      expect(painter.glowSigma as double, 0, reason: 'No filter per frame');
      // ignore: avoid_dynamic_calls
      final lift = painter.highlightLift as double;
      expect(lift, lowEnd ? 0 : greaterThan(0));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final mornye in [false, true]) {
    testWidgets(
      'sung words rise in both styles, glow only in Mornye ($mornye)',
      (tester) async {
        final playback = StreamController<PlaybackState>.broadcast();
        final preview = ValueNotifier<Duration?>(null);
        addTearDown(playback.close);
        addTearDown(preview.dispose);
        final theme = mornye
            ? MornyeTheme.build(Brightness.dark)
            : ThemeData.dark();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              playbackStateProvider.overrideWith((ref) => playback.stream),
            ],
            child: MaterialApp(
              theme: theme,
              home: Scaffold(
                body: SyncedLyricsView(
                  lyrics: _lyrics,
                  seekPreview: preview,
                  colorScheme: theme.colorScheme,
                  isActive: true,
                  showPronunciation: false,
                  showTranslation: false,
                ),
              ),
            ),
          ),
        );
        // The first word is held, the second still waits.
        playback.add(
          PlaybackState(
            processingState: AudioProcessingState.ready,
            updatePosition: const Duration(seconds: 2),
          ),
        );
        await tester.pumpAndSettle();
        // Inspect the painter payload without adding production test hooks.
        // ignore: avoid_dynamic_calls
        final painter = tester.widget<CustomPaint>(_paint).painter! as dynamic;
        // ignore: avoid_dynamic_calls
        expect(painter.highlightLift as double, greaterThan(0));
        // ignore: avoid_dynamic_calls
        final glow = painter.glowSigma as double;
        expect(glow, mornye ? greaterThan(0) : 0);

        // The sung word stands above the waiting one.
        final size = tester.getSize(_paint);
        final pixels = await _pixels(tester);
        final width = size.width.ceil();
        double inkTop(int from, int to) {
          for (var y = 0; y < size.height.ceil(); y++) {
            for (var x = from; x < to; x++) {
              if (pixels[(y * width + x) * 4 + 3] >= 16) return y.toDouble();
            }
          }
          return double.infinity;
        }

        final boxes = _segmentBoxes(tester);
        final first = boxes.first.first;
        final second = boxes.last.first;
        expect(
          inkTop(first.left.ceil(), first.right.floor()),
          lessThan(inkTop(second.left.ceil(), second.right.floor())),
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('the word sweep keeps moving behind another app window', (
    tester,
  ) async {
    final playback = StreamController<PlaybackState>.broadcast();
    final preview = ValueNotifier<Duration?>(null);
    addTearDown(playback.close);
    addTearDown(preview.dispose);
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    final theme = MornyeTheme.build(Brightness.dark);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackStateProvider.overrideWith((ref) => playback.stream),
        ],
        child: MaterialApp(
          theme: theme,
          home: Scaffold(
            body: SyncedLyricsView(
              lyrics: _lyrics,
              seekPreview: preview,
              colorScheme: theme.colorScheme,
              isActive: true,
              showPronunciation: false,
              showTranslation: false,
            ),
          ),
        ),
      ),
    );
    playback.add(
      PlaybackState(
        playing: true,
        processingState: AudioProcessingState.ready,
        updatePosition: const Duration(seconds: 2),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // Focus moves to another app's window; no position report follows.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    final before = await _pixels(tester);
    await tester.pump(const Duration(seconds: 3));
    expect(await _pixels(tester), isNot(orderedEquals(before)));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final hiddenByLifecycle in [false, true]) {
    testWidgets(
      'hidden lyrics suspend their timeline and resume the latest position ($hiddenByLifecycle)',
      (tester) async {
        final playback = StreamController<PlaybackState>.broadcast();
        final preview = ValueNotifier<Duration?>(null);
        addTearDown(playback.close);
        addTearDown(preview.dispose);
        final visibility = ValueNotifier(true);
        addTearDown(visibility.dispose);
        const nextText = 'Next voice';
        const lyrics = ParsedLyrics(
          synced: true,
          wordSynced: true,
          plainText: '',
          lines: [
            LyricLine(
              time: Duration.zero,
              end: Duration(seconds: 10),
              text: _text,
              words: [
                LyricWord(
                  time: Duration.zero,
                  end: Duration(seconds: 10),
                  text: _text,
                ),
              ],
            ),
            LyricLine(
              time: Duration(seconds: 10),
              end: Duration(seconds: 40),
              text: nextText,
              words: [
                LyricWord(
                  time: Duration(seconds: 10),
                  end: Duration(seconds: 40),
                  text: nextText,
                ),
              ],
            ),
          ],
        );
        final theme = MornyeTheme.build(Brightness.dark);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              playbackStateProvider.overrideWith((ref) => playback.stream),
            ],
            child: MaterialApp(
              theme: theme,
              home: ValueListenableBuilder<bool>(
                valueListenable: visibility,
                builder: (context, visible, child) =>
                    TickerMode(enabled: visible, child: child!),
                child: Scaffold(
                  body: SyncedLyricsView(
                    lyrics: lyrics,
                    seekPreview: preview,
                    colorScheme: theme.colorScheme,
                    isActive: true,
                    showPronunciation: false,
                    showTranslation: false,
                  ),
                ),
              ),
            ),
          ),
        );
        Future<void> report(int seconds) async {
          playback.add(
            PlaybackState(
              playing: true,
              processingState: AudioProcessingState.ready,
              updatePosition: Duration(seconds: seconds),
            ),
          );
          await tester.pump();
          await tester.pump();
        }

        Finder timed(String text) => find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.label == text,
        );
        await report(2);
        expect(timed(_text), findsOneWidget);
        if (hiddenByLifecycle) {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.paused,
          );
        } else {
          visibility.value = false;
        }
        await tester.pump();
        await report(15);
        await tester.pump(const Duration(seconds: 20));
        expect(timed(_text), findsOneWidget);
        expect(timed(nextText), findsNothing);
        if (hiddenByLifecycle) {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
        } else {
          visibility.value = true;
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(timed(nextText), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'long lyrics measure in batches without moving the visible anchor',
    (tester) async {
      const focus = 250;
      final lines = List.generate(
        600,
        (index) => LyricLine(
          time: Duration(seconds: index),
          end: Duration(seconds: index + 1),
          text:
              'Line $index ${List.filled(index % 4 + 1, 'with enough words to wrap across several lines').join(' ')}',
          romanization: 'Pronunciation for line $index',
          translation: 'Translation for line $index',
        ),
      );
      final lyrics = ParsedLyrics(
        synced: true,
        wordSynced: false,
        plainText: '',
        lines: lines,
      );
      final preview = ValueNotifier<Duration?>(const Duration(seconds: focus));
      addTearDown(preview.dispose);
      final theme = MornyeTheme.build(Brightness.dark);
      var width = 420.0;
      Future<void> pumpView() => tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: theme,
            home: Scaffold(
              body: SizedBox(
                width: width,
                child: SyncedLyricsView(
                  lyrics: lyrics,
                  seekPreview: preview,
                  colorScheme: theme.colorScheme,
                  isActive: true,
                  showPronunciation: true,
                  showTranslation: true,
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> stableAnchor({bool manualScroll = false}) async {
        await tester.pump();
        var line = find.text(lines[focus].text);
        if (manualScroll) {
          await tester.drag(find.bySubtype<ListView>(), const Offset(0, -220));
          await tester.pump();
          final visibleText = tester
              .widgetList<Text>(find.byType(Text))
              .map((widget) => widget.data)
              .whereType<String>()
              .where((text) => text.startsWith('Line '))
              .firstWhere((text) {
                final bounds = tester.getRect(find.text(text));
                return bounds.bottom > 0 && bounds.top < 500;
              });
          line = find.text(visibleText);
        }
        expect(line, findsOneWidget);
        final y = tester.getTopLeft(line).dy;
        final row = tester.widget<Text>(line);
        for (var frame = 0; frame < 60; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(tester.getTopLeft(line).dy, closeTo(y, 0.01));
          expect(tester.widget<Text>(line), same(row));
          expect(tester.takeException(), isNull);
        }
      }

      await pumpView();
      await stableAnchor(manualScroll: true);
      width = 300;
      await pumpView();
      await stableAnchor();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'timed geometry survives rebuilds and tracks layout and boundaries',
    (tester) async {
      final preview = ValueNotifier<Duration?>(const Duration(seconds: 5));
      addTearDown(preview.dispose);
      final words = _lyrics.lines.single.words.toList();
      final lyrics = ParsedLyrics(
        synced: true,
        wordSynced: true,
        plainText: '',
        lines: [
          LyricLine(
            time: Duration.zero,
            end: const Duration(seconds: 20),
            text: _text,
            words: words,
            translation: 'Translation',
          ),
        ],
      );
      var width = 620.0;
      var fontSize = 28.0;
      var scale = 1.0;
      var direction = TextDirection.ltr;
      var locale = const Locale('en');
      var supplements = false;
      var viewKey = 0;
      // The app never edits lyrics in place: an edit is new lyrics, which
      // rebuild the rows. A row input changes with each in-place edit here,
      // so the rows read it while the line keeps its state.
      var edits = 0;
      Future<void> pump() async {
        final theme = ThemeData.dark().copyWith(
          textTheme: ThemeData.dark().textTheme.copyWith(
            headlineSmall: TextStyle(fontSize: fontSize),
          ),
        );
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: theme,
              locale: locale,
              supportedLocales: const [Locale('en'), Locale('en', 'US')],
              home: Scaffold(
                body: Directionality(
                  textDirection: direction,
                  child: MediaQuery(
                    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                    child: SizedBox(
                      width: width,
                      child: SyncedLyricsView(
                        key: ValueKey(viewKey),
                        lyrics: lyrics,
                        seekPreview: preview,
                        colorScheme: theme.colorScheme,
                        isActive: true,
                        showPronunciation: false,
                        showTranslation: supplements,
                        onLongPressLine: edits.isOdd ? (_) {} : null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> matchesFreshLayout() async {
        final cached = await _pixels(tester);
        viewKey++;
        await pump();
        expect(await _pixels(tester), orderedEquals(cached));
      }

      await pump();
      var boxes = _segmentBoxes(tester);
      final initial = await _pixels(tester);
      await pump();
      expect(_segmentBoxes(tester), same(boxes));
      supplements = true;
      await pump();
      expect(_segmentBoxes(tester), same(boxes));
      expect(await _pixels(tester), orderedEquals(initial));

      // Timing-only edits must repaint even though the geometry is retained.
      final oldPainter = tester.widget<CustomPaint>(_paint).painter!;
      words[0] = const LyricWord(
        time: Duration.zero,
        end: Duration(seconds: 6),
        text: 'AAAA ',
      );
      edits++;
      await pump();
      expect(_segmentBoxes(tester), same(boxes));
      expect(
        tester.widget<CustomPaint>(_paint).painter!.shouldRepaint(oldPainter),
        isTrue,
      );
      expect(await _pixels(tester), isNot(orderedEquals(initial)));

      // The paragraph is unchanged, but the timed selections have new bounds.
      words[0] = const LyricWord(
        time: Duration.zero,
        end: Duration(seconds: 10),
        text: 'AA',
      );
      words[1] = const LyricWord(
        time: Duration(seconds: 10),
        end: Duration(seconds: 20),
        text: 'AA BBBB',
      );
      edits++;
      await pump();
      expect(_segmentBoxes(tester), isNot(same(boxes)));
      expect(_segmentBoxes(tester), isNot(equals(boxes)));
      await matchesFreshLayout();

      // A Latin line reads left to right in a right-to-left app too, so its
      // geometry stays.
      boxes = _segmentBoxes(tester);
      direction = TextDirection.rtl;
      await pump();
      expect(_segmentBoxes(tester), same(boxes));
      await matchesFreshLayout();

      for (final change in <VoidCallback>[
        () => width = 180,
        () => scale = 1.4,
        () => fontSize = 32,
        () => locale = const Locale('en', 'US'),
        () => width = 620,
      ]) {
        boxes = _segmentBoxes(tester);
        change();
        await pump();
        expect(_segmentBoxes(tester), isNot(same(boxes)));
        if (width == 180) {
          expect(
            _segmentBoxes(
              tester,
            ).expand((boxes) => boxes).map((box) => box.top).toSet().length,
            greaterThan(1),
          );
        }
        await matchesFreshLayout();
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Arabic word-synced lyrics lay out and sweep right-to-left even with romaji words',
    (tester) async {
      const arabicText = 'قطة صغيرة';
      const arabicLyrics = ParsedLyrics(
        synced: true,
        wordSynced: true,
        plainText: arabicText,
        lines: [
          LyricLine(
            time: Duration.zero,
            end: Duration(seconds: 20),
            text: arabicText,
            words: [
              LyricWord(
                time: Duration.zero,
                end: Duration(seconds: 10),
                text: 'قطة ',
              ),
              LyricWord(
                time: Duration(seconds: 10),
                end: Duration(seconds: 20),
                text: 'صغيرة',
              ),
            ],
            romanization: 'qitta saghira',
            romanizationWords: [
              LyricWord(
                time: Duration.zero,
                end: Duration(seconds: 10),
                text: 'qitta ',
              ),
              LyricWord(
                time: Duration(seconds: 10),
                end: Duration(seconds: 20),
                text: 'saghira',
              ),
            ],
          ),
        ],
      );
      final playback = StreamController<PlaybackState>.broadcast();
      final preview = ValueNotifier<Duration?>(const Duration(seconds: 2));
      addTearDown(playback.close);
      addTearDown(preview.dispose);
      final theme = MornyeTheme.build(Brightness.dark);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playbackStateProvider.overrideWith((ref) => playback.stream),
          ],
          child: MaterialApp(
            theme: theme,
            home: Scaffold(
              body: SizedBox(
                width: 600,
                child: SyncedLyricsView(
                  lyrics: arabicLyrics,
                  seekPreview: preview,
                  colorScheme: theme.colorScheme,
                  isActive: true,
                  showPronunciation: false,
                  showTranslation: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final arabicPaint = find.descendant(
        of: find.byWidgetPredicate(
          (widget) =>
              widget is Semantics && widget.properties.label == arabicText,
        ),
        matching: find.byType(CustomPaint),
      );
      expect(arabicPaint, findsOneWidget);
      // ignore: avoid_dynamic_calls
      final painter =
          tester.widget<CustomPaint>(arabicPaint).painter as dynamic;
      // ignore: avoid_dynamic_calls
      final boxes = painter.segmentBoxes as List<List<Rect>>;
      // ignore: avoid_dynamic_calls
      final directions = painter.segmentDirections as List<List<TextDirection>>;
      // First Arabic word ('قطة ') is to the right of the second ('صغيرة').
      expect(boxes.first.first.left, greaterThan(boxes.last.first.left));
      expect(directions.first.first, TextDirection.rtl);
      expect(directions.last.first, TextDirection.rtl);

      // The first word (on the right) is lifted while being sung at t=2s.
      final size = tester.getSize(arabicPaint);
      final pixels = (await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        (painter as CustomPainter).paint(Canvas(recorder), size);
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
      }))!;
      final width = size.width.ceil();
      double inkTop(int from, int to) {
        for (var y = 0; y < size.height.ceil(); y++) {
          for (var x = from; x < to; x++) {
            if (pixels[(y * width + x) * 4 + 3] >= 16) return y.toDouble();
          }
        }
        return double.infinity;
      }

      final first = boxes.first.first;
      final second = boxes.last.first;
      expect(
        inkTop(first.left.ceil(), first.right.floor()),
        lessThan(inkTop(second.left.ceil(), second.right.floor())),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
