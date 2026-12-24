import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/widgets/scroll_edge_fade.dart';

void main() {
  Future<void> pumpFade(WidgetTester tester, {required bool fadeContent}) =>
      tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 200,
              child: ScrollEdgeFade(
                fadeContent: fadeContent,
                size: 48,
                child: ListView(
                  children: [
                    for (var i = 0; i < 30; i++)
                      SizedBox(height: 40, child: Text('Line $i')),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

  testWidgets('fadeContent masks the content instead of overlaying it', (
    tester,
  ) async {
    await pumpFade(tester, fadeContent: true);
    await tester.pumpAndSettle();
    expect(find.byType(ShaderMask), findsOneWidget);
    expect(find.byType(DecoratedBox), findsNothing);
  });

  testWidgets('leading fades the start edge only once content is past it', (
    tester,
  ) async {
    final boundary = GlobalKey();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: boundary,
            child: SizedBox(
              width: 100,
              height: 200,
              child: ScrollEdgeFade(
                fadeContent: true,
                leading: true,
                size: 48,
                child: ListView(
                  controller: controller,
                  children: const [
                    SizedBox(
                      height: 1000,
                      child: ColoredBox(color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<(int, int)> alphas() async => (await tester.runAsync(() async {
      final image =
          await (boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary)
              .toImage();
      final bytes = (await image.toByteData())!;
      int at(int y) => bytes.getUint8((y * image.width + 50) * 4 + 3);
      final result = (at(1), at(100));
      image.dispose();
      return result;
    }))!;

    expect(await alphas(), (255, 255));
    controller.jumpTo(200);
    await tester.pumpAndSettle();
    final (edge, middle) = await alphas();
    expect(edge, lessThan(20));
    expect(middle, 255);
    controller.jumpTo(0);
    await tester.pumpAndSettle();
    expect(await alphas(), (255, 255));
  });

  testWidgets('the default fade paints the background over the edge', (
    tester,
  ) async {
    await pumpFade(tester, fadeContent: false);
    await tester.pumpAndSettle();
    expect(find.byType(ShaderMask), findsNothing);
  });
}
