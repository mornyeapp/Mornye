import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show debugOnProfilePaint;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/mornye_player_slider.dart';

void main() {
  late ValueNotifier<MornyeSliderTouch> touch;
  late List<Object?> haptics;
  late double value;

  Future<void> pumpSlider(
    WidgetTester tester, {
    bool desktop = false,
    bool still = false,
  }) async {
    debugDesktopPlatformOverride = desktop;
    addTearDown(() => debugDesktopPlatformOverride = null);
    touch = ValueNotifier(MornyePlayerSlider.restingTouch);
    addTearDown(touch.dispose);
    haptics = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      },
    );
    value = 0.5;
    await tester.pumpWidget(
      MaterialApp(
        theme: MornyeTheme.build(Brightness.dark),
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: still),
          child: Scaffold(
            // The player around the track is dragged down to close.
            body: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragUpdate: (_) {},
              child: Center(
                child: SizedBox(
                  width: 316,
                  child: StatefulBuilder(
                    builder: (context, setState) => MornyePlayerSlider(
                      value: value,
                      activeColor: Colors.white.withValues(alpha: 0.7),
                      touch: touch,
                      onChanged: (next) => setState(() => value = next),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Rect track(WidgetTester tester) {
    Rect? painted;
    expect(
      tester.renderObject(find.byType(Slider)),
      paints..something((method, arguments) {
        if (method != #clipRRect) return false;
        painted = (arguments[0] as RRect).outerRect;
        return true;
      }),
    );
    return painted!;
  }

  testWidgets('the track swells under a finger and settles back', (
    tester,
  ) async {
    await pumpSlider(tester);
    final rest = track(tester);
    expect(rest.width, 300);
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(Slider)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    final held = track(tester);
    expect(held.height, greaterThan(rest.height * 1.7));
    // It widens into the space around it and no farther.
    expect(held.width, closeTo(316, 0.5));
    expect(value, closeTo(0.5, 0.01));
    await finger.up();
    await tester.pumpAndSettle();
    expect(track(tester), rest);
  });

  testWidgets(
    'the press spring paints every frame without rebuilding the slider',
    (tester) async {
      await pumpSlider(tester);
      final slider = find.byType(Slider);
      final finger = await tester.startGesture(tester.getCenter(slider));
      await tester.pump();
      final element = tester.element(slider);
      final box = tester.renderObject(slider);
      final previousPaint = debugOnProfilePaint;
      var painted = false;
      debugOnProfilePaint = (object) {
        previousPaint?.call(object);
        if (object == box) painted = true;
      };
      addTearDown(() => debugOnProfilePaint = previousPaint);
      final previous = debugOnRebuildDirtyWidget;
      var builds = 0;
      debugOnRebuildDirtyWidget = (dirty, builtOnce) {
        previous?.call(dirty, builtOnce);
        if (dirty == element) builds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      var height = track(tester).height;
      for (var i = 0; i < 12; i++) {
        painted = false;
        await tester.pump(const Duration(microseconds: 8333));
        expect(painted, isTrue, reason: 'frame $i');
        final next = track(tester).height;
        expect(next, greaterThan(height), reason: 'frame $i');
        height = next;
      }
      expect(builds, 0);
      await finger.up();
      await tester.pumpAndSettle();
      expect(track(tester).height, 7);
    },
  );

  testWidgets('pulled past an end it stretches, ticks once, springs back', (
    tester,
  ) async {
    await pumpSlider(tester);
    final rest = track(tester);
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(Slider)),
    );
    await tester.pump(const Duration(milliseconds: 120));
    await finger.moveBy(const Offset(120, 0));
    await tester.pump();
    expect(haptics, isEmpty);
    await finger.moveBy(const Offset(80, 0));
    await tester.pump();
    await finger.moveBy(const Offset(200, 0));
    await tester.pump();
    expect(value, 1);
    expect(haptics, ['HapticFeedbackType.lightImpact']);
    expect(touch.value.pull, inInclusiveRange(12, 24));
    expect(track(tester).right, greaterThan(rest.right + 12));
    await finger.up();
    await tester.pumpAndSettle();
    expect(touch.value, MornyePlayerSlider.restingTouch);
    expect(track(tester), rest);
  });

  testWidgets('a drag of the page lets the track go', (tester) async {
    await pumpSlider(tester);
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(Slider)),
    );
    await finger.moveBy(const Offset(0, 40));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(touch.value.held, 0);
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a mouse and a computer see no swell', (tester) async {
    await pumpSlider(tester);
    final mouse = await tester.startGesture(
      tester.getCenter(find.byType(Slider)),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(touch.value.held, 0);
    await mouse.up();
    await tester.pumpAndSettle();

    await pumpSlider(tester, desktop: true);
    await tester.pumpAndSettle();
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(Slider)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(touch.value.held, 0);
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('Reduce Motion only brightens the track', (tester) async {
    await pumpSlider(tester, still: true);
    final rest = track(tester);
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(Slider)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await finger.moveBy(const Offset(300, 0));
    await tester.pump();
    expect(track(tester), rest);
    expect(
      tester.renderObject(find.byType(Slider)),
      paints..rect(color: Colors.white),
    );
    await finger.up();
    await tester.pumpAndSettle();
  });
}
