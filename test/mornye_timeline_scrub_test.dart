import 'package:audio_service/audio_service.dart';
import 'package:clock/clock.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/mornye_player_slider.dart';
import 'package:mornye/widgets/playback_seek_slider.dart';

void main() {
  late List<Duration> seeks;
  late PlaybackSeekPreview preview;
  var closes = 0;

  /// A 100 second song at 0:20 on a 300 wide track.
  Future<Rect> pumpTimeline(
    WidgetTester tester, {
    bool desktop = false,
    TextDirection direction = TextDirection.ltr,
    int at = 20,
  }) async {
    debugDesktopPlatformOverride = desktop;
    addTearDown(() => debugDesktopPlatformOverride = null);
    seeks = [];
    closes = 0;
    preview = PlaybackSeekPreview();
    addTearDown(preview.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: MornyeTheme.build(Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Directionality(
          textDirection: direction,
          child: Scaffold(
            // The player around the track is dragged down to close.
            body: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragEnd: (_) => closes++,
              child: Center(
                child: SizedBox(
                  width: 316,
                  child: PlaybackSeekSlider(
                    preview: preview,
                    position: Duration(seconds: at),
                    duration: const Duration(seconds: 100),
                    onSeek: (target) async => seeks.add(target),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return tester.getRect(find.byType(MornyePlayerSlider)).deflateHorizontal(8);
  }

  Offset along(Rect track, double share) =>
      Offset(track.left + track.width * share, track.center.dy);

  double seconds() => seeks.single.inMilliseconds / 1000;

  testWidgets('a drag far from the place moves the song from where it is', (
    tester,
  ) async {
    final track = await pumpTimeline(tester);
    final finger = await tester.startGesture(along(track, 0.8));
    await tester.pump(const Duration(milliseconds: 150));
    expect(preview.value, const Duration(seconds: 20));
    // The first step is the one that makes it a drag.
    await finger.moveBy(const Offset(20, 0));
    await tester.pump();
    await finger.moveBy(const Offset(30, 0));
    await tester.pump();
    expect(preview.value!.inMilliseconds / 1000, closeTo(30, 0.5));
    await finger.moveBy(const Offset(-60, 0));
    await tester.pump();
    expect(preview.value!.inMilliseconds / 1000, closeTo(10, 0.5));
    await finger.up();
    await tester.pumpAndSettle();
    expect(seconds(), closeTo(10, 0.5));
    expect(preview.value, isNull);
  });

  testWidgets('a quick tap still jumps to the finger', (tester) async {
    final track = await pumpTimeline(tester);
    await tester.tapAt(along(track, 0.8));
    await tester.pumpAndSettle();
    expect(seconds(), closeTo(80, 0.5));
    expect(preview.value, isNull);
  });

  testWidgets(
    'an interrupted horizontal scrub drops the preview without seeking',
    (tester) async {
      final track = await pumpTimeline(tester);
      final finger = await tester.startGesture(along(track, .3));
      await finger.moveBy(const Offset(24, 0));
      await tester.pump();
      await finger.moveBy(const Offset(60, 0));
      await tester.pump();
      expect(preview.value!.inMilliseconds, greaterThan(30000));
      await finger.cancel();
      await tester.pumpAndSettle();
      expect(preview.value, isNull);
      expect(seeks, isEmpty);
      await tester.tapAt(along(track, .6));
      await tester.pumpAndSettle();
      expect(seconds(), closeTo(60, .5));
    },
  );

  testWidgets('a finger that only rests changes nothing', (tester) async {
    final track = await pumpTimeline(tester);
    final finger = await tester.startGesture(along(track, 0.8));
    await tester.pump(const Duration(milliseconds: 900));
    await finger.up(timeStamp: const Duration(milliseconds: 900));
    await tester.pumpAndSettle();
    expect(seeks, isEmpty);
    expect(preview.value, isNull);
  });

  testWidgets('a drag that closes the player seeks nowhere', (tester) async {
    final track = await pumpTimeline(tester);
    final finger = await tester.startGesture(along(track, 0.8));
    await tester.pump(const Duration(milliseconds: 150));
    for (var step = 0; step < 5; step++) {
      await finger.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up(timeStamp: const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(closes, 1);
    expect(seeks, isEmpty);
    expect(preview.value, isNull);
  });

  testWidgets('the track stretches once the song is at its end', (
    tester,
  ) async {
    final track = await pumpTimeline(tester, at: 90);
    Rect painted() {
      Rect? drawn;
      expect(
        tester.renderObject(find.byType(Slider)),
        paints..something((method, arguments) {
          if (method != #clipRRect) return false;
          drawn = (arguments[0] as RRect).outerRect;
          return true;
        }),
      );
      return drawn!;
    }

    final finger = await tester.startGesture(along(track, 0.1));
    await tester.pump(const Duration(milliseconds: 150));
    await finger.moveBy(const Offset(20, 0));
    await tester.pump(const Duration(seconds: 1));
    final held = painted();
    await finger.moveBy(const Offset(25, 0));
    await tester.pump();
    expect(painted().right, closeTo(held.right, 0.5));
    await finger.moveBy(const Offset(100, 0));
    await tester.pump();
    await finger.moveBy(const Offset(1, 0));
    await tester.pump();
    expect(preview.value, const Duration(seconds: 100));
    expect(painted().right, greaterThan(held.right + 10));
    await finger.up();
    await tester.pumpAndSettle();
    expect(seconds(), 100);
  });

  testWidgets('a drag starts at the song, not at its last report', (
    tester,
  ) async {
    debugDesktopPlatformOverride = false;
    addTearDown(() => debugDesktopPlatformOverride = null);
    preview = PlaybackSeekPreview();
    addTearDown(preview.dispose);
    await withClock(Clock(tester.binding.clock.now), () async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playbackStateProvider.overrideWith(
              (ref) => Stream.value(
                PlaybackState(
                  playing: true,
                  processingState: AudioProcessingState.ready,
                  updatePosition: const Duration(seconds: 20),
                  updateTime: tester.binding.clock.now(),
                ),
              ),
            ),
          ],
          child: MaterialApp(
            theme: MornyeTheme.build(Brightness.dark),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              // The player's own drag, for which the slider waits.
              body: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragEnd: (_) {},
                child: Center(
                  child: playerSeekSlider(
                    mediaId: 'song',
                    duration: const Duration(seconds: 100),
                    preview: preview,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      final finger = await tester.startGesture(
        tester.getCenter(find.byType(Slider)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(preview.value!.inMilliseconds, inInclusiveRange(20790, 20960));
      await finger.up(timeStamp: const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(preview.value, isNull);
    });
  });

  testWidgets('from right to left both directions turn', (tester) async {
    final track = await pumpTimeline(tester, direction: TextDirection.rtl);
    await tester.tapAt(along(track, 0.3));
    await tester.pumpAndSettle();
    expect(seconds(), closeTo(70, 0.5));
    seeks.clear();
    final finger = await tester.startGesture(along(track, 0.3));
    await tester.pump(const Duration(milliseconds: 150));
    await finger.moveBy(const Offset(-20, 0));
    await finger.moveBy(const Offset(-30, 0));
    await finger.up();
    await tester.pumpAndSettle();
    expect(seconds(), closeTo(30, 0.5));
  });

  testWidgets('a mouse on a computer still drags from the pointer', (
    tester,
  ) async {
    final track = await pumpTimeline(tester, desktop: true);
    final mouse = await tester.startGesture(
      along(track, 0.8),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 150));
    expect(preview.value!.inMilliseconds / 1000, closeTo(80, 0.5));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(seconds(), closeTo(80, 0.5));
  });
}

extension on Rect {
  Rect deflateHorizontal(double by) =>
      Rect.fromLTRB(left + by, top, right - by, bottom);
}
