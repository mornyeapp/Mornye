import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/mornye_letter_index.dart';

void main() {
  Future<List<String>> pumpIndex(WidgetTester tester, double height) async {
    final picked = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: MornyeLetterIndex.width,
            height: height,
            child: MornyeLetterIndex(onLetter: picked.add),
          ),
        ),
      ),
    );
    return picked;
  }

  testWidgets('a finger can move one letter before the next frame', (
    tester,
  ) async {
    final picked = await pumpIndex(tester, 432);
    final start = tester.getCenter(find.text('B'));
    final gesture = await tester.startGesture(start);
    expect(picked, ['B']);
    await gesture.moveBy(const Offset(0, 1));
    await gesture.moveTo(tester.getCenter(find.text('C')));
    await gesture.moveTo(start);
    await gesture.up();
    expect(picked, ['B', 'C', 'B']);
  });

  testWidgets('only the first finger leads until it lifts or is cancelled', (
    tester,
  ) async {
    final picked = await pumpIndex(tester, 432);
    final first = await tester.startGesture(tester.getCenter(find.text('D')));
    await tester.tap(find.text('R'));
    await first.moveTo(tester.getCenter(find.text('E')));
    await first.cancel();
    await tester.tap(find.text('F'), buttons: kSecondaryButton);
    await tester.tap(find.text('E'));
    expect(picked, ['D', 'E', 'E']);
  });

  testWidgets('a short index still hits each printed letter and both ends', (
    tester,
  ) async {
    for (final height in [296.0, 150.0, 98.0, 74.0, 62.0]) {
      final picked = await pumpIndex(tester, height);
      final labels = tester.widgetList<Text>(find.byType(Text));
      for (final label in labels) {
        await tester.tap(find.text(label.data!));
        expect(picked.last, label.data, reason: 'at height $height');
      }
      final bounds = tester.getRect(find.byType(MornyeLetterIndex));
      final finger = await tester.startGesture(
        bounds.topCenter + const Offset(0, 1),
      );
      final start = picked.length - 1;
      for (var dy = 1; dy < height; dy++) {
        await finger.moveTo(bounds.topCenter + Offset(0, dy.toDouble()));
      }
      await finger.up();
      expect(
        picked.skip(start),
        MornyeLetterIndex.letters,
        reason: 'at height $height',
      );
    }
  });
}
