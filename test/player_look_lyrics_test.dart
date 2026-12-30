import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_title.dart';
import 'package:mornye/widgets/player_look/look_words.dart';

const _track = MediaItem(
  id: 'fixture',
  title: 'A song',
  artist: 'An artist',
  duration: Duration(minutes: 8),
);

class _Lyrics {
  _Lyrics({int count = 8, int step = 200})
    : lines = [
        for (var i = 0; i < count; i++)
          LyricLine(
            time: Duration(milliseconds: i * step),
            text: i % 3 == 0
                ? 'A longer line of text that wraps $i'
                : 'Line $i',
          ),
      ];

  final List<LyricLine> lines;
  final states = StreamController<PlaybackState>.broadcast(sync: true);
  final preview = PlaybackSeekPreview();
  final metadata = PlayerMetadataController();
  final awake = ValueNotifier(true);
  final builds = <int>[];

  void report(int milliseconds, {bool playing = true, double speed = 1}) {
    states.add(
      PlaybackState(
        playing: playing,
        processingState: AudioProcessingState.ready,
        updatePosition: Duration(milliseconds: milliseconds),
        speed: speed,
      ),
    );
  }

  Future<void> open(
    WidgetTester tester, {
    bool box = false,
    bool reduced = false,
    Widget? display,
  }) async {
    addTearDown(() async {
      await states.close();
      awake.dispose();
      preview.dispose();
      metadata.dispose();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream.value(_track),
          ),
          playbackStateProvider.overrideWith((ref) => states.stream),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
            child: child!,
          ),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: LookPlaybackScope(
                metadata: metadata,
                seekPreview: preview,
                lines: lines,
                next: const [],
                child: ValueListenableBuilder(
                  valueListenable: awake,
                  builder: (context, visible, _) => TickerMode(
                    enabled: visible,
                    child:
                        display ??
                        (box
                            ? const LookLyricBox(size: Size(290, 226))
                            : LookLyricClock(
                                builder: (context, lines, index, position) {
                                  builds.add(index);
                                  return Text('Active $index');
                                },
                              )),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    report(0, playing: false);
    await tester.pump();
    await tester.pump();
    builds.clear();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }
}

void main() {
  const captions = {
    'cover': SizedBox.square(
      dimension: 275,
      child: LookWords(middle: true, title: LookTitle.plain),
    ),
    'one-line box': SizedBox(
      width: 290,
      height: 52,
      child: LookLyricBox(size: Size(290, 52)),
    ),
    'artist': SizedBox(
      width: 290,
      height: 170,
      child: LookTitleView(
        title: LookTitle.plain,
        width: 290,
        size: 27,
        lyric: true,
      ),
    ),
  };

  Future<_Lyrics> midway(WidgetTester tester, Widget display) async {
    final lyrics = _Lyrics(step: 1000);
    await lyrics.open(tester, display: display);
    await tester.pumpAndSettle();
    lyrics.report(0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 950));
    await tester.pump(const Duration(milliseconds: 40));
    expect(find.text(lyrics.lines[0].text), findsOneWidget);
    expect(find.text(lyrics.lines[1].text), findsOneWidget);
    return lyrics;
  }

  for (final entry in captions.entries) {
    testWidgets('the ${entry.key} shows the phrase under the finger at once', (
      tester,
    ) async {
      final lyrics = _Lyrics(step: 1000);
      await lyrics.open(tester, display: entry.value);
      await tester.pumpAndSettle();
      final drag = lyrics.preview.begin(Duration.zero);
      for (final i in [1, 4, 1, 5, 2, 3, 0]) {
        lyrics.preview.update(drag, lyrics.lines[i].time);
        await tester.pump(const Duration(microseconds: 8333));
        expect(find.text(lyrics.lines[i].text), findsOneWidget);
        for (final line in lyrics.lines) {
          if (line != lyrics.lines[i]) {
            expect(find.text(line.text), findsNothing);
          }
        }
      }
      lyrics.preview.end(drag);
      await lyrics.close(tester);
    });

    testWidgets('an inactive ${entry.key} does not keep a half-hidden line', (
      tester,
    ) async {
      final lyrics = await midway(tester, entry.value);
      lyrics.report(990);
      lyrics.awake.value = false;
      await tester.pump();
      expect(find.text(lyrics.lines[0].text), findsNothing);
      expect(find.text(lyrics.lines[1].text), findsOneWidget);
      await lyrics.close(tester);
    });

    testWidgets('holding the current line settles the ${entry.key}', (
      tester,
    ) async {
      final lyrics = await midway(tester, entry.value);
      final drag = lyrics.preview.begin(const Duration(milliseconds: 1120));
      await tester.pump();
      expect(find.text(lyrics.lines[0].text), findsNothing);
      expect(find.text(lyrics.lines[1].text), findsOneWidget);
      lyrics.preview.end(drag);
      await lyrics.close(tester);
    });

    testWidgets('reduced motion shows the new ${entry.key} line at once', (
      tester,
    ) async {
      final lyrics = _Lyrics(step: 1000);
      await lyrics.open(tester, display: entry.value, reduced: true);
      lyrics.report(0);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 950));
      expect(find.text(lyrics.lines[0].text), findsNothing);
      expect(find.text(lyrics.lines[1].text), findsOneWidget);
      await lyrics.close(tester);
    });
  }

  for (final hz in [60, 120]) {
    testWidgets('a sung cover line keeps its vertical travel at $hz Hz', (
      tester,
    ) async {
      final lyrics = _Lyrics(step: 1000);
      await lyrics.open(tester, display: captions['cover']);
      await tester.pumpAndSettle();
      final motion = AppMotion.spatial(
        tester.element(find.byType(LookWords)),
        const AppMotionSpec(Duration(milliseconds: 420), Curves.easeOutCubic),
      );
      final leaving = find.text(lyrics.lines[0].text);
      final first = tester.getCenter(leaving);
      lyrics.report(0);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 950));
      final arriving = find.text(lyrics.lines[1].text);
      final swap = tester.renderObject(find.byType(StepSwap));
      final tick = Duration(microseconds: (1e6 / hz).round());
      for (var i = 1; i <= hz ~/ 6; i++) {
        await tester.pump(tick);
        final fraction =
            (tick * i).inMicroseconds / motion.duration.inMicroseconds;
        final eased = motion.curve.transform(fraction);
        final now = StepSwap.debugMotionOf(swap)!;
        expect(tester.getCenter(leaving).dx, closeTo(first.dx, .01));
        expect(
          tester.getCenter(leaving).dy,
          closeTo(first.dy - 275 * .35 * eased, .1),
        );
        expect(
          tester.getCenter(arriving).dy,
          closeTo(first.dy + 275 * .35 * (1 - eased), .1),
        );
        expect(
          now.last.alpha,
          closeTo((1 - 1.9 * (1 - eased)).clamp(0, 1), .001),
        );
      }
      await lyrics.close(tester);
    });
  }

  testWidgets('quick phrases advance between two position reports', (
    tester,
  ) async {
    final lyrics = _Lyrics();
    await lyrics.open(tester);
    lyrics.report(0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 140));
    expect(find.text('Active 1'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Active 2'), findsOneWidget);
    lyrics.report(310);
    await tester.pump();
    expect(find.text('Active 2'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 212));
    expect(find.text('Active 3'), findsOneWidget);
    expect(lyrics.builds, orderedEquals(lyrics.builds.toList()..sort()));
    await lyrics.close(tester);
  });

  testWidgets('a correction within a line moves its next boundary too', (
    tester,
  ) async {
    final lyrics = _Lyrics(step: 2000);
    await lyrics.open(tester);
    lyrics.report(0);
    await tester.pump();
    lyrics.report(1860);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 75));
    expect(find.text('Active 1'), findsOneWidget);
    lyrics.report(0);
    // Deliver the stream event before drawing the first frame after the seek.
    await tester.idle();
    await tester.pump(const Duration(microseconds: 8333));
    expect(find.text('Active 0'), findsOneWidget);
    lyrics.report(1860, playing: false);
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Active 0'), findsOneWidget);
    await lyrics.close(tester);
  });

  testWidgets('holding a seek stops the clock even inside the same phrase', (
    tester,
  ) async {
    final lyrics = _Lyrics();
    await lyrics.open(tester);
    lyrics.report(0);
    await tester.pump();
    final drag = lyrics.preview.begin(Duration.zero);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Active 0'), findsOneWidget);
    lyrics.preview.update(drag, const Duration(milliseconds: 790));
    await tester.pump();
    expect(find.text('Active 3'), findsOneWidget);
    lyrics.preview.end(drag);
    lyrics.report(0, speed: 2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 85));
    expect(find.text('Active 1'), findsOneWidget);
    lyrics.awake.value = false;
    await tester.pump();
    final before = lyrics.builds.length;
    await tester.pump(const Duration(seconds: 1));
    expect(lyrics.builds, hasLength(before));
    lyrics.awake.value = true;
    await tester.pump();
    expect(find.text('Active 7'), findsOneWidget);
    await lyrics.close(tester);
  });

  for (final hz in [60, 120]) {
    testWidgets('lyric scroll reverses from the visible line at $hz Hz', (
      tester,
    ) async {
      final lyrics = _Lyrics(count: 90);
      await lyrics.open(tester, box: true);
      final drag = lyrics.preview.begin(lyrics.lines[50].time);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      final line = find.text(lyrics.lines[50].text);
      double y() => tester.getTopLeft(line).dy;
      final start = y();
      final tick = Duration(microseconds: (1e6 / hz).round());

      Future<void> move(int target, {required bool down}) async {
        var last = y();
        lyrics.preview.update(drag, lyrics.lines[target].time);
        await tester.pump();
        await tester.pump();
        expect(y(), closeTo(last, .01));
        for (var i = 0; i < hz ~/ 8; i++) {
          await tester.pump(tick);
          final current = y();
          expect(
            current,
            down ? greaterThan(last) : lessThan(last),
            reason: 'frame $i',
          );
          last = current;
        }
      }

      await move(52, down: false);
      expect(y(), lessThan(start));
      await move(48, down: true);
      await tester.pump(const Duration(seconds: 1));
      expect(y(), greaterThan(start));
      expect(find.text(lyrics.lines[48].text).hitTestable(), findsOneWidget);
      lyrics.preview.end(drag);
      await lyrics.close(tester);
    });
  }

  testWidgets('an inactive lyric box finishes moving to the next line', (
    tester,
  ) async {
    final lyrics = _Lyrics(count: 30);
    await lyrics.open(tester, box: true);
    final drag = lyrics.preview.begin(lyrics.lines[3].time);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    final scroll = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    expect(scroll.isScrollingNotifier.value, isTrue);
    lyrics.awake.value = false;
    await tester.pump();
    await tester.pump();
    expect(scroll.isScrollingNotifier.value, isFalse);
    final line = find.text(lyrics.lines[3].text);
    final here = tester.getCenter(line);
    lyrics.awake.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getCenter(line), offsetMoreOrLessEquals(here));
    lyrics.preview.end(drag);
    await lyrics.close(tester);
  });

  testWidgets('reduced motion positions the line without a glide', (
    tester,
  ) async {
    final lyrics = _Lyrics();
    await lyrics.open(tester, box: true, reduced: true);
    final line = find.text(lyrics.lines[3].text);
    final before = tester.getTopLeft(line).dy;
    final drag = lyrics.preview.begin(lyrics.lines[3].time);
    await tester.pump();
    await tester.pump();
    final after = tester.getTopLeft(line).dy;
    expect(after, lessThan(before));
    await tester.pump(const Duration(milliseconds: 160));
    expect(tester.getTopLeft(line).dy, closeTo(after, .01));
    lyrics.preview.end(drag);
    await lyrics.close(tester);
  });

  testWidgets('a long song builds nearby lines and follows a seek either way', (
    tester,
  ) async {
    final lyrics = _Lyrics(count: 500, step: 900);
    await lyrics.open(tester, box: true);
    final window = find.byType(LookLyricBox);
    final rows = find.descendant(of: window, matching: find.byType(Text));
    expect(rows.evaluate().length, lessThan(30));
    final area = tester.getRect(window);
    final drag = lyrics.preview.begin(Duration.zero);
    for (final target in [450, 499, 240, 1, 0]) {
      lyrics.preview.update(drag, lyrics.lines[target].time);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      final line = find.text(lyrics.lines[target].text);
      expect(line.hitTestable(), findsOneWidget);
      expect(area.contains(tester.getCenter(line)), isTrue);
      expect(rows.evaluate().length, lessThan(30));
    }
    lyrics.preview.end(drag);
    await lyrics.close(tester);
  });
}
