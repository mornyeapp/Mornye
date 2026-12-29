import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/picture_sheet/sheet_frame.dart';
import 'package:mornye/widgets/picture_sheet/sheet_pen.dart';
import 'package:mornye/widgets/picture_sheet/sheet_stage.dart';

class _Probe extends SheetPicture {
  const _Probe(this.read);

  final void Function(SheetPen) read;

  @override
  void paint(SheetPen pen, Rect room) => read(pen);
}

Widget _sheet(
  SheetPicture picture, {
  bool fills = false,
  bool reduced = false,
  bool muted = false,
  SheetMoment moment = SheetMoment.offer,
  MaterialMotionTier tier = MaterialMotionTier.flagship,
  Size screen = const Size(400, 860),
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: MediaQueryData(size: screen, disableAnimations: reduced),
    child: MaterialMotionScope(
      tier: tier,
      child: TickerMode(
        enabled: !muted,
        child: Center(
          child: Builder(
            builder: (context) => PictureSheetFrame(
              shape: PictureSheetShape.of(context),
              fills: fills,
              picture: SheetStage(picture: picture, moment: moment),
              words: const SizedBox(height: 220),
            ),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  setUp(() => debugDesktopPlatformOverride = false);
  tearDown(() => debugDesktopPlatformOverride = null);

  const frame = Duration(milliseconds: 16);

  testWidgets('a full page rests the hidden picture until Back', (
    tester,
  ) async {
    var painted = 0;
    final picture = _Probe((_) => painted++);
    await tester.pumpWidget(_sheet(picture));
    await tester.pumpWidget(_sheet(picture, fills: true));
    await tester.pump();
    await tester.pump(frame);
    expect(
      tester.getSize(find.byType(SheetStage)).height,
      inExclusiveRange(0, 208),
    );
    for (var i = 0; i < 120; i++) {
      await tester.pump(frame);
    }
    expect(tester.getSize(find.byType(SheetStage)).height, 0);
    expect(tester.binding.transientCallbackCount, 0);
    final hidden = painted;
    await tester.pumpWidget(_sheet(picture));
    await tester.pump();
    await tester.pump(frame);
    await tester.pump(frame);
    expect(painted, greaterThan(hidden));
    expect(tester.binding.transientCallbackCount, greaterThan(0));
  });

  testWidgets('a full page with the picture beside it still moves', (
    tester,
  ) async {
    var painted = 0;
    final picture = _Probe((_) => painted++);
    await tester.pumpWidget(
      _sheet(picture, fills: true, screen: const Size(860, 400)),
    );
    final first = painted;
    await tester.pump(frame);
    expect(painted, greaterThan(first));
  });

  for (final low in [false, true]) {
    final mode = low ? 'low tier' : 'reduced motion';
    testWidgets('no scheduled picture frames in $mode', (tester) async {
      var painted = 0;
      await tester.pumpWidget(
        _sheet(
          _Probe((_) => painted++),
          reduced: !low,
          tier: low ? MaterialMotionTier.low : MaterialMotionTier.flagship,
        ),
      );
      expect(painted, 1);
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pump(frame);
      expect(painted, 1);
    });
  }

  testWidgets('leaving reduced motion never replays a finished entrance', (
    tester,
  ) async {
    late double arrival;
    late double since;
    final picture = _Probe((pen) {
      arrival = pen.arrival(.12, 200, .56);
      since = pen.since;
    });
    await tester.pumpWidget(_sheet(picture, reduced: true));
    await tester.pumpWidget(
      _sheet(picture, reduced: true, moment: SheetMoment.working),
    );
    expect(arrival, 1);
    await tester.pumpWidget(_sheet(picture, moment: SheetMoment.working));
    expect(arrival, 1);
    expect(since, greaterThan(2.4));
    await tester.pumpWidget(_sheet(picture, moment: SheetMoment.done));
    expect(arrival, 1);
    expect(since, 0);
    await tester.pump(frame);
    expect(since, greaterThan(0));
  });

  testWidgets('reducing motion finishes an interrupted resize at once', (
    tester,
  ) async {
    final picture = _Probe((_) {});
    await tester.pumpWidget(_sheet(picture));
    await tester.pumpWidget(_sheet(picture, fills: true));
    await tester.pump();
    await tester.pump(frame);
    expect(
      tester.getSize(find.byType(SheetStage)).height,
      inExclusiveRange(0, 208),
    );
    await tester.pumpWidget(_sheet(picture, fills: true, reduced: true));
    expect(tester.getSize(find.byType(SheetStage)).height, 0);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('a muted picture resumes without spending its hidden time', (
    tester,
  ) async {
    var time = 0.0;
    final picture = _Probe((pen) => time = pen.open);
    await tester.pumpWidget(_sheet(picture));
    await tester.pump();
    await tester.pump(frame);
    final before = time;
    expect(before, greaterThan(0));
    await tester.pumpWidget(_sheet(picture, muted: true));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpWidget(_sheet(picture));
    await tester.pump(frame);
    expect(time, before);
    await tester.pump(frame);
    expect(time, greaterThan(before));
  });
}
