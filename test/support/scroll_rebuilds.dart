import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Checks each of [titles] through a scroll using its unique text.
Future<void> expectStableTitlesWhileScrolling(
  WidgetTester tester,
  Set<String> titles,
) => expectStableWidgetsWhileScrolling(tester, titles.map(find.text));

/// Scrolls 96 logical pixels. The list should keep the tracked widgets as
/// newly exposed rows build and pinned headers move.
Future<void> expectStableWidgetsWhileScrolling(
  WidgetTester tester,
  Iterable<Finder> widgets,
) async {
  final mounted = <Element, Widget>{};
  for (final finder in widgets) {
    final element = tester.element(finder);
    mounted[element] = element.widget;
  }
  final first = widgets.first;
  final start = tester.getTopLeft(first);
  final scroll = Scrollable.of(mounted.keys.first).position;
  final offset = scroll.pixels;
  for (var frame = 1; frame <= 12; frame++) {
    scroll.jumpTo(offset + frame * 8);
    await tester.pump(const Duration(milliseconds: 8));
    mounted.forEach((element, widget) {
      expect(element.mounted, isTrue);
      expect(element.widget, same(widget));
    });
  }
  // A collapsing header can move a row farther than the scroll offset.
  expect(tester.getTopLeft(first).dy, lessThanOrEqualTo(start.dy - 96));
}
