import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/routes/card_entrance.dart';
import 'package:mornye/widgets/collection_scaffold.dart';

void main() {
  testWidgets('a page gets its scroll cache back in steps once it is in', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    Widget page({required bool opening}) => MaterialApp(
      home: CardEntrance(
        opening: opening,
        child: CollectionScrollView(
          controller: controller,
          slivers: [
            SliverList.builder(
              itemCount: 100,
              itemBuilder: (_, i) => SizedBox(height: 64, child: Text('$i')),
            ),
          ],
        ),
      ),
    );
    ScrollCacheExtent cache() => tester
        .renderObject<RenderViewport>(find.byType(Viewport))
        .scrollCacheExtent;
    int rows() => find.byType(Text, skipOffstage: false).evaluate().length;

    await tester.pumpWidget(page(opening: true));
    expect(cache(), const ScrollCacheExtent.pixels(0));
    var last = rows();
    await tester.pumpWidget(page(opening: false));
    for (var i = 0; i < 6; i++) {
      expect(rows() - last, lessThanOrEqualTo(1));
      last = rows();
      await tester.pump();
    }
    expect(
      cache(),
      const ScrollCacheExtent.pixels(RenderAbstractViewport.defaultCacheExtent),
    );
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
