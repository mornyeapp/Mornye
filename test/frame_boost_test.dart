import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/services/frame_boost.dart';

class _Session implements HintSession {
  final calls = <String>[];

  @override
  void target(int nanos) => calls.add('target $nanos');

  @override
  void reset() => calls.add('reset');

  @override
  void increase() => calls.add('increase');

  @override
  void report(int nanos) => calls.add('report $nanos');

  @override
  void close() => calls.add('close');
}

void main() {
  late _Session session;
  late FrameBoost boost;
  late int now;
  late double rate;
  late int opened;

  setUp(() {
    session = _Session();
    now = 5000000;
    rate = 120;
    opened = 0;
    boost = FrameBoost(
      open: (target) async {
        opened++;
        return session;
      },
      refreshRate: () => rate,
      clock: () => now,
    );
  });

  void frame(int micros) {
    boost.frameStarted();
    now += micros;
    boost.frameEnded();
  }

  Future<void> ready(WidgetTester tester) async {
    boost.allow(true);
    await tester.pump(FrameBoost.openDelay);
  }

  Future<void> finish(WidgetTester tester) async {
    boost.allow(false);
    await tester.pump(FrameBoost.closeDelay);
  }

  test('the target is half a frame at the display rate', () {
    expect(uiWorkTarget(120), 4166667);
    expect(uiWorkTarget(60), 8333333);
    expect(uiWorkTarget(0), uiWorkTarget(60));
    expect(uiWorkTarget(double.nan), uiWorkTarget(60));
  });

  testWidgets('a tap announces work and its frames report', (tester) async {
    await ready(tester);
    boost.touch();
    now += 80000;
    boost.act();
    frame(6000);
    expect(session.calls, ['reset', 'increase', 'report 6000000']);
    await finish(tester);
  });

  testWidgets('nothing is asked or reported at rest', (tester) async {
    await ready(tester);
    frame(6000);
    expect(session.calls, isEmpty);
    boost.touch();
    now += FrameBoost.tail.inMicroseconds;
    frame(6000);
    expect(session.calls, ['reset']);
    await finish(tester);
  });

  testWidgets('a moving finger asks once and keeps reporting', (tester) async {
    await ready(tester);
    for (var i = 0; i < 300; i++) {
      boost.touch();
      frame(8000);
    }
    expect(session.calls.where((call) => call == 'reset'), hasLength(1));
    expect(session.calls, hasLength(301));
    await finish(tester);
  });

  testWidgets('a light frame never asks for less speed', (tester) async {
    await ready(tester);
    boost.act();
    frame(1000);
    expect(session.calls, ['reset', 'report ${uiWorkTarget(120)}']);
    await finish(tester);
  });

  testWidgets('a list that runs on after the finger keeps reporting', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      FrameBoostScrolls(
        boost: boost,
        child: MaterialApp(
          home: ListView.builder(
            controller: controller,
            itemExtent: 60,
            itemCount: 400,
            itemBuilder: (context, index) => Text('Row $index'),
          ),
        ),
      ),
    );
    await ready(tester);

    // The app moves the list by itself: that starts and lengthens nothing.
    boost.act();
    now += FrameBoost.tail.inMicroseconds - 1;
    controller.jumpTo(300);
    await tester.pump();
    now += 1;
    frame(6000);
    expect(session.calls, ['reset']);

    boost.act();
    await tester.fling(find.byType(ListView), const Offset(0, -300), 2000);
    await tester.pump();
    now += FrameBoost.tail.inMicroseconds - 1;
    await tester.pump(const Duration(milliseconds: 50));
    now += FrameBoost.tail.inMicroseconds - 1;
    frame(6000);
    expect(session.calls.last, 'report 6000000');
    await tester.pumpAndSettle();
    now += FrameBoost.tail.inMicroseconds;
    final reports = session.calls.length;
    frame(6000);
    expect(session.calls, hasLength(reports));
    await finish(tester);
  });

  testWidgets('performance mode off stops it, on starts it again', (
    tester,
  ) async {
    await ready(tester);
    boost.want(false);
    boost.act();
    frame(6000);
    expect(session.calls, isEmpty);
    await tester.pump(FrameBoost.closeDelay);
    expect(session.calls, ['close']);

    // Coming back to the app does not turn it on.
    await ready(tester);
    expect(opened, 1);
    boost.want(true);
    await tester.pump(FrameBoost.openDelay);
    expect(opened, 2);
    boost.act();
    expect(session.calls, ['close', 'reset']);
    await finish(tester);
  });

  testWidgets('another display rate changes the target', (tester) async {
    await ready(tester);
    rate = 60;
    boost.touch();
    expect(session.calls, ['target 8333333', 'reset']);
    await finish(tester);
  });

  testWidgets('battery saver or leaving the app stops it at once', (
    tester,
  ) async {
    await ready(tester);
    boost.touch();
    boost.allow(false);
    boost.act();
    frame(6000);
    expect(session.calls, ['reset']);
    await tester.pump(FrameBoost.closeDelay);
    expect(session.calls, ['reset', 'close']);
    await ready(tester);
    expect(opened, 2);
    await finish(tester);
  });

  testWidgets('a short trip to another app keeps the session', (tester) async {
    await ready(tester);
    boost.allow(false);
    await tester.pump(const Duration(seconds: 5));
    await ready(tester);
    expect(opened, 1);
    expect(session.calls, isEmpty);
    await finish(tester);
  });

  testWidgets('a session that opens after the app left closes later', (
    tester,
  ) async {
    final slow = Completer<HintSession?>();
    boost = FrameBoost(open: (_) => slow.future, refreshRate: () => rate);
    await ready(tester);
    boost.allow(false);
    await tester.pump(FrameBoost.closeDelay);
    slow.complete(session);
    await tester.pump();
    await tester.pump(FrameBoost.closeDelay);
    expect(session.calls, ['close']);
  });

  testWidgets('a phone without support is asked once', (tester) async {
    boost = FrameBoost(
      open: (_) async {
        opened++;
        return null;
      },
      refreshRate: () => rate,
    );
    await ready(tester);
    boost.touch();
    await ready(tester);
    expect(opened, 1);
    await finish(tester);
  });
}
