import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/song_lyrics_offset_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/widgets/lyric_supplement_transition.dart';
import 'package:mornye/widgets/player_lyrics.dart';

ParsedLyrics _tallLines({
  int count = 80,
  int seconds = 3,
  bool translated = false,
}) => ParsedLyrics(
  synced: true,
  wordSynced: false,
  plainText: '',
  lines: List.generate(
    count,
    (index) => LyricLine(
      time: Duration(seconds: index * seconds),
      end: Duration(seconds: (index + 1) * seconds),
      text: 'Fixture line $index wraps across the narrow panel twice',
      romanization: 'Romanized line $index also wraps across the panel',
      translation: translated ? 'Translation $index' : null,
    ),
  ),
);

ParsedLyrics _shortLines({
  int introSeconds = 0,
  bool wordSynced = false,
  Set<int> backing = const {},
  Map<int, int> vocalGroups = const {},
}) => ParsedLyrics(
  synced: true,
  wordSynced: wordSynced,
  plainText: '',
  lines: List.generate(45, (index) {
    final time = Duration(seconds: introSeconds + index * 3);
    final end = time + const Duration(seconds: 3);
    final text = 'Line $index';
    return LyricLine(
      time: time,
      end: end,
      text: text,
      isBackground: backing.contains(index),
      vocalGroup: vocalGroups[index],
      words: [if (wordSynced) LyricWord(time: time, end: end, text: text)],
    );
  }),
);

({
  Widget page,
  ValueNotifier<Duration?> seek,
  ValueNotifier<ParsedLyrics> lyrics,
  ValueNotifier<bool> visible,
})
_narrowPanel(
  WidgetTester tester, {
  int start = 0,
  int count = 80,
  bool still = true,
  bool credits = false,
  bool mornye = false,
  bool showTranslation = false,
  Stream<PlaybackState>? playback,
  ValueNotifier<String>? songKey,
  ValueChanged<LyricLine>? onHold,
}) {
  tester.view.physicalSize = const Size(340, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  if (still) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  final seek = ValueNotifier<Duration?>(Duration(seconds: start * 3));
  final visible = ValueNotifier(true);
  final lyrics = ValueNotifier(_tallLines(count: count));
  addTearDown(seek.dispose);
  addTearDown(visible.dispose);
  addTearDown(lyrics.dispose);
  final theme = mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark();
  final page = ProviderScope(
    overrides: [
      playbackStateProvider.overrideWith(
        (ref) => playback ?? Stream.value(PlaybackState()),
      ),
      if (songKey != null) songLyricsOffsetMsProvider.overrideWith((_, _) => 0),
      musicPlayerControllerProvider.overrideWith(
        (ref) => throw StateError('Unexpected audio access'),
      ),
    ],
    child: MaterialApp(
      theme: theme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: ListenableBuilder(
          listenable: Listenable.merge([lyrics, visible, songKey]),
          builder: (_, _) => TickerMode(
            enabled: visible.value,
            child: SyncedLyricsView(
              key: const PageStorageKey('lyrics'),
              songKey: songKey?.value ?? '',
              lyrics: lyrics.value,
              seekPreview: seek,
              colorScheme: theme.colorScheme,
              isActive: true,
              showPronunciation: true,
              showTranslation: showTranslation,
              onLongPressLine: onHold,
              credits: credits
                  ? const LyricsCredits(writers: 'Fixture writer')
                  : null,
            ),
          ),
        ),
      ),
    ),
  );
  return (page: page, seek: seek, visible: visible, lyrics: lyrics);
}

Finder _romanized(int line) =>
    find.textContaining('Romanized line $line ', findRichText: true);

Finder _lyricRow(Finder text) =>
    find.ancestor(of: text, matching: find.byType(LyricEdgeFade));

Finder _shortRow(int line) =>
    _lyricRow(find.text('Line $line', findRichText: true));

PlaybackState _pausedAt(Duration position) => PlaybackState(
  processingState: AudioProcessingState.ready,
  updatePosition: position,
);

Set<Key> _watchRows() {
  final prior = debugOnRebuildDirtyWidget;
  final rows = <Key>{};
  debugOnRebuildDirtyWidget = (element, builtOnce) {
    if (element.widget is Directionality) {
      final row = element.findAncestorWidgetOfExactType<LyricEdgeFade>();
      if (row?.key case final key?) rows.add(key);
    }
  };
  addTearDown(() => debugOnRebuildDirtyWidget = prior);
  return rows;
}

void main() {
  testWidgets('Material lyrics keep valid opacity as the spring settles', (
    tester,
  ) async {
    final seek = ValueNotifier<Duration?>(null);
    final show = ValueNotifier(false);
    addTearDown(seek.dispose);
    addTearDown(show.dispose);
    final theme = AppTheme.dark();
    const lyrics = ParsedLyrics(
      synced: true,
      wordSynced: false,
      plainText: '',
      lines: [
        LyricLine(
          time: Duration.zero,
          end: Duration(seconds: 10),
          text: 'Original',
          romanization: 'Reading',
          translation: 'Translation',
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackStateProvider.overrideWith(
            (ref) => Stream.value(PlaybackState()),
          ),
          musicPlayerControllerProvider.overrideWith(
            (ref) => throw StateError('Unexpected audio access'),
          ),
        ],
        child: MaterialApp(
          theme: theme,
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: show,
              builder: (context, visible, _) => SyncedLyricsView(
                lyrics: lyrics,
                seekPreview: seek,
                colorScheme: theme.colorScheme,
                isActive: true,
                showPronunciation: visible,
                showTranslation: visible,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final lines = find.byType(LyricSupplementTransition);
    expect(lines, findsNothing);
    for (final visible in [true, false]) {
      show.value = visible;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(lines, findsNWidgets(2));
      for (final line in tester.widgetList<LyricSupplementTransition>(lines)) {
        expect(line.visibility, inExclusiveRange(0, 1));
      }
      // Sample the first swing past the destination before settling.
      await tester.pump(const Duration(milliseconds: 290));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(lines, visible ? findsNWidgets(2) : findsNothing);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Material opens on a far line taller than the estimate', (
    tester,
  ) async {
    // A narrow desktop panel: each line wraps and carries a romanization,
    // several times the estimated row height.
    tester.view.physicalSize = const Size(340, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final playback = StreamController<PlaybackState>.broadcast();
    final seek = ValueNotifier<Duration?>(null);
    addTearDown(playback.close);
    addTearDown(seek.dispose);
    final theme = AppTheme.dark();
    final lyrics = _tallLines();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackStateProvider.overrideWith((ref) => playback.stream),
          musicPlayerControllerProvider.overrideWith(
            (ref) => throw StateError('Unexpected audio access'),
          ),
        ],
        child: MaterialApp(
          theme: theme,
          home: Scaffold(
            body: SyncedLyricsView(
              lyrics: lyrics,
              seekPreview: seek,
              colorScheme: theme.colorScheme,
              isActive: true,
              showPronunciation: true,
              showTranslation: false,
            ),
          ),
        ),
      ),
    );
    // Halfway through the song, as when the panel opens mid-track.
    playback.add(
      PlaybackState(
        processingState: AudioProcessingState.ready,
        updatePosition: const Duration(seconds: 181),
      ),
    );
    await tester.pumpAndSettle();
    // The romanization sits in the lower half of the centered row.
    final line = find.textContaining('Romanized line 60 ', findRichText: true);
    expect(line, findsOneWidget);
    expect(tester.getCenter(line).dy, inInclusiveRange(400, 560));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final start in [0, 600]) {
    testWidgets(
      'long Material lyrics build only around far seeks from $start',
      (tester) async {
        final panel = _narrowPanel(tester, count: 800, start: start);
        final rows = _watchRows();
        await tester.pumpWidget(panel.page);
        for (final index in [start, 720, 719, 721, 799, 54, 0]) {
          panel.seek.value = Duration(seconds: index * 3);
          final frames = await tester.pumpAndSettle(
            const Duration(milliseconds: 16),
          );
          final line = _romanized(index);
          expect(rows, isNotEmpty);
          expect(
            rows.length,
            lessThan(32),
            reason: 'rows to reach $index in $frames frames',
          );
          expect(frames, lessThanOrEqualTo(6));
          expect(line, findsOneWidget);
          expect(tester.getCenter(line).dy, inInclusiveRange(400, 560));
          expect(tester.takeException(), isNull);
          rows.clear();
        }
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  for (final (offset, target) in [(-18000.0, 321), (18000.0, 319)]) {
    testWidgets('a seek across the old origin to $target skips distant rows', (
      tester,
    ) async {
      final panel = _narrowPanel(tester, count: 800, start: 320);
      await tester.pumpWidget(panel.page);
      await tester.pumpAndSettle();
      final state = tester.state<ScrollableState>(find.byType(Scrollable));
      state.position.jumpTo(offset);
      await tester.pumpAndSettle();
      expect(state.position.pixels, closeTo(offset, 1));
      final rows = _watchRows();
      panel.seek.value = Duration(seconds: target * 3);
      await tester.pumpAndSettle();
      expect(rows, isNotEmpty);
      expect(rows.length, lessThan(32));
      expect(
        tester.getCenter(_romanized(target)).dy,
        inInclusiveRange(400, 560),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final dragged in [false, true]) {
    testWidgets(
      'retiming long lyrics preserves the viewport (drag: $dragged)',
      (tester) async {
        final panel = _narrowPanel(tester, start: 320, count: 800);
        await tester.pumpWidget(panel.page);
        await tester.pumpAndSettle();
        if (dragged) {
          await tester.dragFrom(const Offset(180, 380), const Offset(0, 110));
          await tester.pumpAndSettle();
        }
        final before = tester.getCenter(_romanized(320));
        final container = ProviderScope.containerOf(
          tester.element(find.byType(SyncedLyricsView)),
          listen: false,
        );
        for (final value in [-100, -200, -300]) {
          await container
              .read(themeProvider.notifier)
              .setLyricsOffsetMs(value, persist: false);
          await tester.pump();
          expect(_romanized(0), findsNothing);
          expect(tester.getCenter(_romanized(320)), before);
        }
        await tester.pumpAndSettle();
        expect(tester.getCenter(_romanized(320)), before);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('replacing a long lyrics snapshot keeps the current line', (
    tester,
  ) async {
    final panel = _narrowPanel(tester, start: 320, count: 800);
    await tester.pumpWidget(panel.page);
    await tester.pumpAndSettle();
    final before = tester.getCenter(_romanized(320));
    panel.lyrics.value = _tallLines(count: 800);
    await tester.pump();
    expect(_romanized(0), findsNothing);
    expect(tester.getCenter(_romanized(320)), before);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('hidden Mornye lyrics can take a shorter song', (tester) async {
    final panel = _narrowPanel(tester, start: 60, mornye: true);
    await tester.pumpWidget(panel.page);
    await tester.pumpAndSettle();
    panel.visible.value = false;
    await tester.pump();
    panel.lyrics.value = _tallLines(count: 8, seconds: 70);
    await tester.pump();
    expect(tester.takeException(), isNull);
    panel.visible.value = true;
    await tester.pumpAndSettle();
    expect(_romanized(2), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'seeking out and back before the first tick stops the old scroll',
    (tester) async {
      final panel = _narrowPanel(tester, still: false);
      await tester.pumpWidget(panel.page);
      await tester.pumpAndSettle();
      final zero = tester.getCenter(_romanized(0));
      panel.seek.value = const Duration(seconds: 60);
      await tester.pump(const Duration(milliseconds: 16));
      panel.seek.value = Duration.zero;
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pumpAndSettle();
      expect(tester.getCenter(_romanized(0)), zero);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final still in [true, false]) {
    testWidgets(
      'backing vocals before the origin keep the lead (still: $still)',
      (tester) async {
        final panel = _narrowPanel(tester, start: 32, still: still);
        panel.lyrics.value = _shortLines(backing: const {30, 31});
        await tester.pumpWidget(panel.page);
        await tester.pumpAndSettle();
        for (final i in [29, 30, 31]) {
          panel.seek.value = Duration(seconds: i * 3);
          await tester.pumpAndSettle();
          expect(
            tester.getCenter(_shortRow(29)).dy,
            closeTo(400, 2),
            reason: 'singing $i',
          );
        }
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  group('Material lyric focus', () {
    testWidgets('releasing a seek in a short intro shows the first line', (
      tester,
    ) async {
      final panel = _narrowPanel(tester, start: 44);
      panel.lyrics.value = _shortLines(introSeconds: 1);
      await tester.pumpWidget(panel.page);
      await tester.pumpAndSettle();
      expect(_shortRow(0), findsNothing);

      // The player confirms the seek before the new list has laid out.
      panel.seek.value = Duration.zero;
      await tester.pump();
      panel.seek.value = null;
      await tester.pumpAndSettle();
      expect(_shortRow(0), findsOneWidget);
      expect(tester.getCenter(_shortRow(0)).dy, closeTo(400, 12));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('reducing motion clears fading word sweeps immediately', (
      tester,
    ) async {
      final panel = _narrowPanel(tester, still: false);
      panel.lyrics.value = _shortLines(wordSynced: true);
      await tester.pumpWidget(panel.page);
      await tester.pumpAndSettle();
      Finder sweep(int index) => find.descendant(
        of: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == 'Line $index',
        ),
        matching: find.byType(CustomPaint),
      );
      expect(sweep(0), findsOneWidget);
      panel.seek.value = const Duration(seconds: 3);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(sweep(0), findsOneWidget);
      expect(sweep(1), findsOneWidget);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      await tester.pump();
      expect(sweep(0), findsNothing);
      expect(sweep(1), findsOneWidget);
      panel.seek.value = const Duration(seconds: 6);
      await tester.pump();
      expect(sweep(1), findsNothing);
      expect(sweep(2), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a newly built word sweep uses the last paused position', (
      tester,
    ) async {
      final playback = StreamController<PlaybackState>.broadcast(sync: true);
      addTearDown(playback.close);
      final panel = _narrowPanel(tester, playback: playback.stream);
      panel.lyrics.value = _shortLines(wordSynced: true);
      panel.seek.value = null;
      await tester.pumpWidget(panel.page);
      await tester.pumpAndSettle();
      playback.add(_pausedAt(const Duration(seconds: 120)));
      await tester.pump();
      // A more precise report arrives for the same line before it mounts.
      const latest = Duration(milliseconds: 121500);
      playback.add(_pausedAt(latest));
      await tester.pumpAndSettle();
      final sweep = find.descendant(
        of: find.byWidgetPredicate(
          (widget) =>
              widget is Semantics && widget.properties.label == 'Line 40',
        ),
        matching: find.byType(CustomPaint),
      );
      final painter = tester.widget<CustomPaint>(sweep).painter!;
      // Read the clock already supplied to the word painter.
      // ignore: avoid_dynamic_calls
      final position = (painter as dynamic).currentPosition() as Duration;
      expect(position, latest);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a hidden song change releases the previous manual scroll', (
      tester,
    ) async {
      final playback = StreamController<PlaybackState>.broadcast(sync: true);
      final song = ValueNotifier('first|');
      addTearDown(playback.close);
      addTearDown(song.dispose);
      final panel = _narrowPanel(
        tester,
        playback: playback.stream,
        songKey: song,
      );
      panel.seek.value = null;
      await tester.pumpWidget(panel.page);
      playback.add(_pausedAt(const Duration(seconds: 180)));
      await tester.pumpAndSettle();
      final before = tester.getCenter(_romanized(60)).dy;
      await tester.dragFrom(const Offset(180, 380), const Offset(0, 110));
      await tester.pumpAndSettle();
      expect(tester.getCenter(_romanized(60)).dy, greaterThan(before));
      panel.visible.value = false;
      await tester.pump();
      song.value = 'second|';
      panel.lyrics.value = _tallLines(count: 8);
      playback.add(_pausedAt(const Duration(seconds: 14)));
      await tester.pump();
      panel.visible.value = true;
      await tester.pumpAndSettle();
      // No four-second wait for the first song's drag to expire.
      try {
        expect(_romanized(4), findsOneWidget);
        expect(tester.getCenter(_lyricRow(_romanized(4))).dy, closeTo(400, 2));
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('a delayed echo stays above the centred current lead', (
      tester,
    ) async {
      final panel = _narrowPanel(tester, start: 29);
      panel.lyrics.value = _shortLines(
        backing: const {31},
        vocalGroups: const {29: 1, 30: 2, 31: 1},
      );
      await tester.pumpWidget(panel.page);
      await tester.pumpAndSettle();
      panel.seek.value = const Duration(seconds: 90);
      await tester.pumpAndSettle();
      expect(tester.getCenter(_shortRow(30)).dy, closeTo(400, 2));
      expect(_shortRow(31), findsOneWidget);
      panel.seek.value = const Duration(seconds: 93);
      await tester.pumpAndSettle();
      final lead = tester.getCenter(_shortRow(30)).dy;
      expect(tester.getCenter(_shortRow(31)).dy, lessThan(lead));
      expect(lead, closeTo(400, 2));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('scrolling to the end keeps the final lyric below the bar', (
      tester,
    ) async {
      final panel = _narrowPanel(tester, start: 44);
      panel.lyrics.value = _shortLines();
      await tester.pumpWidget(
        LyricsRoomAbove(
          height: 120,
          fade: (clear: 84, whole: 120),
          child: panel.page,
        ),
      );
      await tester.pumpAndSettle();
      await tester.dragFrom(const Offset(170, 650), const Offset(0, -580));
      await tester.pumpAndSettle();
      final last = tester.getRect(_shortRow(44));
      await tester.pumpWidget(const SizedBox.shrink());
      expect(last.top, greaterThanOrEqualTo(120));
      expect(last.bottom, lessThanOrEqualTo(800));
    });

    testWidgets('scroll semantics announce the first visible lyric', (
      tester,
    ) async {
      final panel = _narrowPanel(tester, start: 44);
      panel.lyrics.value = _shortLines();
      await tester.pumpWidget(panel.page);
      await tester.pumpAndSettle();
      final count = panel.lyrics.value.lines.length;
      final scroll = find.semantics
          .byPredicate((node) => node.scrollChildCount == count)
          .evaluate()
          .single;
      final visible = <int>[];
      scroll.visitChildren((child) {
        final index = child.indexInParent;
        if (index != null && !child.flagsCollection.isHidden) {
          visible.add(index);
        }
        return true;
      });
      visible.sort();
      expect(visible.length, greaterThan(1));
      expect(visible.last, count - 1);
      expect(scroll.scrollIndex, visible.first);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('another frame listener cannot skip the final alignment', (
      tester,
    ) async {
      final panel = _narrowPanel(tester);
      await tester.pumpWidget(panel.page);
      await tester.pumpAndSettle();
      panel.seek.value = const Duration(seconds: 180);
      // A different widget is already waiting for the old list's frame.
      final currentFrame = WidgetsBinding.instance.endOfFrame;
      await tester.pump();
      await currentFrame;
      await tester.pumpAndSettle();
      expect(tester.getCenter(_lyricRow(_romanized(60))).dy, closeTo(400, 2));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('Material lyric viewport', () {
    testWidgets('a seek past an opening echo centres the next lead', (
      tester,
    ) async {
      final panel = _narrowPanel(tester, start: 28, still: false);
      panel.lyrics.value = _shortLines(backing: const {30});
      await tester.pumpWidget(panel.page);
      await tester.pumpAndSettle();
      expect(_shortRow(30), findsNothing);
      panel.seek.value = const Duration(seconds: 93);
      await tester.pumpAndSettle();
      expect(_shortRow(30), findsOneWidget);
      expect(tester.getCenter(_shortRow(31)).dy, closeTo(400, 2));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('retiming across the intro keeps the final line in place', (
      tester,
    ) async {
      final panel = _narrowPanel(tester, start: 45);
      panel.lyrics.value = _shortLines(introSeconds: 3);
      await tester.pumpWidget(panel.page);
      await tester.pumpAndSettle();
      await tester.dragFrom(const Offset(180, 380), const Offset(0, 110));
      await tester.pumpAndSettle();
      final before = tester.getCenter(_shortRow(44));
      expect(before.dy, greaterThan(400));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SyncedLyricsView)),
        listen: false,
      );
      try {
        // This removes and restores a hidden countdown at the start.
        for (final value in [-100, 0]) {
          await container
              .read(themeProvider.notifier)
              .setLyricsOffsetMs(value, persist: false);
          await tester.pumpAndSettle();
          expect(_shortRow(44), findsOneWidget);
          expect(tester.getCenter(_shortRow(44)), before);
        }
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('a remote and a screen reader can reveal nearby lyrics', (
      tester,
    ) async {
      final panel = _narrowPanel(tester, start: 30);
      panel.lyrics.value = _shortLines();
      await tester.pumpWidget(panel.page);
      await tester.pumpAndSettle();
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      final start = position.pixels;
      final rows = find.byType(LyricEdgeFade, skipOffstage: false);
      final below = rows.evaluate().firstWhere((element) {
        final box = element.findRenderObject()! as RenderBox;
        return box.localToGlobal(Offset.zero).dy >= 800;
      });
      final target = below.findRenderObject()! as RenderBox;
      double bottom() => target.localToGlobal(Offset(0, target.size.height)).dy;
      await Scrollable.ensureVisible(
        below,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
      await tester.pumpAndSettle();
      expect(bottom(), closeTo(800, 1));
      position.jumpTo(start);
      await tester.pumpAndSettle();
      expect(bottom(), greaterThan(800));
      target.showOnScreen();
      await tester.pumpAndSettle();
      expect(bottom(), closeTo(800, 1));

      // Earlier lyrics grow in the opposite direction.
      final above = rows.evaluate().firstWhere((element) {
        final box = element.findRenderObject()! as RenderBox;
        return box.localToGlobal(Offset(0, box.size.height)).dy <= 0;
      });
      await Scrollable.ensureVisible(
        above,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
      await tester.pumpAndSettle();
      final earlier = above.findRenderObject()! as RenderBox;
      expect(earlier.localToGlobal(Offset.zero).dy, closeTo(0, 1));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('an incoming translation keeps a held drag alive', (
      tester,
    ) async {
      final panel = _narrowPanel(
        tester,
        start: 320,
        count: 800,
        showTranslation: true,
      );
      await tester.pumpWidget(panel.page);
      await tester.pumpAndSettle();
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      final finger = await tester.startGesture(const Offset(180, 380));
      await finger.moveBy(const Offset(0, -24));
      await tester.pump();
      await finger.moveBy(const Offset(0, -80));
      await tester.pump();
      final held = position.pixels;
      try {
        panel.lyrics.value = _tallLines(count: 800, translated: true);
        await tester.pump();
        expect(find.text('Translation 320', findRichText: true), findsOne);
        expect(position.pixels, closeTo(held, .01));
        await tester.pump(const Duration(seconds: 5));
        await tester.pump();
        await finger.moveBy(const Offset(0, -32));
        await tester.pump();
        expect(position.pixels, closeTo(held + 32, .01));
      } finally {
        await finger.up();
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });
  });

  testWidgets('a short seek through tall lyrics corrects at the destination', (
    tester,
  ) async {
    final panel = _narrowPanel(tester, count: 800);
    await tester.pumpWidget(panel.page);
    await tester.pumpAndSettle();
    for (final index in [20, 0, 520, 500, 530, 510, 4]) {
      panel.seek.value = Duration(seconds: index * 3);
      final frames = await tester.pumpAndSettle(
        const Duration(milliseconds: 16),
      );
      expect(frames, lessThanOrEqualTo(6), reason: 'reaching row $index');
      expect(
        tester.getCenter(_romanized(index)).dy,
        inInclusiveRange(400, 560),
      );
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('both sides of a far seek keep lyric order, input and credits', (
    tester,
  ) async {
    LyricLine? held;
    final panel = _narrowPanel(
      tester,
      start: 320,
      count: 800,
      still: false,
      credits: true,
      onHold: (line) => held = line,
    );
    await tester.pumpWidget(panel.page);
    await tester.pumpAndSettle();
    int spokenIndex(Finder text) => tester
        .widget<IndexedSemantics>(
          find
              .ancestor(of: text, matching: find.byType(IndexedSemantics))
              .first,
        )
        .index;
    for (final i in [319, 320, 321]) {
      expect(spokenIndex(_romanized(i)), i);
      expect(
        tester.getCenter(_romanized(i)).dy.compareTo(400),
        i < 320 ? -1 : 1,
      );
    }
    final before = tester.getCenter(_romanized(320));
    await tester.dragFrom(const Offset(180, 200), const Offset(0, 310));
    await tester.pumpAndSettle();
    expect(tester.getCenter(_romanized(320)).dy, greaterThan(before.dy));
    final previous = _romanized(319);
    expect(tester.getCenter(previous).dy, inInclusiveRange(200, 700));
    await tester.longPress(previous);
    expect(held?.time, const Duration(seconds: 319 * 3));
    panel.seek.value = const Duration(seconds: 799 * 3);
    await tester.pumpAndSettle();
    expect(tester.getCenter(_romanized(799)).dy, inInclusiveRange(400, 560));
    expect(spokenIndex(find.textContaining('Fixture writer')), 800);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a new seek or song supersedes a pending lyrics jump', (
    tester,
  ) async {
    final panel = _narrowPanel(tester, count: 800, still: false);
    await tester.pumpWidget(panel.page);
    await tester.pumpAndSettle();
    for (final index in [250, 512, 501, 700, 49, 610]) {
      panel.seek.value = Duration(seconds: index * 3);
      await tester.pump(const Duration(milliseconds: 8));
    }
    await tester.pumpAndSettle();
    expect(tester.getCenter(_romanized(610)).dy, inInclusiveRange(400, 560));
    panel.seek.value = const Duration(seconds: 398 * 3);
    await tester.pump();
    panel.lyrics.value = _tallLines(count: 8, seconds: 500);
    await tester.pumpAndSettle();
    expect(tester.getCenter(_romanized(2)).dy, inInclusiveRange(400, 560));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final change in ['another seek', 'new lyrics', 'a hidden panel']) {
    testWidgets('a far Material seek stops after $change', (tester) async {
      final (:page, :seek, :visible, :lyrics) = _narrowPanel(tester);
      await tester.pumpWidget(page);
      await tester.pumpAndSettle();
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      final start = position.pixels;
      // Within the same list, but several screens beyond the estimate.
      seek.value = const Duration(seconds: 61);
      await tester.pump();
      await tester.pump();
      final before = position.pixels;
      expect(before, greaterThan(1000));
      expect(_romanized(20), findsNothing);
      final offsets = <double>[];
      void recordOffset() => offsets.add(position.pixels);
      position.addListener(recordOffset);
      switch (change) {
        case 'another seek':
          seek.value = Duration.zero;
        case 'new lyrics':
          lyrics.value = _tallLines(count: 18, seconds: 200);
        case 'a hidden panel':
          visible.value = false;
      }
      await tester.pumpAndSettle();
      position.removeListener(recordOffset);
      // The old seek must not take even one more step on its way to line 20.
      expect(offsets, everyElement(lessThanOrEqualTo(before)));
      if (!visible.value) {
        expect(position.pixels, before);
        visible.value = true;
        await tester.pumpAndSettle();
      }
      if (change != 'a hidden panel') {
        expect(position.pixels, closeTo(start, 1));
      }
      final line = change == 'a hidden panel' ? 20 : 0;
      expect(tester.getCenter(_romanized(line)).dy, inInclusiveRange(400, 560));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  group('playback past a countdown', () {
    late StreamController<PlaybackState> playback;
    late DateTime now;

    // Line 0 follows a 4 s intro, line 30 a 6 s gap. Each lasts 2 s, but
    // line 30 gives way to line 31 while the countdown is still closing.
    Duration startOf(int line) =>
        Duration(milliseconds: 4000 + line * 2000 + (line < 30 ? 0 : 6000));
    final lyrics = ParsedLyrics(
      synced: true,
      wordSynced: false,
      plainText: '',
      lines: [
        for (var line = 0; line < 45; line++)
          LyricLine(
            time: startOf(line) - Duration(milliseconds: line == 31 ? 1800 : 0),
            end:
                startOf(line) + Duration(milliseconds: line == 30 ? 200 : 2000),
            text: 'Line $line',
          ),
      ],
    );

    Future<void> openAt(
      WidgetTester tester,
      MaterialMotionTier tier,
      Duration position,
    ) async {
      now = DateTime(2026);
      playback = StreamController<PlaybackState>.broadcast();
      addTearDown(playback.close);
      final panel = _narrowPanel(
        tester,
        still: false,
        playback: playback.stream,
      );
      panel.lyrics.value = lyrics;
      panel.seek.value = null;
      await tester.pumpWidget(
        MaterialMotionScope(tier: tier, child: panel.page),
      );
      playback.add(
        PlaybackState(
          playing: true,
          processingState: AudioProcessingState.ready,
          updatePosition: position,
          updateTime: now,
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    Future<void> play(WidgetTester tester, Duration time) async {
      now = now.add(time);
      await tester.pump(time);
    }

    double centre(WidgetTester tester, int line) =>
        tester.getCenter(find.text('Line $line')).dy;

    for (final tier in [MaterialMotionTier.low, MaterialMotionTier.flagship]) {
      for (final (name, line, opened) in [
        ('an intro', 0, Duration.zero),
        ('a gap', 30, startOf(30) - const Duration(seconds: 9)),
        (
          'a gap the view opened in',
          30,
          startOf(30) - const Duration(seconds: 3),
        ),
      ]) {
        testWidgets('the line after $name glides into place (${tier.name})', (
          tester,
        ) async {
          await withClock(Clock(() => now), () async {
            await openAt(tester, tier, opened);
            const frame = Duration(milliseconds: 16);
            // Up to just before the line, with the countdown at rest.
            await play(
              tester,
              startOf(line) - opened - const Duration(milliseconds: 1000),
            );
            for (var i = 0; i < 56; i++) {
              await play(tester, frame);
            }
            final list = tester.state(find.byType(Scrollable));
            final row = tester.element(find.text('Line $line'));
            final places = [centre(tester, line)];
            expect(places.first, greaterThan(420));
            var moved = 0;
            final frames = line == 0 ? 60 : 16;
            // Line 30 is short, so the view hurries to it.
            final fastest = line == 0 ? 8 : 8 / 0.65;
            for (var i = 0; i < frames; i++) {
              await play(tester, frame);
              places.add(centre(tester, line));
              final step = places[i] - places[i + 1];
              expect(step, inInclusiveRange(-0.5, fastest), reason: 'frame $i');
              if (step > 0.05) moved++;
            }
            expect(moved, greaterThan(8));
            expect(tester.state(find.byType(Scrollable)), same(list));
            expect(tester.element(find.text('Line $line')), same(row));
            if (line == 0) {
              final landed = places.last;
              expect(landed, closeTo(400, 12));
              await tester.pump(const Duration(milliseconds: 600));
              expect(centre(tester, line), landed);
            } else {
              // The next line is due before the countdown has closed.
              var last = centre(tester, 31);
              for (var i = 0; i < 60; i++) {
                await play(tester, frame);
                final next = centre(tester, 31);
                // Between the frame that changes the line and the one that
                // hands its rows over, they read a little further along.
                expect(last - next, inInclusiveRange(-1.5, 12));
                last = next;
              }
              expect(last, closeTo(400, 1));
              expect(tester.state(find.byType(Scrollable)), same(list));
            }
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox.shrink());
          });
        });
      }
    }

    testWidgets('a seek out of a gap goes straight to its line', (
      tester,
    ) async {
      await withClock(Clock(() => now), () async {
        final gap = startOf(30) - const Duration(seconds: 3);
        await openAt(tester, MaterialMotionTier.flagship, gap);
        await play(tester, const Duration(seconds: 1));
        playback.add(
          PlaybackState(
            processingState: AudioProcessingState.ready,
            updatePosition: startOf(34),
          ),
        );
        await tester.pump();
        await tester.pump();
        await tester.pump();
        expect(centre(tester, 34), closeTo(400, 1));
        await tester.pumpAndSettle();
        expect(centre(tester, 34), closeTo(400, 1));
        await tester.pumpWidget(const SizedBox.shrink());
      });
    });

    testWidgets('a line eases its size on a low tier too', (tester) async {
      await withClock(Clock(() => now), () async {
        await openAt(tester, MaterialMotionTier.low, startOf(5));
        await play(tester, const Duration(seconds: 1));
        final full = tester.getRect(find.text('Line 5')).width;
        final rest = tester.getRect(find.text('Line 6')).width;
        expect(rest, closeTo(full * 0.96, 0.5));
        await play(tester, const Duration(milliseconds: 1000));
        await play(tester, const Duration(milliseconds: 60));
        final easing = tester.getRect(find.text('Line 6')).width;
        expect(easing, inExclusiveRange(rest + 0.2, full - 0.2));
        await play(tester, const Duration(milliseconds: 600));
        expect(tester.getRect(find.text('Line 6')).width, closeTo(full, 0.01));
        await tester.pumpWidget(const SizedBox.shrink());
      });
    });
  });

  testWidgets('Material offscreen seek resumes line progression', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2424);
    tester.view.devicePixelRatio = 2.625;
    tester.view.padding = const FakeViewPadding(top: 142, bottom: 63);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    final font = FontLoader('Google Sans Flex')
      ..addFont(rootBundle.load('assets/fonts/GoogleSansFlex.ttf'));
    await font.load();
    // The new font is announced on a real event-loop turn. Take it now, or
    // it lands after the test and relays out the binding's closing message.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    final playback = StreamController<PlaybackState>.broadcast();
    final seek = ValueNotifier<Duration?>(null);
    addTearDown(playback.close);
    addTearDown(seek.dispose);
    final theme = AppTheme.dark();
    final lyrics = ParsedLyrics(
      synced: true,
      wordSynced: true,
      plainText: '',
      lines: List.generate(200, (index) {
        final words = ['Fixture ', 'line ', '$index ', 'flows ', 'on'];
        return LyricLine(
          time: Duration(seconds: index * 2),
          end: Duration(seconds: (index + 1) * 2),
          text: words.join(),
          words: [
            for (var word = 0; word < words.length; word++)
              LyricWord(
                time: Duration(milliseconds: index * 2000 + word * 400),
                end: Duration(milliseconds: index * 2000 + (word + 1) * 400),
                text: words[word],
              ),
          ],
        );
      }),
    );
    void report(int milliseconds, {bool playing = false}) => playback.add(
      PlaybackState(
        playing: playing,
        processingState: AudioProcessingState.ready,
        updatePosition: Duration(milliseconds: milliseconds),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackStateProvider.overrideWith((ref) => playback.stream),
          musicPlayerControllerProvider.overrideWith(
            (ref) => throw StateError('Unexpected audio access'),
          ),
        ],
        child: MaterialApp(
          theme: theme,
          home: Scaffold(
            body: SafeArea(
              child: SyncedLyricsView(
                lyrics: lyrics,
                seekPreview: seek,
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
    await tester.pump(const Duration(milliseconds: 100));
    report(40000);
    seek.value = const Duration(seconds: 40);
    report(40000);
    for (var i = 0; i < 31; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    seek.value = null;
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    final before = position.pixels;
    Finder highlighted(int line) => find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          widget.properties.label == lyrics.lines[line].text,
    );
    expect(highlighted(20), findsOneWidget);
    expect(
      tester.getCenter(highlighted(20)).dy,
      closeTo(tester.getCenter(find.byType(ListView)).dy, 1),
    );
    for (var i = 0; i < 13; i++) {
      report(40000 + i * 200, playing: true);
      for (var frame = 0; frame < 12; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }
    expect(highlighted(21), findsOneWidget);
    expect(position.pixels, greaterThan(before + 20));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
