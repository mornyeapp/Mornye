import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/widgets/lyric_line_scroller.dart';

const _text =
    '01234567890123456789012345678901234567890123456789'
    '01234567890123456789012345678901234567890123456789';
const _style = TextStyle(fontSize: 10, height: 1);
const _frame = Duration(microseconds: 8333);

Widget _line({
  bool reduced = false,
  bool visible = true,
  bool advancing = true,
  double speed = 1,
  Duration position = const Duration(seconds: 3),
}) => MediaQuery(
  data: MediaQueryData(disableAnimations: reduced),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: TickerMode(
      enabled: visible,
      child: Center(
        child: SizedBox(
          width: 200,
          child: LyricLineScroller(
            text: _text,
            style: _style,
            start: Duration.zero,
            end: const Duration(seconds: 10),
            position: position,
            advancing: advancing,
            speed: speed,
            child: const Text(_text, style: _style, maxLines: 1),
          ),
        ),
      ),
    ),
  ),
);

double _offset(WidgetTester tester) =>
    tester.getTopLeft(find.byType(LyricLineScroller)).dx -
    tester.getTopLeft(find.text(_text)).dx;

void main() {
  testWidgets('sliding the lyric preview never rebuilds its viewport', (
    tester,
  ) async {
    await tester.pumpWidget(_line());
    await tester.pump();
    final start = _offset(tester);
    var builds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.findAncestorWidgetOfExactType<LyricLineScroller>() != null) {
        builds++;
      }
    };
    try {
      for (var i = 0; i < 24; i++) {
        await tester.pump(_frame);
      }
    } finally {
      debugOnRebuildDirtyWidget = previous;
    }
    expect(_offset(tester), greaterThan(start));
    expect(builds, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('reduced motion wakes only for half-width steps', (tester) async {
    await tester.pumpWidget(_line(reduced: true));
    await tester.pump();
    expect(_offset(tester), 200);
    var frames = 0;
    for (var i = 0; i < 240; i++) {
      await tester.binding.delayed(_frame);
      if (tester.binding.hasScheduledFrame) frames++;
      await tester.pump();
      expect(_offset(tester) % 100, 0);
    }
    expect(_offset(tester), 400);
    expect(frames, 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a backward seek between steps follows elapsed song time', (
    tester,
  ) async {
    await tester.pumpWidget(_line(reduced: true));
    await tester.pump(const Duration(milliseconds: 1500));
    expect(_offset(tester), 300);
    // The last step was at 3.70 s, but playback has reached 4.50 s.
    await tester.pumpWidget(
      _line(reduced: true, position: const Duration(milliseconds: 2970)),
    );
    expect(_offset(tester), 200);
    await tester.binding.delayed(const Duration(milliseconds: 720));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pump(const Duration(milliseconds: 20));
    expect(_offset(tester), 300);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('stepped lyrics distinguish late reports at the old speed', (
    tester,
  ) async {
    await tester.pumpWidget(_line(reduced: true, speed: 2));
    await tester.pump(const Duration(milliseconds: 360));
    expect(_offset(tester), 300);
    // 720 ms behind is still a late report, even as the speed changes.
    await tester.pumpWidget(_line(reduced: true, speed: 3));
    expect(_offset(tester), 300);
    await tester.pump(const Duration(milliseconds: 260));
    // This report is 780 ms behind playback at 3x. Use the new 1x only
    // to time the next step.
    await tester.pumpWidget(_line(reduced: true));
    expect(_offset(tester), 200);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('stepped lyrics follow speed, pause, seek and visibility', (
    tester,
  ) async {
    await tester.pumpWidget(_line(reduced: true, speed: 2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 340));
    expect(_offset(tester), 200);
    await tester.pump(const Duration(milliseconds: 20));
    expect(_offset(tester), 300);
    await tester.pumpWidget(
      _line(
        reduced: true,
        advancing: false,
        position: const Duration(seconds: 7),
      ),
    );
    await tester.pump(const Duration(seconds: 3));
    expect(_offset(tester), 600);
    await tester.pumpWidget(_line(reduced: true, visible: false));
    await tester.pump();
    await tester.binding.delayed(const Duration(seconds: 2));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(_line(reduced: true));
    await tester.pump(const Duration(seconds: 1));
    expect(_offset(tester), 300);
    await tester.pumpWidget(const SizedBox());
  });
}
