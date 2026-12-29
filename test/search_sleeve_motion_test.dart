import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/search_sleeves/field_travel.dart';
import 'package:mornye/widgets/search_sleeves/sleeve_button.dart';
import 'package:mornye/widgets/search_sleeves/sleeve_face.dart';
import 'package:mornye/widgets/search_sleeves/sleeve_stack.dart';

import 'support/counting_list.dart';
import 'support/painted_objects.dart';
import 'support/pump_frames.dart';

Widget _stack({
  required List<Object> ids,
  ScrollController? controller,
  int open = 0,
  double closed = 76,
  double opened = 330,
  double endInset = 0,
  Axis axis = Axis.vertical,
  Object? batch,
  bool still = false,
  MaterialMotionTier tier = MaterialMotionTier.flagship,
  ValueChanged<List<int>>? onPicked,
  bool Function(int index)? canPick,
  TextDirection direction = TextDirection.ltr,
  void Function(int, SleevePose)? built,
}) => MaterialApp(
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: still),
    child: Directionality(textDirection: direction, child: child!),
  ),
  home: MaterialMotionScope(
    tier: tier,
    child: SleeveStack(
      ids: ids,
      controller: controller,
      open: open,
      closed: closed,
      opened: opened,
      endInset: endInset,
      batch: batch,
      axis: axis,
      onPicked: onPicked,
      canPick: canPick ?? (i) => i != 2,
      itemBuilder: (context, index, view) {
        built?.call(index, view.pose);
        return ColoredBox(key: ValueKey(index), color: Colors.teal);
      },
    ),
  ),
);

Future<Color> _pixel(WidgetTester tester, Key key, (int, int) at) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  return (await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = (await image.toByteData())!;
    final i = (at.$2 * image.width + at.$1) * 4;
    image.dispose();
    return Color.fromARGB(
      data.getUint8(i + 3),
      data.getUint8(i),
      data.getUint8(i + 1),
      data.getUint8(i + 2),
    );
  }))!;
}

void main() {
  testWidgets('the field leaves from its place at another interface size', (
    tester,
  ) async {
    const left = Offset(120, 300);
    final key = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Transform.scale(
          scale: 1.2,
          alignment: Alignment.topLeft,
          child: Align(
            alignment: Alignment.topLeft,
            child: FieldTravel(
              key: key,
              from: left & const Size(200, 40),
              travel: const AlwaysStoppedAnimation(0),
              child: const SizedBox(key: ValueKey('field'), height: 40),
            ),
          ),
        ),
      ),
    );
    final shown = tester.getTopLeft(find.byKey(const ValueKey('field')));
    expect(shown, offsetMoreOrLessEquals(left));
    expect(FieldTravel.shownOf(key)!.topLeft, offsetMoreOrLessEquals(left));
  });

  testWidgets('the low tier skips entrance motion and still opens sleeves', (
    tester,
  ) async {
    final ids = List.generate(20, (i) => i);
    Future<void> show(MaterialMotionTier tier, int open) =>
        tester.pumpWidget(_stack(ids: ids, tier: tier, open: open));
    double start(int i) => tester.getTopLeft(find.byKey(ValueKey(i))).dy;
    await show(MaterialMotionTier.mid, 0);
    expect(start(0), greaterThan(0));
    await show(MaterialMotionTier.low, 0);
    expect(start(0), 0);
    expect(start(1), 330);
    await show(MaterialMotionTier.low, 1);
    await pumpFrames(tester, 3);
    expect(start(1), inExclusiveRange(76, 330));
    await tester.pumpAndSettle();
    expect(start(1), 76);
    expect(start(2), 406);
  });

  testWidgets('sliding a sleeve into place keeps its painted face', (
    tester,
  ) async {
    await tester.pumpWidget(_stack(ids: List.generate(20, (i) => i)));
    await tester.pump(const Duration(milliseconds: 50));
    final face = find.byKey(const ValueKey(0));
    final before = tester.getTopLeft(face);
    final painted = await paintedObjects(() => pumpFrames(tester, 6));
    expect(tester.getTopLeft(face).dy, lessThan(before.dy));
    final cover = tester.renderObject(face);
    expect(painted.where((object) => object == cover), isEmpty);
  });

  for (final axis in Axis.values) {
    testWidgets('nothing shows past the last sleeve as they arrive '
        '(${axis.name})', (tester) async {
      tester.view.physicalSize = const Size(800, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const picture = ValueKey('picture');
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: picture,
            child: ColoredBox(
              color: Colors.white,
              child: SleeveStack(
                ids: const [0, 1, 2, 3],
                closed: 60,
                axis: axis,
                lastTail: 40,
                itemBuilder: (context, index, view) =>
                    ColoredBox(key: ValueKey(index), color: Colors.teal),
              ),
            ),
          ),
        ),
      );
      final last = find.byKey(const ValueKey(3));
      final down = axis == Axis.vertical;
      // Its own 60, and what the last one of a column runs on for.
      final length = down ? 100 : 60;
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final start = tester.getTopLeft(last);
        final past = ((down ? start.dy : start.dx) + length + 4).round();
        if (past >= 800) continue;
        final at = down ? (400, past) : (past, 400);
        // The page, under no more than the last sleeve's gray shadow.
        final color = await _pixel(tester, picture, at);
        expect(color.r, moreOrLessEquals(color.b, epsilon: .02));
      }
      expect(
        tester.getTopLeft(last),
        down ? const Offset(0, 180) : const Offset(180, 0),
      );
    });
  }

  for (final axis in Axis.values) {
    testWidgets('a deep scroll visits only nearby sleeves (${axis.name})', (
      tester,
    ) async {
      final ids = CountingList<Object>(List.generate(2000, (i) => i));
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _stack(ids: ids, controller: controller, axis: axis),
      );
      await tester.pumpAndSettle();
      ids.reads = 0;
      // One open sleeve, then 999 closed ones and 3 pixels of the next.
      controller.jumpTo(330 + 999 * 76 + 3);
      await tester.pump();
      double start(int index) {
        final offset = tester.getTopLeft(find.byKey(ValueKey(index)));
        return axis == Axis.vertical ? offset.dy : offset.dx;
      }

      expect(start(1000), 0);
      expect(start(1001), 73);
      expect(ids.reads, lessThan(300));
    });
  }

  testWidgets(
    'a long search releases old closed sleeves but keeps the open one',
    (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final ids = List.generate(2000, (i) => i);
      final poses = <int, SleevePose>{};
      Future<void> show(int open) => tester.pumpWidget(
        _stack(
          ids: ids,
          controller: controller,
          open: open,
          built: (i, pose) => poses[i] = pose,
        ),
      );
      await show(0);
      await tester.pumpAndSettle();
      final first = poses[0]!;
      final closed = poses[1]!;
      for (var i = 1; i < 30; i++) {
        controller.jumpTo(760.0 * i);
        await tester.pump();
      }
      expect(poses.length, greaterThan(280));
      controller.jumpTo(0);
      await tester.pumpAndSettle();
      expect(poses[0], same(first));
      expect(poses[1], isNot(same(closed)));
      expect(tester.getTopLeft(find.byKey(const ValueKey(1))).dy, 330);
      final back = poses[1]!;
      await show(1);
      await tester.pumpAndSettle();
      expect(poses[1], same(back));
      expect(back.open.value, 1);
      expect(first.open.value, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('an interrupted opening and resize keep exact sleeve positions', (
    tester,
  ) async {
    final ids = List.generate(2000, (i) => i);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    Future<void> open(int index, double height, {bool still = false}) =>
        tester.pumpWidget(
          _stack(
            ids: ids,
            controller: controller,
            open: index,
            opened: height,
            still: still,
          ),
        );
    double start(int i) => tester.getTopLeft(find.byKey(ValueKey(i))).dy;
    await open(0, 330);
    await tester.pumpAndSettle();
    await open(1, 330);
    await pumpFrames(tester, 3);
    expect(start(1), inExclusiveRange(76, 330));
    expect(start(2), moreOrLessEquals(406));
    await open(2, 206);
    await pumpFrames(tester, 3);
    expect(start(1), inExclusiveRange(76, 330));
    expect(start(3), inExclusiveRange(358, 482));
    await open(2, 206, still: true);
    await tester.pump();
    expect(start(1), 76);
    expect(start(2), 152);
    expect(start(3), 358);
    expect(controller.position.maxScrollExtent, 1999 * 76 + 206 - 600);
  });

  testWidgets('a reordered result keeps its size and a fresh batch resets', (
    tester,
  ) async {
    final ids = List.generate(2000, (i) => i);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    Future<void> show(List<int> items, int open, int batch) async {
      await tester.pumpWidget(
        _stack(ids: items, controller: controller, open: open, batch: batch),
      );
      await pumpFrames(tester, 50);
      expect(tester.binding.hasScheduledFrame, isFalse);
    }

    double start(int i) => tester.getTopLeft(find.byKey(ValueKey(i))).dy;

    await show(ids, 2, 0);
    expect(start(3), 482);
    await show([-1, ...ids], 3, 0);
    expect(start(3), 228);
    expect(start(4), 558);
    controller.jumpTo(330 + 999 * 76 + 3);
    await tester.pump();
    expect(start(1001), 73);
    await show([-1, ...ids, 2000], 3, 0);
    expect(start(1001), 73);
    await show(ids, 0, 1);
    expect(controller.offset, 0);
    expect(start(0), 0);
    expect(start(1), 330);
    controller.jumpTo(2100);
    await tester.pump();
    await show([...ids], 0, 2);
    expect(controller.offset, 0);
    expect(start(0), 0);
    await tester.pumpWidget(
      _stack(ids: ids, controller: controller, open: 14, batch: 2),
    );
    await pumpFrames(tester, 5);
    expect(controller.offset, greaterThan(0));
    await show(ids, 0, 3);
    expect(controller.offset, 0);
    expect(start(1), 330);
  });

  for (final drag in [false, true]) {
    final name = drag ? 'keeps a drag' : 'stops an earlier reveal';
    testWidgets('opening a sleeve already in view $name', (tester) async {
      final ids = List.generate(120, (i) => i);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Future<void> show(int open) => tester.pumpWidget(
        _stack(ids: ids, controller: controller, open: open),
      );
      await show(0);
      await tester.pumpAndSettle();
      await show(7);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 12));
      final gesture = drag
          ? await tester.startGesture(const Offset(400, 350))
          : null;
      if (gesture != null) {
        await gesture.moveBy(const Offset(0, -25));
        await tester.pump();
      }
      final offset = controller.offset;
      expect(offset, inExclusiveRange(0, 76));
      await show(1);
      if (gesture != null) {
        await gesture.moveBy(const Offset(0, -16));
        await tester.pump();
        expect(controller.offset, greaterThan(offset));
        await gesture.cancel();
      }
      await tester.pumpAndSettle();
      if (!drag) expect(controller.offset, offset);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey(1))).dy,
        closeTo(76 - controller.offset, .01),
      );
    });
  }

  testWidgets('a reveal follows the viewport while it shrinks', (tester) async {
    final ids = List.generate(120, (i) => i);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Future<void> show(int open) =>
        tester.pumpWidget(_stack(ids: ids, controller: controller, open: open));
    await show(0);
    await tester.pumpAndSettle();
    await show(14);
    await pumpFrames(tester, 5);
    expect(controller.offset, greaterThan(0));
    // A keyboard changes the space on several consecutive frames.
    for (final height in [560.0, 520.0, 480.0]) {
      final before = controller.offset;
      await tester.binding.setSurfaceSize(Size(800, height));
      await tester.pump(const Duration(milliseconds: 16));
      expect(controller.offset, greaterThan(before));
    }
    await tester.pumpAndSettle();
    expect(controller.offset, closeTo(14 * 76 + 330 + 76 * .8 - 480, .01));
    expect(
      tester.getTopLeft(find.byKey(const ValueKey(15))).dy,
      closeTo(480 - 76 * .8, .01),
    );
    controller.jumpTo(400);
    await tester.binding.setSurfaceSize(const Size(800, 420));
    await tester.pumpAndSettle();
    expect(controller.offset, 400);
  });

  for (final (change, closed, opened, inset) in [
    ('height', 82.0, 600.0, 24.0),
    ('text scale', 96.0, 440.0, 24.0),
    ('end inset', 82.0, 440.0, 104.0),
  ]) {
    testWidgets('a horizontal reveal follows a change in $change', (
      tester,
    ) async {
      final ids = List.generate(120, (i) => i);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(900, 600));
      Future<void> show(int open, {bool resized = false}) => tester.pumpWidget(
        _stack(
          ids: ids,
          controller: controller,
          axis: Axis.horizontal,
          open: open,
          closed: resized ? closed : 82,
          opened: resized ? opened : 440,
          endInset: resized ? inset : 24,
        ),
      );
      await show(0);
      await tester.pumpAndSettle();
      await show(14);
      await pumpFrames(tester, 5);
      expect(controller.offset, greaterThan(0));
      // A taller window gives the cover more width on the same shelf.
      if (change == 'height') {
        await tester.binding.setSurfaceSize(const Size(900, 860));
      }
      await show(14, resized: true);
      await tester.pumpAndSettle();
      expect(controller.position.viewportDimension, 900);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey(15))).dx,
        closeTo(900 - inset - closed * .8, .01),
      );
      controller.jumpTo(400);
      await show(14);
      await tester.pumpAndSettle();
      expect(controller.offset, 400);
    });
  }

  for (final reason in ['a drag', 'a tab switch', 'another scroll']) {
    testWidgets('a resize leaves a reveal interrupted by $reason alone', (
      tester,
    ) async {
      final ids = List.generate(120, (i) => i);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Future<void> show(int open, {bool enabled = true}) => tester.pumpWidget(
        TickerMode(
          enabled: enabled,
          child: _stack(ids: ids, controller: controller, open: open),
        ),
      );
      await show(0);
      await tester.pumpAndSettle();
      await show(14);
      await pumpFrames(tester, 5);
      if (reason == 'a tab switch') await show(14, enabled: false);
      await tester.binding.setSurfaceSize(const Size(800, 480));
      await tester.pump();
      // The viewport has changed, but the reveal has not retargeted yet.
      final drag = reason == 'a drag'
          ? await tester.startGesture(const Offset(400, 350))
          : null;
      if (drag != null) await drag.moveBy(const Offset(0, -32));
      if (reason == 'another scroll') {
        unawaited(
          controller.animateTo(
            400,
            duration: const Duration(milliseconds: 200),
            curve: Curves.linear,
          ),
        );
      }
      final before = controller.offset;
      if (reason == 'a tab switch') await show(14);
      await tester.pumpAndSettle();
      expect(controller.offset, reason == 'another scroll' ? 400 : before);
      if (drag != null) {
        await drag.moveBy(const Offset(0, -16));
        await tester.pump();
        expect(controller.offset, greaterThan(before));
        await drag.cancel();
      }
    });
  }

  testWidgets('reduced motion finishes revealing an opened sleeve', (
    tester,
  ) async {
    final ids = List.generate(120, (i) => i);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    Future<void> show(int open, {bool still = false}) => tester.pumpWidget(
      _stack(ids: ids, controller: controller, open: open, still: still),
    );
    await show(0);
    await tester.pumpAndSettle();
    await show(14);
    await pumpFrames(tester, 5);
    await show(14, still: true);
    final offset = controller.offset;
    await tester.pump(const Duration(milliseconds: 180));
    expect(controller.offset, offset);
    // The next sleeve covers the open sleeve's tail below the face.
    expect(
      tester.getTopLeft(find.byKey(const ValueKey(15))).dy,
      closeTo(600 - 76 * .8, .01),
    );
  });

  for (final (change, kind) in [
    ('batch', PointerDeviceKind.touch),
    ('order', PointerDeviceKind.touch),
    ('results', PointerDeviceKind.touch),
    ('TickerMode', PointerDeviceKind.touch),
    ('visibility', PointerDeviceKind.touch),
    ('batch', PointerDeviceKind.mouse),
  ]) {
    testWidgets('a pending ${kind.name} stroke stops on a change in $change', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final picked = <List<int>>[];
      var ids = List.generate(120, (i) => i);
      var batch = 1;
      Future<void> show({bool enabled = true}) => tester.pumpWidget(
        TickerMode(
          enabled: enabled,
          // A tap competes with the mouse drag until it moves.
          child: GestureDetector(
            onTap: () {},
            child: _stack(
              ids: ids,
              batch: batch,
              controller: controller,
              open: 100,
              canPick: (_) => true,
              onPicked: picked.add,
            ),
          ),
        ),
      );
      Future<TestGesture> start() async {
        final hand = await tester.startGesture(
          const Offset(200, 120),
          kind: kind,
        );
        await tester.pump(const Duration(milliseconds: 200));
        return hand;
      }

      Future<void> finish(TestGesture hand) async {
        await tester.pump(const Duration(milliseconds: 220));
        await hand.moveTo(const Offset(200, 350));
        await tester.pump(const Duration(milliseconds: 16));
        await hand.up();
        await tester.pumpAndSettle();
      }

      await show();
      await tester.pumpAndSettle();
      controller.jumpTo(760);
      await tester.pump();
      if (change == 'visibility') await show(enabled: false);
      final first = await start();
      if (change == 'batch' || change == 'results') batch++;
      if (change == 'order') ids = ids.reversed.toList();
      if (change == 'results') ids = List.generate(120, (i) => i + 120);
      if (change == 'TickerMode') await show(enabled: false);
      await show();
      if (change == 'results') {
        // A second finger cannot renew the first one's pending hold.
        final other = await tester.startGesture(const Offset(400, 220));
        await other.up();
      }
      await finish(first);
      expect(picked, isEmpty);
      expect(controller.offset, batch == 2 ? 0 : 760);

      final fresh = await start();
      ids = [...ids];
      await show();
      await finish(fresh);
      expect(picked.single, batch == 2 ? [1, 2, 3, 4] : [11, 12, 13, 14]);
    });
  }

  testWidgets('a long stroke checks only the changed range until release', (
    tester,
  ) async {
    final picked = <List<int>>[];
    var checks = 0;
    var blocked = -1;
    await tester.pumpWidget(
      _stack(
        ids: List.generate(2000, (i) => i),
        open: 900,
        onPicked: picked.add,
        canPick: (index) {
          checks++;
          return index != blocked;
        },
      ),
    );
    await tester.pumpAndSettle();
    final hand = await tester.startGesture(const Offset(200, 120));
    await tester.pump(const Duration(milliseconds: 450));
    await hand.moveTo(const Offset(200, 580));
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 34));
    }
    // A download can start while its sleeve is already in the stroke.
    blocked = 3;
    await hand.up();
    await tester.pumpAndSettle();
    expect(picked.single.length, greaterThan(30));
    expect(checks, 2 * (picked.single.length + 1));
    expect(picked.single, isNot(contains(blocked)));
  });

  testWidgets('a reversed stroke keeps eligible songs and can rest mid-drag', (
    tester,
  ) async {
    final picked = <List<int>>[];
    final ids = CountingList<Object>(List.generate(2000, (i) => i));
    await tester.pumpWidget(
      _stack(
        ids: ids,
        open: 10,
        direction: TextDirection.rtl,
        onPicked: picked.add,
      ),
    );
    await tester.pumpAndSettle();
    ids.reads = 0;
    final touch = await tester.startGesture(const Offset(200, 265));
    await tester.pump(const Duration(milliseconds: 500));
    await touch.moveTo(const Offset(200, 445));
    await pumpFrames(tester, 40);
    expect(tester.getTopLeft(find.byKey(const ValueKey(3))).dx, 26);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await touch.moveTo(const Offset(200, 117));
    await pumpFrames(tester, 3);
    await touch.up();
    await tester.pumpAndSettle();
    expect(picked, [
      [1, 3],
    ]);
    expect(ids.reads, lessThan(2000));
  });

  testWidgets('a resting stroke wakes again when dragged to an edge', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final picked = <List<int>>[];
    await tester.pumpWidget(
      _stack(
        ids: List.generate(500, (i) => i),
        open: 100,
        controller: controller,
        onPicked: picked.add,
      ),
    );
    await tester.pumpAndSettle();
    final touch = await tester.startGesture(const Offset(200, 265));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(controller.offset, 0);
    await touch.moveTo(const Offset(200, 580));
    await pumpFrames(tester, 20);
    expect(controller.offset, greaterThan(100));
    await touch.up();
    await tester.pumpAndSettle();
    expect(picked.single.first, 3);
    expect(picked.single.last, greaterThan(7));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  for (final axis in Axis.values) {
    testWidgets('a closed ${axis.name} sleeve rests just beyond the edge', (
      tester,
    ) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SleeveStack(
            ids: List.generate(20, (i) => i),
            controller: scroll,
            axis: axis,
            open: 1,
            closed: 76,
            opened: 330,
            itemBuilder: (_, index, view) => index == 0
                ? SleeveFace(
                    view: view,
                    title: 'Song',
                    subtitle: 'Artist',
                    cover: null,
                    onTap: () {},
                    band: (_, _) => SleeveFill(
                      axis: flipAxis(axis),
                      value: .5,
                      child: const ColoredBox(color: Colors.teal),
                    ),
                  )
                : const ColoredBox(color: Colors.blue),
          ),
        ),
      );
      await pumpFrames(tester, 40);
      expect(DecorativePhase.debugClockRunning, isTrue);
      final fill = find.byType(SleeveFill, skipOffstage: false);
      scroll.jumpTo(180);
      await pumpFrames(tester, 3);
      final end = tester.getBottomRight(fill);
      expect(axis == Axis.horizontal ? end.dx : end.dy, lessThan(0));
      expect(DecorativePhase.debugClockRunning, isFalse);
      scroll.jumpTo(0);
      await pumpFrames(tester, 3);
      expect(DecorativePhase.debugClockRunning, isTrue);
    });
  }

  testWidgets('a download wave rests when the edge cannot be seen', (
    tester,
  ) async {
    Future<void> show(
      double value, {
      bool enabled = true,
      MaterialMotionTier tier = MaterialMotionTier.high,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MaterialMotionScope(
            tier: tier,
            child: TickerMode(
              enabled: enabled,
              child: SleeveFill(
                value: value,
                child: const ColoredBox(color: Colors.teal),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
    }

    await show(0);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(DecorativePhase.debugClockRunning, isFalse);
    await show(.5);
    expect(DecorativePhase.debugClockRunning, isTrue);
    final cover = tester.renderObject(find.byType(ColoredBox).last);
    final painted = await paintedObjects(() => pumpFrames(tester, 6));
    expect(painted, contains(cover));
    await show(.5, enabled: false);
    expect(DecorativePhase.debugClockRunning, isFalse);
    await show(.5, tier: MaterialMotionTier.mid);
    expect(DecorativePhase.debugClockRunning, isFalse);
    await show(.5, tier: MaterialMotionTier.low);
    expect(DecorativePhase.debugClockRunning, isFalse);
    final clipper = tester
        .widget<ClipPath>(
          find.descendant(
            of: find.byType(SleeveFill),
            matching: find.byType(ClipPath),
          ),
        )
        .clipper!;
    expect(
      clipper.getClip(const Size(200, 40)).getBounds(),
      const Rect.fromLTWH(0, 0, 100, 40),
    );
    await show(1);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(DecorativePhase.debugClockRunning, isFalse);
  });
}
