import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/widgets/player_look/look_player.dart';

const _tile = ValueKey('part');
const _here = LookItem.box(40, 50, 60, 80);
const _there = LookItem.box(380, 150, 80, 120);

Widget _page(
  LookItem? item, {
  bool reduce = false,
  bool disable = false,
  VoidCallback? built,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: MediaQueryData(reduceMotion: reduce, disableAnimations: disable),
    child: Stack(
      children: [
        LookPlaced(
          item: item,
          shift: Offset.zero,
          jumps: false,
          builder: (context, item) {
            built?.call();
            return const ColoredBox(key: _tile, color: Colors.indigo);
          },
        ),
      ],
    ),
  ),
);

void main() {
  for (final reduce in [true, false]) {
    testWidgets('a moving part respects changed motion settings, iOS $reduce', (
      tester,
    ) async {
      await tester.pumpWidget(_page(_here));
      await tester.pumpWidget(_page(_there));
      await tester.pump(const Duration(milliseconds: 45));
      final part = find.byKey(_tile);
      expect(tester.getCenter(part).dx, inExclusiveRange(_here.cx, _there.cx));
      await tester.pumpWidget(_page(_there, reduce: reduce, disable: !reduce));
      expect(tester.getCenter(part), Offset(_there.cx, _there.cy));
      await tester.pumpWidget(_page(null, reduce: reduce, disable: !reduce));
      expect(part, findsNothing);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }

  testWidgets('fading a part keeps it built until the last frame', (
    tester,
  ) async {
    var builds = 0;
    void count() => builds++;
    await tester.pumpWidget(_page(_here, built: count));
    await tester.pumpWidget(_page(null, built: count));
    final before = builds;
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(microseconds: 8333));
    }
    final part = find.byKey(_tile);
    expect(part, findsOneWidget);
    expect(builds, before);
    final opacity = tester
        .widget<FadeTransition>(find.byType(FadeTransition))
        .opacity;
    expect(opacity.value, inExclusiveRange(0, 1));
    final caught = opacity.value;
    await tester.pumpWidget(_page(_here, built: count));
    expect(opacity.value, closeTo(caught, .001));
    await tester.pumpAndSettle();
    expect(opacity.value, 1);
    await tester.pumpWidget(_page(null, built: count));
    await tester.pumpAndSettle();
    expect(part, findsNothing);
  });
}
