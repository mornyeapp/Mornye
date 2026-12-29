import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/widgets/two_finger_pinch_listener.dart';

void main() {
  Widget buildHarness({
    required ScrollController controller,
    required VoidCallback onStart,
    required ValueChanged<double> onUpdate,
    required VoidCallback onEnd,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: TwoFingerPinchListener(
          onStart: onStart,
          onUpdate: onUpdate,
          onEnd: onEnd,
          child: ListView.builder(
            controller: controller,
            itemExtent: 80,
            itemCount: 30,
            itemBuilder: (context, index) => Text('Track $index'),
          ),
        ),
      ),
    );
  }

  testWidgets('switched off it lets pinches pass and keeps its child', (
    tester,
  ) async {
    var starts = 0;
    var ends = 0;
    Widget page(bool enabled) => MaterialApp(
      home: TwoFingerPinchListener(
        enabled: enabled,
        onStart: () => starts++,
        onUpdate: (_) {},
        onEnd: () => ends++,
        child: ListView(children: const [SizedBox(height: 2000)]),
      ),
    );
    Future<void> pinch() async {
      final first = await tester.startGesture(const Offset(200, 200));
      final second = await tester.startGesture(const Offset(260, 200));
      await second.moveBy(const Offset(80, 0));
      await first.up();
      await second.up();
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(page(false));
    final list = tester.state(find.byType(Scrollable));
    await pinch();
    expect(starts, 0);
    await tester.pumpWidget(page(true));
    expect(tester.state(find.byType(Scrollable)), same(list));
    await pinch();
    expect((starts, ends), (1, 1));
    await tester.pumpWidget(page(false));
    expect(tester.state(find.byType(Scrollable)), same(list));
  });

  testWidgets('does not compete with one-finger vertical scrolling', (
    tester,
  ) async {
    final controller = ScrollController();
    var pinchStarts = 0;
    final scales = <double>[];

    await tester.pumpWidget(
      buildHarness(
        controller: controller,
        onStart: () => pinchStarts++,
        onUpdate: scales.add,
        onEnd: () {},
      ),
    );

    await tester.drag(find.text('Track 2'), const Offset(0, -240));
    await tester.pumpAndSettle();

    expect(controller.offset, greaterThan(0));
    expect(pinchStarts, 0);
    expect(scales, isEmpty);
    controller.dispose();
  });

  testWidgets('reports scale only after two touch pointers are down', (
    tester,
  ) async {
    final controller = ScrollController();
    var pinchStarts = 0;
    var pinchEnds = 0;
    final scales = <double>[];

    await tester.pumpWidget(
      buildHarness(
        controller: controller,
        onStart: () => pinchStarts++,
        onUpdate: scales.add,
        onEnd: () => pinchEnds++,
      ),
    );

    final first = await tester.startGesture(const Offset(150, 300), pointer: 1);
    expect(pinchStarts, 0);

    final second = await tester.startGesture(
      const Offset(250, 300),
      pointer: 2,
    );
    expect(pinchStarts, 1);

    await first.moveTo(const Offset(125, 300));
    await second.moveTo(const Offset(275, 300));
    await tester.pump();

    expect(scales, isNotEmpty);
    expect(scales.last, greaterThan(1));

    await first.up();
    await second.up();
    expect(pinchEnds, 1);
    controller.dispose();
  });

  testWidgets('two resting fingers never press the items under them', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final pressed = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TwoFingerPinchListener(
            onStart: () {},
            onUpdate: (_) {},
            onEnd: () {},
            child: ListView.builder(
              controller: controller,
              itemExtent: 80,
              itemCount: 30,
              itemBuilder: (context, index) => InkWell(
                onTap: () => pressed.add('tap $index'),
                onLongPress: () => pressed.add('hold $index'),
                child: Text('Track $index'),
              ),
            ),
          ),
        ),
      ),
    );

    final thumb = await tester.startGesture(const Offset(150, 280), pointer: 1);
    await tester.pump(const Duration(milliseconds: 100));
    final finger = await tester.startGesture(
      const Offset(250, 120),
      pointer: 2,
    );
    await tester.pump(const Duration(seconds: 1));
    await finger.moveBy(const Offset(40, -40));
    await finger.up();
    await thumb.up();
    await tester.pumpAndSettle();
    expect(pressed, isEmpty);
    expect(controller.offset, 0);

    await tester.tapAt(const Offset(150, 280));
    await tester.pumpAndSettle();
    await tester.longPressAt(const Offset(150, 280));
    await tester.pumpAndSettle();
    expect(pressed, ['tap 3', 'hold 3']);
  });

  testWidgets('a second thumb goes on scrolling while the first one lifts', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      buildHarness(
        controller: controller,
        onStart: () {},
        onUpdate: (_) {},
        onEnd: () {},
      ),
    );

    final first = await tester.startGesture(const Offset(150, 400), pointer: 1);
    await first.moveBy(const Offset(0, -40));
    await first.moveBy(const Offset(0, -60));
    await tester.pump();
    final before = controller.offset;
    expect(before, greaterThan(0));

    final second = await tester.startGesture(
      const Offset(300, 500),
      pointer: 2,
    );
    await first.up();
    await second.moveBy(const Offset(0, -40));
    await second.moveBy(const Offset(0, -100));
    await tester.pump();
    expect(controller.offset, greaterThan(before + 80));
    await second.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a trackpad pinches by its scale and scrolls without one', (
    tester,
  ) async {
    final controller = ScrollController();
    var pinchStarts = 0;
    var pinchEnds = 0;
    final scales = <double>[];

    await tester.pumpWidget(
      buildHarness(
        controller: controller,
        onStart: () => pinchStarts++,
        onUpdate: scales.add,
        onEnd: () => pinchEnds++,
      ),
    );

    final trackpad = await tester.createGesture(
      kind: PointerDeviceKind.trackpad,
    );
    await trackpad.panZoomStart(const Offset(200, 300));
    await trackpad.panZoomUpdate(
      const Offset(200, 300),
      pan: const Offset(0, -160),
    );
    await trackpad.panZoomEnd();
    await tester.pumpAndSettle();
    expect(controller.offset, greaterThan(0));
    expect(pinchStarts, 0);

    await trackpad.panZoomStart(const Offset(200, 300));
    await trackpad.panZoomUpdate(const Offset(200, 300), scale: 1.4);
    await trackpad.panZoomEnd();
    expect(pinchStarts, 1);
    expect(scales, [1.4]);
    expect(pinchEnds, 1);
    controller.dispose();
  });
}
