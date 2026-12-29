import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/widgets/expressive_playback_transport.dart';

import 'support/tooltip_finder.dart';

void main() {
  Future<void> pumpTransport(
    WidgetTester tester, {
    required double width,
    required bool fill,
    bool settle = true,
    bool enabled = true,
    VoidCallback? onPlay,
  }) async {
    final scheme = ColorScheme.fromSeed(seedColor: Colors.teal);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorScheme: scheme),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: ExpressivePlaybackTransport(
                colorScheme: scheme,
                playing: false,
                loading: false,
                playTooltip: 'Play',
                previousTooltip: 'Previous',
                nextTooltip: 'Next',
                onPlayPause: enabled ? onPlay ?? () {} : null,
                onPrevious: () {},
                onNext: () {},
                fill: fill,
                leading: const SizedBox(
                  key: ValueKey('leading'),
                  width: 48,
                  height: 48,
                ),
                trailing: const SizedBox(
                  key: ValueKey('trailing'),
                  width: 48,
                  height: 48,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  Rect rectOf(WidgetTester tester, String key) =>
      tester.getRect(find.byKey(ValueKey(key)));

  testWidgets('a filled row puts the side actions at its ends', (tester) async {
    await pumpTransport(tester, width: 800, fill: true);
    expect(rectOf(tester, 'leading').left, moreOrLessEquals(0));
    expect(rectOf(tester, 'trailing').right, moreOrLessEquals(800));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a resize never pushes a filled row past its width', (
    tester,
  ) async {
    await pumpTransport(tester, width: 432, fill: true);
    for (final width in [300.0, 600.0, 432.0]) {
      await pumpTransport(tester, width: width, fill: true);
      expect(tester.takeException(), isNull);
      expect(rectOf(tester, 'trailing').right, moreOrLessEquals(width));
    }
  });

  testWidgets('resizing follows the parent without a second width animation', (
    tester,
  ) async {
    await pumpTransport(tester, width: 300, fill: true);
    final play = findByTooltip('Play');
    for (final width in [432.0, 480.0, 520.0, 600.0, 432.0]) {
      await pumpTransport(tester, width: width, fill: true, settle: false);
      await tester.pump(const Duration(milliseconds: 16));
      final expectedPlayWidth = (width - 128) * 104 / 240;
      expect(tester.getSize(play).width, moreOrLessEquals(expectedPlayWidth));
      expect(rectOf(tester, 'trailing').right, moreOrLessEquals(width));
      expect(tester.binding.transientCallbackCount, 0);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a resize during a press keeps the row within its current width',
    (tester) async {
      await pumpTransport(tester, width: 432, fill: true);
      final gesture = await tester.startGesture(
        tester.getCenter(findByTooltip('Play')),
      );
      await tester.pump(const Duration(milliseconds: 32));
      for (final width in [600.0, 480.0, 360.0, 432.0]) {
        await pumpTransport(tester, width: width, fill: true, settle: false);
        await tester.pump(const Duration(milliseconds: 16));
        expect(rectOf(tester, 'leading').left, moreOrLessEquals(0));
        expect(rectOf(tester, 'trailing').right, moreOrLessEquals(width));
        expect(tester.takeException(), isNull);
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        tester.getSize(findByTooltip('Play')).width,
        moreOrLessEquals((432 - 128) * 104 / 240),
      );
    },
  );

  for (final hz in [60, 120]) {
    testWidgets('a quick tap between frames still widens Play at $hz Hz', (
      tester,
    ) async {
      var actions = 0;
      await pumpTransport(
        tester,
        width: 432,
        fill: true,
        onPlay: () => actions++,
      );
      final play = findByTooltip('Play');
      final resting = tester.getSize(play).width;
      await tester.tap(play);
      expect(actions, 1);
      var widest = resting;
      final frame = Duration(microseconds: (1e6 / hz).round());
      for (var i = 0; i < hz ~/ 8; i++) {
        await tester.pump(frame);
        final width = tester.getSize(play).width;
        if (width > widest) widest = width;
        expect(rectOf(tester, 'leading').left, moreOrLessEquals(0));
        expect(rectOf(tester, 'trailing').right, moreOrLessEquals(432));
      }
      expect(widest, greaterThan(resting + 1));
      await tester.pumpAndSettle(frame);
      expect(tester.getSize(play).width, moreOrLessEquals(resting));
      expect(actions, 1);
    });
  }

  testWidgets(
    'a disabled Play button does not take space from its neighbours',
    (tester) async {
      await pumpTransport(tester, width: 432, fill: true, enabled: false);
      final play = findByTooltip('Play');
      final resting = tester.getSize(play).width;
      final press = await tester.startGesture(tester.getCenter(play));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 64));
      expect(tester.getSize(play).width, resting);
      await press.cancel();
      await tester.pumpAndSettle();
    },
  );

  testWidgets('a cancelled touch can outlive its playback controls', (
    tester,
  ) async {
    var plays = 0;
    await pumpTransport(tester, width: 432, fill: true, onPlay: () => plays++);
    final hand = await tester.startGesture(
      tester.getCenter(findByTooltip('Play')),
    );
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await hand.cancel();
    await tester.pumpAndSettle();
    expect(plays, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a press widens the button inside the row', (tester) async {
    await pumpTransport(tester, width: 432, fill: true);
    final play = findByTooltip('Play');
    final resting = tester.getSize(play).width;
    final gesture = await tester.startGesture(tester.getCenter(play));
    // The spring overshoots; the neighbours give way every frame of it.
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(rectOf(tester, 'leading').left, moreOrLessEquals(0));
      expect(rectOf(tester, 'trailing').right, moreOrLessEquals(432));
    }
    expect(tester.getSize(play).width, greaterThan(resting * 1.1));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.getSize(play).width, moreOrLessEquals(resting));
    expect(tester.takeException(), isNull);
  });

  for (final reason in ['disabled', 'reduced motion']) {
    testWidgets('a held button gives the row back when $reason', (
      tester,
    ) async {
      await pumpTransport(tester, width: 432, fill: true);
      final play = findByTooltip('Play');
      final resting = tester.getSize(play).width;
      final finger = await tester.startGesture(tester.getCenter(play));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.getSize(play).width, greaterThan(resting));
      if (reason == 'disabled') {
        await pumpTransport(tester, width: 432, fill: true, enabled: false);
      } else {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(reduceMotion: true);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        await tester.pumpAndSettle();
      }
      expect(tester.getSize(play).width, moreOrLessEquals(resting));
      await finger.cancel();
      await tester.pumpAndSettle();
      expect(tester.getSize(play).width, moreOrLessEquals(resting));
    });
  }

  testWidgets('without fill the row keeps its resting width, centered', (
    tester,
  ) async {
    await pumpTransport(tester, width: 800, fill: false);
    final leading = rectOf(tester, 'leading');
    final trailing = rectOf(tester, 'trailing');
    expect(leading.left, greaterThan(0));
    expect(800 - trailing.right, moreOrLessEquals(leading.left));
  });

  testWidgets('the computer size is the mini pair with previous', (
    tester,
  ) async {
    final scheme = ColorScheme.fromSeed(seedColor: Colors.teal);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorScheme: scheme),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: ExpressivePlaybackTransport.denseWidth,
              child: ExpressivePlaybackTransport(
                colorScheme: scheme,
                playing: false,
                loading: false,
                dense: true,
                playTooltip: 'Play',
                previousTooltip: 'Previous',
                nextTooltip: 'Next',
                onPlayPause: null,
                onPrevious: null,
                onNext: null,
                wrapButton: (slot, button) =>
                    KeyedSubtree(key: ValueKey('slot $slot'), child: button),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final previous = tester.getRect(findByTooltip('Previous'));
    final play = tester.getRect(findByTooltip('Play'));
    final next = tester.getRect(findByTooltip('Next'));
    expect(previous.size, const Size(44, 44));
    expect(play.size, const Size(60, 44));
    expect(next.size, previous.size);
    expect(next.right - previous.left, ExpressivePlaybackTransport.denseWidth);
    expect(tester.getRect(find.byKey(const ValueKey('slot 1'))), play);
    await tester.tap(findByTooltip('Play'), warnIfMissed: false);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the mini pair holds play and next, and a press trades width', (
    tester,
  ) async {
    final scheme = ColorScheme.fromSeed(seedColor: Colors.teal);
    final calls = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorScheme: scheme),
        home: Scaffold(
          body: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExpressivePlaybackTransport(
                  colorScheme: scheme,
                  playing: false,
                  loading: false,
                  mini: true,
                  playTooltip: 'Play',
                  previousTooltip: 'Previous',
                  nextTooltip: 'Next',
                  onPlayPause: () => calls.add('play'),
                  onPrevious: () => calls.add('previous'),
                  onNext: () => calls.add('next'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(findByTooltip('Previous'), findsNothing);
    final play = tester.getRect(findByTooltip('Play'));
    final next = tester.getRect(findByTooltip('Next'));
    expect(play.size, const Size(60, 44));
    expect(next.size, const Size(44, 44));
    expect(next.left - play.right, moreOrLessEquals(8));

    final gesture = await tester.startGesture(play.center);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final pressedPlay = tester.getRect(findByTooltip('Play'));
      final pressedNext = tester.getRect(findByTooltip('Next'));
      expect(pressedPlay.left, moreOrLessEquals(play.left));
      expect(pressedNext.right, moreOrLessEquals(next.right));
    }
    expect(
      tester.getSize(findByTooltip('Play')).width,
      greaterThan(play.width),
    );
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.tap(findByTooltip('Next'));
    expect(calls, ['play', 'next']);
    expect(tester.takeException(), isNull);
  });
}
