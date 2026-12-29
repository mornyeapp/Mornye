import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/widgets/settings_part_scope.dart';

class _Words extends CustomPainter {
  int paints = 0;

  @override
  void paint(Canvas canvas, Size size) {
    paints++;
    canvas.drawRect(Offset.zero & size, Paint());
  }

  @override
  bool shouldRepaint(_Words oldDelegate) => false;
}

const _target = ValueKey('control');

Widget _row(
  Animation<double> clock,
  _Words words, {
  double top = 384,
  VoidCallback? onTap,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: SettingsPartScope(
    entrance: clock,
    child: Builder(
      builder: (context) => Stack(
        children: [
          Positioned(
            left: 0,
            top: top,
            width: 300,
            height: 64,
            child: SettingsRowEntrance.of(
              context,
              GestureDetector(
                key: _target,
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: Semantics(
                  label: 'Setting',
                  child: CustomPaint(painter: words),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  ),
);

void main() {
  testWidgets('a transparent row has no touch or accessibility target', (
    tester,
  ) async {
    final clock = AnimationController(vsync: tester);
    addTearDown(clock.dispose);
    var taps = 0;
    await tester.pumpWidget(_row(clock, _Words(), onTap: () => taps++));
    final target = find.semantics.byLabel('Setting');
    expect(target, findsNothing);
    // This row starts at .056 s. One millisecond into the spring its
    // opacity still rounds to zero.
    clock.value = .057;
    await tester.pump();
    await tester.tapAt(const Offset(80, 430));
    expect(taps, 0);
    expect(target, findsNothing);
    clock.value = .090;
    await tester.pump();
    expect(target, findsOne);
    await tester.tapAt(const Offset(80, 430));
    expect(taps, 1);
    clock.value = 0;
    await tester.pump();
    expect(target, findsNothing);
  });

  testWidgets('moving the viewport cannot wind a rising row backwards', (
    tester,
  ) async {
    final clock = AnimationController(vsync: tester, value: .128);
    addTearDown(clock.dispose);
    final words = _Words();
    int alpha() => tester.layers.whereType<OpacityLayer>().single.alpha!;
    await tester.pumpWidget(_row(clock, words));
    final first = alpha();
    expect(first, inExclusiveRange(0, 255));
    await tester.pumpWidget(_row(clock, words, top: 492));
    expect(alpha(), first);
    clock.value += .008;
    await tester.pump();
    expect(alpha(), greaterThan(first));
    clock.value = SettingsRowEntrance.seconds;
    await tester.pump();
    expect(tester.getTopLeft(find.byKey(_target)).dy, 492);
    // A new run can pick a different delay, even on the same render box.
    clock.value = .128;
    await tester.pump();
    expect(alpha(), lessThan(first));
  });

  testWidgets('a cached row is accessible once its entrance ends', (
    tester,
  ) async {
    final clock = AnimationController(vsync: tester);
    addTearDown(clock.dispose);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ListView(
          controller: scroll,
          children: [
            const SizedBox(height: 640),
            SettingsRowEntrance(
              entrance: clock,
              child: Semantics(
                label: 'Next setting',
                child: const SizedBox(height: 64),
              ),
            ),
          ],
        ),
      ),
    );
    final setting = find.semantics.byLabel('Next setting');
    expect(setting, findsNothing);
    clock.value = SettingsRowEntrance.seconds;
    await tester.pump();
    expect(setting, findsOne);
    scroll.jumpTo(104);
    await tester.pump();
    expect(setting, findsOne);
  });

  testWidgets('the touch target follows its row until it comes to rest', (
    tester,
  ) async {
    final clock = AnimationController(vsync: tester, value: .128);
    addTearDown(clock.dispose);
    var taps = 0;
    await tester.pumpWidget(_row(clock, _Words(), onTap: () => taps++));
    final control = find.byKey(_target);
    final top = tester.getTopLeft(control).dy;
    expect(top, inExclusiveRange(384, 410));
    await tester.tapAt(const Offset(12, 385));
    expect(taps, 0);
    await tester.tapAt(Offset(12, top + 60));
    expect(taps, 1);
    clock.value = SettingsRowEntrance.seconds;
    await tester.pump();
    await tester.tapAt(const Offset(12, 385));
    expect(taps, 2);
  });

  for (final hz in [60, 120]) {
    testWidgets('a rising row keeps its contents painted at $hz Hz', (
      tester,
    ) async {
      final clock = AnimationController(vsync: tester);
      addTearDown(clock.dispose);
      final words = _Words();
      await tester.pumpWidget(_row(clock, words));
      for (var i = 1; i <= hz ~/ 2; i++) {
        clock.value = i / hz;
        await tester.pump();
      }
      expect(words.paints, 1);
    });
  }
}
