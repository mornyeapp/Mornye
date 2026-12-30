import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show RenderSliverVariedExtentList;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/widgets/lyric_blur.dart';
import 'package:mornye/widgets/lyric_scroll_motion.dart';
import 'package:mornye/widgets/lyric_supplement_transition.dart';
import 'package:mornye/widgets/player_lyrics.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<
  ({
    ValueNotifier<Duration?> preview,
    void Function(int) report,
    ScrollPosition scroll,
  })
>
_lyricLines(
  WidgetTester tester, {
  bool mornye = false,
  bool backing = false,
  int count = 40,
  bool? liquid,
}) async {
  tester.view.physicalSize = const Size(412, 892);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final playback = StreamController<PlaybackState>.broadcast();
  final preview = ValueNotifier<Duration?>(null);
  addTearDown(playback.close);
  addTearDown(preview.dispose);
  final theme = mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        playbackStateProvider.overrideWith((ref) => playback.stream),
        if (liquid != null) mornyeLiquidGlassProvider.overrideWithValue(liquid),
      ],
      child: MaterialApp(
        theme: theme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SyncedLyricsView(
            lyrics: ParsedLyrics(
              synced: true,
              wordSynced: false,
              plainText: '',
              lines: [
                for (var i = 0; i < count; i++) ...[
                  LyricLine(
                    time: Duration(seconds: i),
                    text: 'Line $i',
                  ),
                  if (backing)
                    LyricLine(
                      time: Duration(milliseconds: i * 1000 + 200),
                      end: Duration(milliseconds: i * 1000 + 750),
                      text: 'Response $i',
                      isBackground: true,
                    ),
                ],
              ],
            ),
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
  void report(int line) => playback.add(
    PlaybackState(
      processingState: AudioProcessingState.ready,
      updatePosition: Duration(seconds: line),
    ),
  );
  report(8);
  await tester.pumpAndSettle();
  final scroll = tester.state<ScrollableState>(find.byType(Scrollable));
  return (preview: preview, report: report, scroll: scroll.position);
}

void main() {
  tearDown(() => debugDesktopPlatformOverride = null);

  testWidgets('Material lyric scrubbing follows a new line every frame', (
    tester,
  ) async {
    final panel = await _lyricLines(tester);
    final scroll = panel.scroll;
    final center = tester.getCenter(find.text('Line 8')).dy;
    final step = tester.getCenter(find.text('Line 9')).dy - center;
    final start = scroll.pixels;
    var previous = start;
    for (var i = 9; i <= 15; i++) {
      panel.preview.value = Duration(seconds: i);
      // One new slider position per frame, without a spare tick in between.
      await tester.pump(const Duration(milliseconds: 16));
      expect(scroll.pixels, greaterThanOrEqualTo(previous));
      previous = scroll.pixels;
    }
    expect(
      scroll.pixels,
      greaterThan(start + step),
      reason: 'The lyrics must move before the finger stops',
    );
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('Line 15')).dy, closeTo(center, 0.5));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final direction in [1, -1]) {
    final way = direction == 1 ? 'forward' : 'backward';
    testWidgets('Material lyric scrubbing at 120 Hz moves $way beyond cache', (
      tester,
    ) async {
      final panel = await _lyricLines(tester);
      final center = tester.getCenter(find.text('Line 8')).dy;
      final start = direction == 1 ? 8 : 35;
      panel.preview.value = Duration(seconds: start);
      await tester.pumpAndSettle();
      var outsideCache = false;
      var line = start;
      for (var i = 0; i < 9; i++) {
        line += 3 * direction;
        outsideCache |= find.text('Line $line').evaluate().isEmpty;
        final before = panel.scroll.pixels;
        panel.preview.value = Duration(seconds: line);
        await tester.pump(const Duration(microseconds: 8333));
        if (i == 0) continue;
        expect(
          (panel.scroll.pixels - before) * direction,
          greaterThan(0),
          reason: 'The list stopped on the way to line $line',
        );
      }
      expect(outsideCache, isTrue);
      await tester.pumpAndSettle();
      expect(
        tester.getCenter(find.text('Line $line')).dy,
        closeTo(center, 0.5),
      );
      // A last seek may still be waiting for the next frame on dismissal.
      panel.preview.value = Duration(seconds: start);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  }

  for (final (hz, backing) in [(60, false), (120, false), (120, true)]) {
    testWidgets(
      'a moving lyric preview reverses at $hz Hz in Cupertino (backing: $backing)',
      (tester) async {
        tester.view.display.refreshRate = hz.toDouble();
        addTearDown(tester.view.display.resetRefreshRate);
        final frame = Duration(microseconds: (1000000 / hz).round());
        final panel = await _lyricLines(tester, mornye: true, backing: backing);
        final scroll = panel.scroll;
        final start = scroll.pixels;
        final focus = tester.getTopLeft(find.text('Line 8')).dy;
        for (final direction in [1, -1]) {
          for (var i = 0; i < 10; i++) {
            final line = direction > 0 ? 10 + i * 3 : 10 - i;
            final previous = scroll.pixels;
            panel.preview.value = Duration(seconds: line);
            await tester.pump(frame);
            // The frame already in progress can finish in the old direction.
            if (i == 0) continue;
            expect(
              (scroll.pixels - previous) * direction,
              greaterThan(0),
              reason: 'The list froze while moving to line $line',
            );
          }
        }
        await tester.pumpAndSettle();
        expect(scroll.pixels, lessThan(start));
        expect(tester.getTopLeft(find.text('Line 1')).dy, closeTo(focus, .5));
        panel.preview.value = const Duration(seconds: 8);
        await tester.pumpAndSettle();
        expect(scroll.pixels, closeTo(start, .5));
        expect(tester.getTopLeft(find.text('Line 8')).dy, closeTo(focus, .5));
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('a far lyric preview reaches the last lead as backing opens', (
    tester,
  ) async {
    final panel = await _lyricLines(tester, mornye: true, backing: true);
    final focus = tester.getTopLeft(find.text('Line 8')).dy;
    for (final target in [39, 0, 38, 1]) {
      panel.preview.value = Duration(seconds: target);
      await tester.pump();
      for (var i = 0; i < 20; i++) {
        final before = panel.scroll.pixels;
        await tester.pump(const Duration(microseconds: 8333));
        expect(
          panel.scroll.pixels,
          target > 1 ? greaterThan(before) : lessThan(before),
          reason: 'Moving to $target at frame $i',
        );
      }
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('Line $target')).dy,
        closeTo(focus, .5),
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a drag takes over a lyric preview while backing unfolds', (
    tester,
  ) async {
    final panel = await _lyricLines(tester, mornye: true, backing: true);
    final focus = tester.getTopLeft(find.text('Line 8')).dy;
    panel.preview.value = const Duration(seconds: 39);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    final at = tester.getCenter(find.byType(Scrollable));
    final drag = await tester.startGesture(at);
    await drag.moveBy(const Offset(0, -36));
    await tester.pump();
    await drag.moveBy(const Offset(0, -36));
    await tester.pump();
    // Track a real row next to the finger as the total scroll range grows.
    final finger = at.dy - 72;
    final anchor = Iterable.generate(40, (i) => find.text('Line $i'))
        .where((line) => line.evaluate().isNotEmpty)
        .reduce(
          (a, b) =>
              (tester.getCenter(a).dy - finger).abs() <
                  (tester.getCenter(b).dy - finger).abs()
              ? a
              : b,
        );
    final held = tester.getTopLeft(anchor).dy;
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.getTopLeft(anchor).dy, closeTo(held, .5));
    await drag.moveBy(const Offset(0, 24));
    await tester.pump();
    expect(tester.getTopLeft(anchor).dy, closeTo(held + 24, .5));
    await drag.up();
    panel.preview.value = const Duration(seconds: 6);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Line 6')).dy, closeTo(focus, .5));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a long opening scrub stays on the last lead as rows measure', (
    tester,
  ) async {
    final panel = await _lyricLines(
      tester,
      mornye: true,
      backing: true,
      count: 480,
    );
    final focus = tester.getTopLeft(find.text('Line 8')).dy;
    panel.preview.value = const Duration(seconds: 479);
    await tester.pump();
    for (var frame = 0; frame < 100; frame++) {
      await tester.pump(const Duration(microseconds: 8333));
      if (frame > 55) {
        expect(
          tester.getTopLeft(find.text('Line 479')).dy,
          closeTo(focus, .5),
          reason: 'The focus moved at frame $frame',
        );
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('scrubbing keeps only the unchanged lyric snapshots', (
    tester,
  ) async {
    final panel = await _lyricLines(tester, mornye: true, liquid: true);
    RenderLyricBlurSnapshot cache(int line) => tester.renderObject(
      find.ancestor(
        of: find.text('Line $line'),
        matching: find.byElementPredicate(
          (element) =>
              element is RenderObjectElement &&
              element.renderObject is RenderLyricBlurSnapshot,
        ),
      ),
    );
    final distant = cache(15).debugSnapshot!;
    final approaching = cache(10).debugSnapshot!;
    panel.preview.value = const Duration(seconds: 9);
    await tester.pump();
    // The first tick still shows the old sigma at the original position.
    expect(cache(10).debugSnapshot, same(approaching));
    await tester.pump(const Duration(milliseconds: 40));
    expect(cache(15).debugSnapshot, same(distant));
    expect(cache(15).sigma, 4.8);
    expect(approaching.debugDisposed, isTrue);
    expect(cache(10).debugSnapshot, isNull);
    panel.report(10);
    panel.preview.value = const Duration(seconds: 10);
    await tester.pump();
    panel.preview.value = null;
    await tester.pumpAndSettle();
    expect(cache(15).debugSnapshot, same(distant));
    expect(cache(10).debugSnapshot, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(distant.debugDisposed, isTrue);
  });

  testWidgets('moving lyrics keep their blur and cache it again when still', (
    tester,
  ) async {
    final panel = await _lyricLines(tester, mornye: true, liquid: true);
    final layer = find.ancestor(
      of: find.text('Line 11'),
      matching: find.byType(LyricBlur),
    );
    LyricBlur blur() => tester.widget<LyricBlur>(layer);
    final cache = find.ancestor(
      of: find.text('Line 11'),
      matching: find.byElementPredicate(
        (element) =>
            element is RenderObjectElement &&
            element.renderObject is RenderLyricBlurSnapshot,
      ),
    );
    bool cached() =>
        tester.renderObject<RenderLyricBlurSnapshot>(cache).debugSnapshot !=
        null;
    expect(blur().sigma, 4.8);
    expect(cached(), isTrue);
    panel.preview.value = const Duration(seconds: 9);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(blur().sigma, inExclusiveRange(3.6, 4.8));
    expect(blur().settled, isFalse);
    expect(cached(), isFalse);
    panel.report(10);
    panel.preview.value = const Duration(seconds: 10);
    await tester.pump();
    panel.preview.value = null;
    await tester.pumpAndSettle();
    expect(blur().sigma, 2.4);
    expect(blur().settled, isTrue);
    expect(cached(), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final mornye in [false, true]) {
    final style = mornye ? 'Cupertino' : 'Material';
    testWidgets('$style reuses resting text across slider previews', (
      tester,
    ) async {
      final panel = await _lyricLines(tester, mornye: mornye);
      panel.preview.value = const Duration(seconds: 9);
      await tester.pump();
      final before = tester.getTopLeft(find.text('Line 15')).dy;
      var builds = 0;
      final prior = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        prior?.call(element, builtOnce);
        if (element.widget case Text(data: 'Line 15')) builds++;
      };
      try {
        for (final line in [10, 11, 12, 11, 10, 9, 8, 9, 10, 11]) {
          panel.preview.value = Duration(seconds: line);
          await tester.pump(const Duration(microseconds: 8333));
        }
      } finally {
        debugOnRebuildDirtyWidget = prior;
      }
      expect(tester.getTopLeft(find.text('Line 15')).dy, lessThan(before));
      expect(builds, 0);
      panel.preview.value = const Duration(seconds: 15);
      await tester.pumpAndSettle();
      final label = find.text('Line 15');
      final opacity = find
          .ancestor(of: label, matching: find.byType(AnimatedOpacity))
          .first;
      expect(tester.widget<AnimatedOpacity>(opacity).opacity, 1);
      panel.preview.value = const Duration(seconds: 14);
      await tester.pumpAndSettle();
      expect(tester.widget<AnimatedOpacity>(opacity).opacity, lessThan(1));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('$style leaves a manual lyric drag alone when motion stops', (
      tester,
    ) async {
      final panel = await _lyricLines(tester, mornye: mornye);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(Scrollable)),
      );
      await gesture.moveBy(const Offset(0, -48));
      await tester.pump();
      await gesture.moveBy(const Offset(0, -64));
      await tester.pump();
      final held = panel.scroll.pixels;
      final dispatcher = tester.binding.platformDispatcher;
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      dispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(panel.scroll.pixels, closeTo(held, .5));
      await gesture.moveBy(const Offset(0, 24));
      await tester.pump();
      expect(panel.scroll.pixels, closeTo(held - 24, .5));
      await gesture.up();
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('$style respects the Lyrics switch during a seek', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final panel = await _lyricLines(tester, mornye: mornye);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SyncedLyricsView)),
        listen: false,
      );
      final settings = container.read(settingsProvider.notifier);
      final focus = tester.getTopLeft(find.text('Line 8')).dy;
      panel.preview.value = const Duration(seconds: 12);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      settings
        ..setAnimationChoice(AnimationChoice.custom)
        ..setAnimationsIn(MotionArea.lyrics, false);
      await tester.pump();
      await tester.pump();
      expect(tester.getTopLeft(find.text('Line 12')).dy, closeTo(focus, .5));
      panel.preview.value = const Duration(seconds: 9);
      await tester.pump();
      await tester.pump();
      expect(tester.getTopLeft(find.text('Line 9')).dy, closeTo(focus, .5));
      settings.setAnimationChoice(AnimationChoice.automatic);
      await tester.pump();
      panel.preview.value = const Duration(seconds: 12);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      expect(
        tester.getTopLeft(find.text('Line 12')).dy,
        greaterThan(focus + 1),
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Line 12')).dy, closeTo(focus, .5));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('$style stops a lyric seek when motion is disabled', (
      tester,
    ) async {
      final panel = await _lyricLines(tester, mornye: mornye);
      final focus = tester.getTopLeft(find.text('Line 8')).dy;
      panel.preview.value = const Duration(seconds: 12);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      final dispatcher = tester.binding.platformDispatcher;
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      dispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      await tester.pump();
      await tester.pump();
      final stopped = panel.scroll.pixels;
      expect(tester.getTopLeft(find.text('Line 12')).dy, closeTo(focus, .5));
      await tester.pumpAndSettle();
      expect(panel.scroll.pixels, closeTo(stopped, .01));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('Material follows a continuous preview past opening echoes', (
    tester,
  ) async {
    final panel = await _lyricLines(tester, backing: true);
    final center = tester.getCenter(find.text('Line 8')).dy;
    for (final direction in [1, -1]) {
      var previous = 0.0;
      for (var i = 0; i < 10; i++) {
        final target = direction > 0 ? 9 + i : 10 - i;
        panel.preview.value = Duration(seconds: target);
        await tester.pump(const Duration(microseconds: 8333));
        final visible = Iterable.generate(
          40,
          (i) => i,
        ).where((i) => find.text('Line $i').evaluate().isNotEmpty);
        double y(int i) => tester.getCenter(find.text('Line $i')).dy;
        final first = visible.firstWhere((i) => y(i) >= center);
        final position =
            first - (y(first) - center) / (y(first) - y(first - 1));
        if (i > 0) {
          expect(
            (position - previous) * direction,
            greaterThan(0),
            reason: 'At $i moving to $target from $previous to $position',
          );
        }
        previous = position;
      }
    }
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('Line 1')).dy, closeTo(center, .5));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Material lyric drag takes over the stagger in place', (
    tester,
  ) async {
    final panel = await _lyricLines(tester);
    panel.report(9);
    // Deliver the stream event before laying out and starting the row clock.
    await tester.idle();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final line = find.text('Line 12');
    final row = find.ancestor(
      of: line,
      matching: find.byType(LyricScrollMotion),
    );
    double stagger() => tester.getCenter(line).dy - tester.getCenter(row).dy;
    final before = stagger();
    expect(before, greaterThan(5));
    final start = panel.scroll.pixels;
    final finger = await tester.startGesture(tester.getCenter(line));
    await finger.moveBy(const Offset(0, -30));
    await finger.moveBy(const Offset(0, -12));
    await tester.pump();
    expect(panel.scroll.pixels, greaterThan(start));
    expect(
      stagger(),
      closeTo(before, 0.01),
      reason: 'Taking the list must not snap a trailing line to its row',
    );
    final held = panel.scroll.pixels;
    await tester.pump(const Duration(seconds: 1));
    expect(stagger(), closeTo(0, 0.01));
    expect(panel.scroll.pixels, held);
    await finger.up();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('the line scroll eases in, arrives on time and never steps back', () {
    final curve = LyricScrollMotion.scrollCurve;
    final total = LyricScrollMotion.scrollDuration.inMilliseconds;
    double at(int milliseconds) => curve.transform(milliseconds / total);
    // The first frames barely move, so a late one cannot show as a jump.
    expect(at(16), lessThan(0.01));
    expect(at(33), lessThan(0.04));
    expect(at(33) - at(16), greaterThan(at(16)));
    expect(at(200), greaterThan(0.7));
    expect(at(300), greaterThan(0.9));
    expect(at(total), 1);
    for (var ms = 1; ms <= total; ms++) {
      expect(at(ms), greaterThanOrEqualTo(at(ms - 1)));
    }
  });

  testWidgets('Mornye lays out only nearby rows late in the lyrics', (
    tester,
  ) async {
    final preview = ValueNotifier<Duration?>(const Duration(seconds: 12));
    addTearDown(preview.dispose);
    final theme = MornyeTheme.build(Brightness.dark);
    final lyrics = ParsedLyrics(
      synced: true,
      wordSynced: false,
      plainText: '',
      lines: List.generate(
        120,
        (index) => LyricLine(
          time: Duration(seconds: index),
          text: 'Line $index',
          translation: index.isEven ? 'Second line' : null,
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: theme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SyncedLyricsView(
              lyrics: lyrics,
              seekPreview: preview,
              colorScheme: theme.colorScheme,
              isActive: true,
              showPronunciation: false,
              showTranslation: true,
              credits: const LyricsCredits(writers: 'Fixture writer'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scroll = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    final sliver = tester.allRenderObjects
        .whereType<RenderSliverVariedExtentList>()
        .single;
    // Compare the indexed offsets with an independent sum, including the
    // transition from the last line to the credits.
    var offset = 0.0;
    for (var row = 0; row <= lyrics.lines.length; row++) {
      final start = sliver.indexToLayoutOffset(0, row);
      expect(start, closeTo(offset, 0.000001));
      if (row > 0) {
        expect(sliver.getMinChildIndexForScrollOffset(start, 0), row - 1);
      }
      expect(sliver.getMaxChildIndexForScrollOffset(start + 0.01, 0), row);
      offset += sliver.itemExtentBuilder(row, sliver.layoutDimensions)!;
    }
    expect(sliver.geometry!.scrollExtent, closeTo(offset, 0.000001));

    Future<int> extentReads(int index) async {
      final line = find.text('Line $index');
      final top = tester.getTopLeft(line).dy;
      final extent = sliver.itemExtentBuilder;
      var reads = 0;
      sliver.itemExtentBuilder = (index, dimensions) {
        reads++;
        return extent(index, dimensions);
      };
      scroll.jumpTo(scroll.pixels + 16);
      await tester.pump();
      sliver.itemExtentBuilder = extent;
      expect(tester.getTopLeft(line).dy, closeTo(top - 16, 0.01));
      return reads;
    }

    final early = await extentReads(12);
    preview.value = const Duration(seconds: 108);
    await tester.pumpAndSettle();
    final late = await extentReads(108);
    expect(early, inInclusiveRange(1, 64));
    expect(late, greaterThan(0));
    expect(late, lessThan(early * 2));
    preview.value = const Duration(seconds: 119);
    await tester.pumpAndSettle();
    expect(find.text('Line 119').hitTestable(), findsOneWidget);
    expect(find.textContaining('Fixture writer').hitTestable(), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';
    testWidgets(
      '$style desktop keeps upcoming rows continuous on fast phrases',
      (tester) async {
        final tier = ValueNotifier(
          mornye ? MaterialMotionTier.low : MaterialMotionTier.mid,
        );
        addTearDown(tier.dispose);
        debugDesktopPlatformOverride = true;
        tester.view.physicalSize = const Size(700, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final playback = StreamController<PlaybackState>.broadcast();
        final preview = ValueNotifier<Duration?>(null);
        addTearDown(playback.close);
        addTearDown(preview.dispose);
        final theme = mornye
            ? MornyeTheme.build(Brightness.dark)
            : AppTheme.dark();
        final lyrics = ParsedLyrics(
          synced: true,
          wordSynced: false,
          plainText: '',
          lines: List.generate(
            40,
            (index) => LyricLine(
              time: Duration(milliseconds: index * 300),
              text: 'Fixture phrase $index',
            ),
          ),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              playbackStateProvider.overrideWith((ref) => playback.stream),
            ],
            child: MaterialApp(
              theme: theme,
              builder: (context, child) => ValueListenableBuilder(
                valueListenable: tier,
                child: child,
                builder: (_, value, child) =>
                    MaterialMotionScope(tier: value, child: child!),
              ),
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
        Future<void> report(int line, {int phaseMilliseconds = 0}) async {
          playback.add(
            PlaybackState(
              processingState: AudioProcessingState.ready,
              updatePosition: Duration(
                milliseconds: line * 300 + phaseMilliseconds,
              ),
            ),
          );
          await tester.pump();
          await tester.pump();
        }

        await report(8);
        await tester.pumpAndSettle();
        double top(int row) =>
            tester.getTopLeft(find.text('Fixture phrase $row')).dy;
        var builds = 0;
        final previous = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (element, builtOnce) {
          previous?.call(element, builtOnce);
          if (element.widget case Text(data: 'Fixture phrase 12')) builds++;
        };
        try {
          await report(9);
          await tester.pump();
        } finally {
          debugOnRebuildDirtyWidget = previous;
        }
        expect(builds, 0);
        await tester.pump(const Duration(milliseconds: 200));
        final stagger = find.ancestor(
          of: find.text('Fixture phrase 12'),
          matching: find.byType(LyricScrollMotion),
        );
        expect(
          top(12) - tester.getTopLeft(stagger).dy,
          greaterThan(1),
          reason: 'Both styles retain the upward stagger between lyric rows',
        );
        final before = top(12);
        await report(9, phaseMilliseconds: 200);
        expect(
          top(12),
          closeTo(before, 0.01),
          reason:
              'Position reports within one phrase must not restart its scroll',
        );
        // A focus change arrives during the preceding row spring. Processing
        // the event without advancing a frame must not teleport upcoming text.
        await report(10);
        expect(top(12), closeTo(before, 0.01));
        await tester.pump(const Duration(milliseconds: 100));
        final during = top(12);
        await report(11);
        expect(top(12), closeTo(during, 0.01));
        await tester.pump(const Duration(milliseconds: 100));
        final upcoming = top(12);
        await report(12);
        expect(
          top(12),
          closeTo(upcoming, 0.01),
          reason:
              'Becoming active must preserve the remaining row displacement',
        );
        await tester.pumpAndSettle();
        if (!mornye) {
          tier.value = MaterialMotionTier.low;
          await tester.pumpAndSettle();
          final start = top(15);
          await report(13);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
          final next = find.ancestor(
            of: find.text('Fixture phrase 15'),
            matching: find.byType(LyricScrollMotion),
          );
          expect(top(15), lessThan(start));
          expect(top(15), closeTo(tester.getTopLeft(next).dy, .01));
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('$style opens a backing row without rebuilding the others', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final playback = StreamController<PlaybackState>.broadcast();
      final preview = ValueNotifier<Duration?>(null);
      addTearDown(playback.close);
      addTearDown(preview.dispose);
      final theme = mornye
          ? MornyeTheme.build(Brightness.dark)
          : AppTheme.dark();
      const lyrics = ParsedLyrics(
        synced: true,
        wordSynced: false,
        plainText: '',
        lines: [
          // Still sung as the lead starts, so the view holds here.
          LyricLine(
            time: Duration.zero,
            end: Duration(milliseconds: 3500),
            text: 'Opening phrase',
          ),
          LyricLine(
            time: Duration(seconds: 1),
            end: Duration(seconds: 4),
            text: 'Lead phrase',
          ),
          LyricLine(
            time: Duration(seconds: 2),
            end: Duration(seconds: 3),
            text: 'Backing phrase',
            isBackground: true,
          ),
          LyricLine(time: Duration(seconds: 5), text: 'Second phrase'),
          LyricLine(time: Duration(seconds: 10), text: 'Third phrase'),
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
      Future<void> report(int milliseconds) async {
        playback.add(
          PlaybackState(
            processingState: AudioProcessingState.ready,
            updatePosition: Duration(milliseconds: milliseconds),
          ),
        );
        await tester.pump();
        await tester.pump();
      }

      await report(100);
      await tester.pumpAndSettle();
      expect(find.text('Backing phrase'), findsNothing);
      Widget row(String text) => tester.widget(
        find.ancestor(
          of: find.text(text),
          matching: find.byType(LyricScrollMotion),
        ),
      );
      double top(String text) => tester.getTopLeft(find.text(text)).dy;

      await report(1000);
      final second = row('Second phrase');
      final third = row('Third phrase');
      final tops = <double>[top('Second phrase')];
      for (var frame = 0; frame < 12; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        tops.add(top('Second phrase'));
        expect(
          row('Second phrase'),
          same(second),
          reason: 'A reveal frame rebuilds only the row that opens',
        );
        expect(row('Third phrase'), same(third));
      }
      expect(find.text('Backing phrase'), findsOneWidget);
      expect(
        tops.last,
        greaterThan(tops.first + 4),
        reason: 'The row below still moves as the backing row opens',
      );
      for (var frame = 1; frame < tops.length; frame++) {
        expect(tops[frame], greaterThanOrEqualTo(tops[frame - 1] - 0.01));
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('$style keeps lines evenly apart around a backing part', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final playback = StreamController<PlaybackState>.broadcast();
      final preview = ValueNotifier<Duration?>(Duration.zero);
      addTearDown(playback.close);
      addTearDown(preview.dispose);
      final theme = mornye
          ? MornyeTheme.build(Brightness.dark)
          : AppTheme.dark();
      const lyrics = ParsedLyrics(
        synced: true,
        wordSynced: false,
        plainText: '',
        lines: [
          LyricLine(time: Duration.zero, text: 'Opening phrase'),
          LyricLine(time: Duration(seconds: 5), text: 'Lead phrase'),
          LyricLine(
            time: Duration(seconds: 7),
            end: Duration(seconds: 8),
            text: 'Backing phrase',
            isBackground: true,
          ),
          LyricLine(time: Duration(seconds: 9), text: 'Second phrase'),
          LyricLine(time: Duration(seconds: 12), text: 'Third phrase'),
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
      await tester.pumpAndSettle();
      Rect place(String text) => tester.getRect(find.text(text));
      double gap(String above, String below) =>
          place(below).top - place(above).bottom;
      double opacity(String text) => tester
          .widget<AnimatedOpacity>(
            find.ancestor(
              of: find.text(text),
              matching: find.byType(AnimatedOpacity),
            ),
          )
          .opacity;

      final usual = gap('Second phrase', 'Third phrase');
      expect(find.text('Backing phrase'), findsNothing);
      expect(gap('Lead phrase', 'Second phrase'), closeTo(usual, 0.5));

      // It opens with its lead, dim until it is sung, and moves nothing then.
      preview.value = const Duration(seconds: 6);
      var opening = 0;
      for (var frame = 0; frame < 60; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        final row = find.byType(LyricBackingTransition);
        if (row.evaluate().isEmpty) continue;
        if (tester.widget<LyricBackingTransition>(row).visibility == 1) break;
        opening++;
        // The whole text shows on every frame, clear of the next line.
        expect(
          find.descendant(of: row, matching: find.byType(ClipRect)),
          findsNothing,
        );
        expect(
          place('Backing phrase').bottom,
          lessThanOrEqualTo(place('Second phrase').top),
          reason: 'frame $frame',
        );
      }
      expect(opening, greaterThan(5));
      await tester.pumpAndSettle();
      expect(find.text('Backing phrase'), findsOneWidget);
      expect(opacity('Lead phrase'), 1);
      expect(opacity('Backing phrase'), lessThan(1));
      expect(gap('Backing phrase', 'Second phrase'), closeTo(usual, 1.5));
      final next = place('Second phrase');
      preview.value = const Duration(milliseconds: 7500);
      await tester.pumpAndSettle();
      expect(opacity('Backing phrase'), 1);
      expect(place('Second phrase').top, closeTo(next.top, 0.01));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('$style keeps its rows when the parent rebuilds unchanged', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final playback = StreamController<PlaybackState>.broadcast();
      final preview = ValueNotifier<Duration?>(null);
      addTearDown(playback.close);
      addTearDown(preview.dispose);
      final theme = mornye
          ? MornyeTheme.build(Brightness.dark)
          : AppTheme.dark();
      var colorScheme = theme.colorScheme;
      var writers = 'Fixture writer';
      late StateSetter rebuildParent;
      const texts = [
        'Fixture phrase 0',
        'Fixture phrase 1',
        'Fixture phrase 2',
        'Fixture phrase 3',
      ];
      final lyrics = ParsedLyrics(
        synced: true,
        wordSynced: false,
        plainText: '',
        lines: [
          for (final (index, text) in texts.indexed)
            LyricLine(
              time: Duration(seconds: index * 5),
              text: text,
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
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuildParent = setState;
                  // A new credits widget and callback on every build, as the
                  // lyrics section passes them.
                  return SyncedLyricsView(
                    lyrics: lyrics,
                    seekPreview: preview,
                    credits: LyricsCredits(writers: writers),
                    colorScheme: colorScheme,
                    isActive: true,
                    showPronunciation: false,
                    showTranslation: false,
                    onLongPressLine: (_) {},
                  );
                },
              ),
            ),
          ),
        ),
      );
      playback.add(
        PlaybackState(
          processingState: AudioProcessingState.ready,
          updatePosition: const Duration(seconds: 6),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pumpAndSettle();

      Map<String, Widget> rows() => {
        for (final text in texts)
          text: tester.widget(
            find.ancestor(
              of: find.text(text),
              matching: find.byType(LyricScrollMotion),
            ),
          ),
      };
      int rebuiltRows(Map<String, Widget> before) {
        final after = rows();
        return texts
            .where((text) => !identical(before[text], after[text]))
            .length;
      }

      double offset() => tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position
          .pixels;
      final before = rows();
      final credits = tester.widget(find.byType(LyricsCredits));
      final scrolled = offset();
      rebuildParent(() {});
      await tester.pump();
      expect(
        rebuiltRows(before),
        0,
        reason: 'An unchanged parent rebuild builds no lyric row',
      );
      expect(tester.widget(find.byType(LyricsCredits)), same(credits));
      expect(offset(), scrolled);
      expect(tester.hasRunningAnimations, isFalse);

      final unchanged = rows();
      rebuildParent(
        () => colorScheme = colorScheme.copyWith(
          onSurface: const Color(0xFF00FF00),
        ),
      );
      await tester.pump();
      expect(rebuiltRows(unchanged), texts.length);
      if (!mornye) {
        expect(
          tester.widget<Text>(find.text('Fixture phrase 1')).style?.color,
          const Color(0xFF00FF00),
          reason: 'The active line takes the new scheme',
        );
      }

      rebuildParent(() => writers = 'Another writer');
      await tester.pump();
      expect(find.textContaining('Another writer'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('$style lines without a direction follow the app\'s', (
      tester,
    ) async {
      final preview = ValueNotifier<Duration?>(null);
      addTearDown(preview.dispose);
      final theme = mornye
          ? MornyeTheme.build(Brightness.dark)
          : AppTheme.dark();
      var direction = TextDirection.ltr;
      late StateSetter rebuildParent;
      const lyrics = ParsedLyrics(
        synced: true,
        wordSynced: false,
        plainText: '',
        lines: [
          LyricLine(time: Duration.zero, text: '1 2 3'),
          LyricLine(time: Duration(seconds: 5), text: '4 5 6'),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: theme,
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuildParent = setState;
                  return Directionality(
                    textDirection: direction,
                    child: SyncedLyricsView(
                      lyrics: lyrics,
                      seekPreview: preview,
                      colorScheme: theme.colorScheme,
                      isActive: true,
                      showPronunciation: false,
                      showTranslation: false,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      TextDirection lineDirection() =>
          Directionality.of(tester.element(find.text('4 5 6')));
      expect(lineDirection(), TextDirection.ltr);

      rebuildParent(() => direction = TextDirection.rtl);
      await tester.pumpAndSettle();
      expect(lineDirection(), TextDirection.rtl);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
