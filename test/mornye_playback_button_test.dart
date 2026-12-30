import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/mornye_playback_button.dart';

void main() {
  Future<void> pumpButton(
    WidgetTester tester, {
    required VoidCallback onPressed,
    IconData icon = CupertinoIcons.play_fill,
    bool reduceMotion = false,
    bool iosReduce = false,
  }) => tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          disableAnimations: reduceMotion,
          reduceMotion: iosReduce,
        ),
        child: Scaffold(
          body: Center(
            child: MornyePlaybackButton(
              icon: icon,
              tooltip: 'Playback action',
              color: Colors.white,
              onPressed: onPressed,
            ),
          ),
        ),
      ),
    ),
  );

  double feedbackOpacity(WidgetTester tester) {
    final feedback = tester.widget<DecoratedBox>(
      find
          .ancestor(
            of: find.byType(IconButton),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    return (feedback.decoration as BoxDecoration).color!.a;
  }

  Future<void> pumpCapsuleButton(
    WidgetTester tester, {
    required IconData icon,
    VoidCallback? onPressed,
    Offset pressOffset = Offset.zero,
    IconData? offsetGlyph,
    Offset glyphOffset = Offset.zero,
    bool animateSwap = true,
    bool loading = false,
    double pressDim = 0,
    bool pressCompletes = false,
    Duration? pressRelease,
  }) {
    final style = IconButton.styleFrom(
      minimumSize: const Size.square(32),
      fixedSize: const Size.square(32),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: Scaffold(
          body: Center(
            child: IconButtonTheme(
              data: IconButtonThemeData(style: style),
              child: MornyePlaybackButton(
                icon: icon,
                tooltip: 'Playback action',
                color: Colors.white,
                iconSize: 22,
                padding: const EdgeInsets.all(5),
                pointerPress: true,
                loading: loading,
                pressDiameter: 40,
                pressOffset: pressOffset,
                offsetGlyph: offsetGlyph,
                glyphOffset: glyphOffset,
                animateSwap: animateSwap,
                pressDim: pressDim,
                pressCompletes: pressCompletes,
                pressRelease: pressRelease,
                onPressed: onPressed ?? () {},
              ),
            ),
          ),
        ),
      ),
    );
  }

  final disc = find.byKey(const ValueKey('mornye-playback-press-disc'));
  double discShade(WidgetTester tester) {
    final box = tester.widget<DecoratedBox>(
      find.descendant(of: disc, matching: find.byType(DecoratedBox)),
    );
    return (box.decoration as BoxDecoration).color!.a;
  }

  // A touch press shows after the 100 ms tap deadline; then the disc takes
  // 230 ms, pumped frame by frame.
  Future<void> holdUntilDark(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 100));
    for (var frame = 0; frame < 16; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  testWidgets('the capsule press darkens a fixed disc and shrinks the glyph', (
    tester,
  ) async {
    await pumpCapsuleButton(tester, icon: CupertinoIcons.play_fill);
    final button = find.byType(IconButton);
    final icon = find.byIcon(CupertinoIcons.play_fill);
    final bounds = tester.getRect(button);
    final iconWidth = tester.getRect(icon).width;
    expect(tester.getSize(disc), const Size.square(40));
    expect(tester.getCenter(disc), bounds.center);
    expect(discShade(tester), 0);

    final press = await tester.startGesture(bounds.center);
    await holdUntilDark(tester);
    expect(discShade(tester), closeTo(0.49, 0.001));
    expect(tester.getSize(disc), const Size.square(40));
    expect(tester.getRect(icon).width, closeTo(iconWidth * 0.9, 0.01));
    expect(tester.getRect(button), bounds);

    // Dragged away, the disc leaves over about 220 ms and nothing runs.
    await press.moveBy(const Offset(0, -80));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110));
    expect(discShade(tester), inExclusiveRange(0.1, 0.4));
    await press.up();
    await tester.pumpAndSettle();
    expect(discShade(tester), 0);
    expect(tester.getRect(icon).width, iconWidth);
  });

  testWidgets('the disc and one glyph can sit off the button center', (
    tester,
  ) async {
    await pumpCapsuleButton(
      tester,
      icon: CupertinoIcons.play_fill,
      pressOffset: const Offset(-0.75, 0),
      offsetGlyph: CupertinoIcons.play_fill,
      glyphOffset: const Offset(1.25, 0),
    );
    final center = tester.getCenter(find.byType(IconButton));
    expect(tester.getCenter(disc), center + const Offset(-0.75, 0));
    expect(
      tester.getCenter(find.byIcon(CupertinoIcons.play_fill)),
      center + const Offset(1.25, 0),
    );

    // Another glyph stays centered.
    await pumpCapsuleButton(
      tester,
      icon: CupertinoIcons.pause_fill,
      offsetGlyph: CupertinoIcons.play_fill,
      glyphOffset: const Offset(1.25, 0),
    );
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.byIcon(CupertinoIcons.pause_fill)), center);
    expect(tester.takeException(), isNull);

    // With no glyph named, every glyph moves.
    await pumpCapsuleButton(
      tester,
      icon: CupertinoIcons.speaker_1_fill,
      animateSwap: false,
      glyphOffset: const Offset(-0.5, -0.5),
    );
    expect(
      tester.getCenter(find.byIcon(CupertinoIcons.speaker_1_fill)),
      center + const Offset(-0.5, -0.5),
    );
  });

  testWidgets('a mouse press dragged off the capsule still acts on release', (
    tester,
  ) async {
    var calls = 0;
    await pumpCapsuleButton(
      tester,
      icon: CupertinoIcons.play_fill,
      onPressed: () => calls++,
    );
    final center = tester.getCenter(find.byType(IconButton));
    final press = await tester.startGesture(
      center,
      kind: PointerDeviceKind.mouse,
    );
    await holdUntilDark(tester);
    await press.moveBy(const Offset(0, -80));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    // As in the reference app, the disc leaves while the press is off it.
    expect(discShade(tester), 0);
    await press.up();
    await tester.pump();
    expect(calls, 1);

    // A plain click acts once.
    await tester.tapAt(center, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(calls, 2);
  });

  testWidgets('a released capsule skip drops its disc at once and stretches', (
    tester,
  ) async {
    var calls = 0;
    await pumpCapsuleButton(
      tester,
      icon: CupertinoIcons.forward_fill,
      onPressed: () => calls++,
    );
    final icon = find.byIcon(CupertinoIcons.forward_fill);
    final rest = tester.getRect(icon);
    final press = await tester.startGesture(rest.center);
    await holdUntilDark(tester);
    expect(discShade(tester), closeTo(0.49, 0.001));

    await press.up();
    await tester.pump();
    expect(calls, 1);
    expect(discShade(tester), 0);
    // The capsule skip stays put; only its height bounces.
    expect(find.byIcon(CupertinoIcons.play_fill), findsNothing);
    await tester.pump(const Duration(milliseconds: 64));
    final stretched = tester.getRect(icon);
    expect(stretched.width, closeTo(rest.width, 0.01));
    expect(stretched.height, closeTo(rest.height * 1.079, 0.03));
    await tester.pumpAndSettle();
    expect(tester.getRect(icon), rest);
  });

  testWidgets('a capsule glyph shrinks away and the new one bounces in', (
    tester,
  ) async {
    await pumpCapsuleButton(tester, icon: CupertinoIcons.play_fill);
    final rest = tester.getSize(find.byIcon(CupertinoIcons.play_fill)).width;
    await pumpCapsuleButton(tester, icon: CupertinoIcons.pause_fill);
    final play = find.byIcon(CupertinoIcons.play_fill);
    final pause = find.byIcon(CupertinoIcons.pause_fill);
    double width(Finder finder) => tester.getRect(finder).width;

    await tester.pump(const Duration(milliseconds: 50));
    expect(width(play), closeTo(rest / 2, 1));
    await tester.pump(const Duration(milliseconds: 60));
    expect(play, findsNothing);
    // The spring overshoots by about 8% near 300 ms, then settles.
    await tester.pump(const Duration(milliseconds: 190));
    expect(width(pause), greaterThan(rest * 1.06));
    await tester.pumpAndSettle();
    expect(width(pause), closeTo(rest, 0.01));
  });

  testWidgets('the capsule spinner fades at its final size', (tester) async {
    await pumpCapsuleButton(tester, icon: CupertinoIcons.play_fill);
    await pumpCapsuleButton(
      tester,
      icon: CupertinoIcons.play_fill,
      loading: true,
    );
    await tester.pump(const Duration(milliseconds: 50));
    final spinner = find.byType(AppLoadingIndicator);
    expect(find.byIcon(CupertinoIcons.play_fill), findsOneWidget);
    expect(
      tester.getRect(spinner).width,
      closeTo(tester.getSize(spinner).width, 0.01),
    );
    await pumpCapsuleButton(tester, icon: CupertinoIcons.pause_fill);
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      tester.getRect(spinner).width,
      closeTo(tester.getSize(spinner).width, 0.01),
    );
    await tester.pumpAndSettle();
    expect(spinner, findsNothing);
  });

  testWidgets('a level glyph can swap at once', (tester) async {
    await pumpCapsuleButton(
      tester,
      icon: CupertinoIcons.speaker_1_fill,
      animateSwap: false,
    );
    await pumpCapsuleButton(
      tester,
      icon: CupertinoIcons.speaker_3_fill,
      animateSwap: false,
    );
    expect(find.byIcon(CupertinoIcons.speaker_1_fill), findsNothing);
    expect(find.byIcon(CupertinoIcons.speaker_3_fill), findsOne);
  });

  testWidgets('a capsule glyph greys from a press for half a second', (
    tester,
  ) async {
    await pumpCapsuleButton(
      tester,
      icon: CupertinoIcons.speaker_3_fill,
      // No swap, whose own fade would be the nearest opacity.
      animateSwap: false,
      pressDim: 0.22,
    );
    final glyph = find.ancestor(
      of: find.byIcon(CupertinoIcons.speaker_3_fill),
      matching: find.byType(Opacity),
    );
    double opacity() => tester.widget<Opacity>(glyph.first).opacity;
    expect(opacity(), 1);
    final center = tester.getCenter(find.byType(MornyePlaybackButton));
    var press = await tester.startGesture(
      center,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(opacity(), closeTo(0.78, 0.001), reason: 'greys at once');
    await tester.pump(const Duration(milliseconds: 600));
    expect(opacity(), closeTo(0.945, 0.001), reason: 'nearly clear, held');
    await press.up();
    await tester.pump();
    expect(opacity(), 1);

    // A quick click stays grey until the half second is up.
    press = await tester.startGesture(center, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 80));
    await press.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(opacity(), closeTo(0.78, 0.001));
    await tester.pump(const Duration(milliseconds: 200));
    expect(opacity(), 1);
    await tester.pumpAndSettle();
  });

  testWidgets('a capsule press can darken fully past a quick click', (
    tester,
  ) async {
    await pumpCapsuleButton(
      tester,
      icon: CupertinoIcons.speaker_3_fill,
      animateSwap: false,
      pressCompletes: true,
      pressRelease: const Duration(milliseconds: 120),
    );
    final press = await tester.startGesture(
      tester.getCenter(find.byType(MornyePlaybackButton)),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    await press.up();
    await tester.pump();
    final released = discShade(tester);
    expect(released, lessThan(0.49));
    await tester.pump(const Duration(milliseconds: 100));
    expect(discShade(tester), greaterThan(released), reason: 'still darkens');
    await tester.pump(const Duration(milliseconds: 60));
    expect(discShade(tester), closeTo(0.49, 0.001), reason: 'full');
    await tester.pump(const Duration(milliseconds: 130));
    expect(discShade(tester), 0, reason: 'gone 120ms later');
  });

  testWidgets('the capsule button names itself without a tooltip', (
    tester,
  ) async {
    await pumpCapsuleButton(tester, icon: CupertinoIcons.play_fill);
    expect(find.byType(Tooltip), findsNothing);
    expect(find.bySemanticsLabel('Playback action'), findsOne);

    await pumpButton(tester, onPressed: () {});
    expect(find.byType(Tooltip), findsOne);
  });

  testWidgets('press feedback keeps the tap target fixed and cancels safely', (
    tester,
  ) async {
    var calls = 0;
    await pumpButton(tester, onPressed: () => calls++);
    final button = find.byType(IconButton);
    final icon = find.byIcon(CupertinoIcons.play_fill);
    final bounds = tester.getRect(button);
    final iconBounds = tester.getRect(icon);
    expect(feedbackOpacity(tester), 0);
    final press = await tester.startGesture(bounds.center);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getRect(icon).width, lessThan(iconBounds.width));
    expect(tester.getRect(button), bounds);
    expect(feedbackOpacity(tester), closeTo(0.14, 0.001));
    await press.up();
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(tester.getRect(icon), iconBounds);
    expect(feedbackOpacity(tester), 0);

    final cancelled = await tester.startGesture(bounds.center);
    await tester.pump(const Duration(milliseconds: 100));
    await cancelled.cancel();
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(tester.getRect(icon), iconBounds);
    expect(feedbackOpacity(tester), 0);
  });

  for (final icon in [
    CupertinoIcons.play_fill,
    CupertinoIcons.pause_fill,
    CupertinoIcons.forward_fill,
    CupertinoIcons.backward_fill,
  ]) {
    testWidgets('quick tap on $icon fades a circular highlight in and out', (
      tester,
    ) async {
      var calls = 0;
      await pumpButton(tester, icon: icon, onPressed: () => calls++);
      final button = find.byType(IconButton);
      final bounds = tester.getRect(button);
      await tester.tap(button);
      expect(calls, 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final entering = feedbackOpacity(tester);
      expect(entering, greaterThan(0));
      await tester.pump(const Duration(milliseconds: 60));
      final peak = feedbackOpacity(tester);
      expect(peak, greaterThan(entering));
      // Frame by frame, so the fade out starts when the fade in settles.
      for (var frame = 0; frame < 14; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(feedbackOpacity(tester), lessThan(peak));
      expect(tester.getRect(button), bounds);
      await tester.pumpAndSettle();
      expect(feedbackOpacity(tester), 0);
      expect(calls, 1);
    });
  }

  for (final icon in [
    CupertinoIcons.forward_fill,
    CupertinoIcons.backward_fill,
  ]) {
    testWidgets(
      'skip $icon animates without delaying repeated playback actions',
      (tester) async {
        var calls = 0;
        await pumpButton(tester, icon: icon, onPressed: () => calls++);
        final button = find.byType(IconButton);
        final bounds = tester.getRect(button);
        for (var index = 0; index < 3; index++) {
          await tester.tap(button);
          await tester.pump(const Duration(milliseconds: 60));
          expect(calls, index + 1);
          expect(find.byIcon(CupertinoIcons.play_fill), findsNWidgets(3));
          expect(tester.getRect(button), bounds);
        }
        await tester.pumpAndSettle();
        expect(find.byIcon(icon), findsOneWidget);
        expect(find.byIcon(CupertinoIcons.play_fill), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a skip pressed mid-advance carries the glyph on from where it '
      'is', (tester) async {
    var calls = 0;
    await pumpButton(
      tester,
      icon: CupertinoIcons.forward_fill,
      onPressed: () => calls++,
    );
    final button = find.byType(IconButton);
    final moving = find.byIcon(CupertinoIcons.play_fill).at(1);
    await tester.tap(button);
    await tester.pump();
    final start = tester.getRect(moving).left;
    for (var frame = 0; frame < 6; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final midway = tester.getRect(moving).left;
    expect(midway, greaterThan(start + 2));

    await tester.tap(button);
    await tester.pump();
    expect(calls, 2);
    // The advance goes on instead of starting again from its first frame.
    expect(tester.getRect(moving).left, greaterThanOrEqualTo(midway));
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.getRect(moving).left, greaterThan(midway));

    // A second advance follows the first.
    for (var frame = 0; frame < 25; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.byIcon(CupertinoIcons.play_fill), findsNWidgets(3));
    await tester.pumpAndSettle();
    expect(find.byIcon(CupertinoIcons.forward_fill), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.play_fill), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the separate iOS setting keeps skip glyphs stationary', (
    tester,
  ) async {
    var calls = 0;
    await pumpButton(
      tester,
      icon: CupertinoIcons.forward_fill,
      iosReduce: true,
      onPressed: () => calls++,
    );
    final icon = find.byIcon(CupertinoIcons.forward_fill);
    final bounds = tester.getRect(icon);
    final press = await tester.startGesture(tester.getCenter(icon));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getRect(icon), bounds);
    await press.up();
    await tester.pump(const Duration(milliseconds: 60));
    expect(calls, 1);
    expect(find.byIcon(CupertinoIcons.play_fill), findsNothing);
    await tester.pumpAndSettle();
  });

  testWidgets('Reduce Motion keeps skip glyphs stationary and actions usable', (
    tester,
  ) async {
    var calls = 0;
    await pumpButton(
      tester,
      icon: CupertinoIcons.forward_fill,
      reduceMotion: true,
      onPressed: () => calls++,
    );
    final icon = find.byIcon(CupertinoIcons.forward_fill);
    final bounds = tester.getRect(icon);
    final press = await tester.startGesture(tester.getCenter(icon));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getRect(icon), bounds);
    await press.up();
    await tester.pump(const Duration(milliseconds: 60));
    expect(calls, 1);
    expect(find.byIcon(CupertinoIcons.play_fill), findsNothing);
    expect(tester.getRect(icon), bounds);
    await tester.pumpAndSettle();
  });
}
