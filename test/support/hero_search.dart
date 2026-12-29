import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Mirrors the route's search for Heroes, which stops at a disabled HeroMode.
/// A list without flying covers should take only its outer wrappers to skip.
void expectHeroSearchSkipsList(WidgetTester tester, Finder list) {
  final root = tester.element(list);
  var visited = 0;
  void visit(Element element) {
    visited++;
    if (element.widget case HeroMode(enabled: false)) return;
    element.visitChildren(visit);
  }

  root.visitChildren(visit);
  expect(visited, lessThan(10));
  // Catch a future row that needs its own flight.
  expect(
    find.descendant(of: list, matching: find.byType(Hero, skipOffstage: false)),
    findsNothing,
  );
}
