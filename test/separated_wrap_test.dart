import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/separated_wrap.dart';

void main() {
  Widget host({
    required double width,
    bool center = true,
    TextDirection direction = TextDirection.ltr,
  }) {
    return Directionality(
      textDirection: direction,
      child: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: width,
          child: Align(
            alignment: Alignment.topCenter,
            child: SeparatedWrap(
              center: center,
              runSpacing: 4,
              separator: const SizedBox(width: 10, height: 10),
              items: const [
                SizedBox(key: ValueKey('a'), width: 100, height: 20),
                SizedBox(key: ValueKey('b'), width: 100, height: 20),
                SizedBox(key: ValueKey('c'), width: 200, height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<bool> dotsPainted(WidgetTester tester) {
    final wrap = tester.renderObject<RenderSeparatedWrap>(
      find.byType(SeparatedWrap),
    );
    final painted = <RenderObject>{};
    wrap.visitChildrenForSemantics(painted.add);
    final dots = find.byWidgetPredicate(
      (widget) => widget is SizedBox && widget.width == 10,
    );
    return [
      for (final element in dots.evaluate())
        painted.contains(element.renderObject),
    ];
  }

  testWidgets('one line keeps every separator', (tester) async {
    await tester.pumpWidget(host(width: 500));

    expect(dotsPainted(tester), [true, true]);
    expect(tester.getSize(find.byType(SeparatedWrap)), const Size(420, 20));
    expect(tester.getTopLeft(find.byKey(const ValueKey('c'))).dy, 0);
  });

  testWidgets('no separator hangs where the items break', (tester) async {
    // Both first items and their dot fit; the third does not.
    await tester.pumpWidget(host(width: 300));

    expect(dotsPainted(tester), [true, false]);
    final wrap = tester.getRect(find.byType(SeparatedWrap));
    expect(wrap.size, const Size(210, 44));
    // Each run is centered on its own, with nothing counted for the lost dot.
    final a = tester.getRect(find.byKey(const ValueKey('a')));
    final b = tester.getRect(find.byKey(const ValueKey('b')));
    final c = tester.getRect(find.byKey(const ValueKey('c')));
    expect(a.left, wrap.left);
    expect(b.right, wrap.right);
    expect(c.top, wrap.top + 24);
    expect(c.center.dx, wrap.center.dx);
  });

  testWidgets('runs start at the leading edge when not centered', (
    tester,
  ) async {
    await tester.pumpWidget(host(width: 300, center: false));

    final wrap = tester.getRect(find.byType(SeparatedWrap));
    expect(tester.getRect(find.byKey(const ValueKey('c'))).left, wrap.left);

    await tester.pumpWidget(
      host(width: 300, center: false, direction: TextDirection.rtl),
    );
    final mirrored = tester.getRect(find.byType(SeparatedWrap));
    expect(
      tester.getRect(find.byKey(const ValueKey('a'))).right,
      mirrored.right,
    );
    expect(
      tester.getRect(find.byKey(const ValueKey('c'))).right,
      mirrored.right,
    );
  });

  testWidgets('a hidden separator takes no taps', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 150,
            child: SeparatedWrap(
              separator: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => taps++,
                child: const SizedBox(width: 60, height: 20),
              ),
              items: const [
                SizedBox(width: 100, height: 20),
                SizedBox(width: 100, height: 20),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tapAt(const Offset(10, 10));
    await tester.tapAt(const Offset(120, 10));
    expect(taps, 0);
  });
}
