import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/mornye_pick_motion.dart';

void main() {
  const frame = Duration(microseconds: 8333);
  late MornyePickMotion motion;
  setUp(() => motion = MornyePickMotion(const TestVSync()));
  tearDown(() => motion.dispose());

  for (final picking in [true, false]) {
    testWidgets('a quick reversal brings back the visible controls on the '
        'next tick (picking $picking)', (tester) async {
      motion.go(picking: !picking, still: true);
      final outgoing = picking ? motion.tabs : motion.actions;
      final incoming = picking ? motion.actions : motion.tabs;
      var settled = 0;
      motion.go(picking: picking, still: false, onSettled: () => settled++);
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(frame);
      }
      final visible = outgoing.value;
      final shape = motion.shape.value;
      expect(visible, inExclusiveRange(0, 1));
      expect(incoming.value, 0);
      motion.go(picking: !picking, still: false, onSettled: () => settled++);
      expect(outgoing.value, visible);
      expect(motion.shape.value, shape);
      await tester.pump();
      await tester.pump(frame);
      expect(outgoing.value, greaterThan(visible));
      expect(incoming.value, 0);
      await tester.pumpAndSettle();
      expect(outgoing.value, 1);
      expect(settled, 1);
    });
  }

  testWidgets('toggling selection never draws both rows together', (
    tester,
  ) async {
    var target = false;
    for (final frames in [16, 7, 5, 14, 24, 16, 1, 2, 27]) {
      final visible = (motion.tabs.value, motion.actions.value);
      target = !target;
      motion.go(picking: target, still: false);
      expect((motion.tabs.value, motion.actions.value), visible);
      await tester.pump();
      for (var i = 0; i < frames; i++) {
        await tester.pump(frame);
        expect(motion.tabs.value * motion.actions.value, 0);
      }
    }
    await tester.pumpAndSettle();
    expect((motion.tabs.value, motion.actions.value), (0, 1));
  });

  testWidgets('switching to reduced motion completes an active swap', (
    tester,
  ) async {
    var settled = 0;
    void change(bool still) =>
        motion.go(picking: true, still: still, onSettled: () => settled++);
    change(false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 70));
    change(true);
    expect(motion.shape.value, 1);
    expect(motion.tabs.value, 0);
    expect(motion.actions.value, 1);
    await tester.pumpAndSettle();
    expect(settled, 1);
  });

  testWidgets('the heading fades without rebuilding its opacity each tick', (
    tester,
  ) async {
    await tester.pumpWidget(
      MornyePickState(
        motion: motion,
        picking: false,
        child: const MornyePickFade(child: SizedBox.square(dimension: 32)),
      ),
    );
    motion.go(picking: true, still: false);
    await tester.pump();
    final previous = debugOnRebuildDirtyWidget;
    var builds = 0;
    debugOnRebuildDirtyWidget = (dirty, _) {
      if (dirty.widget is AnimatedBuilder) builds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);
    for (var i = 0; i < 10; i++) {
      await tester.pump(frame);
    }
    expect(builds, 0);
    final fade = tester.widget<FadeTransition>(find.byType(FadeTransition));
    expect(fade.opacity.value, inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(fade.opacity.value, 0);
  });
}
