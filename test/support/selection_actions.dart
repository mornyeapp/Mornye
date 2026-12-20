import 'package:flutter_test/flutter_test.dart';

import 'tooltip_finder.dart';

/// Taps the selection bar action [label]. The panel shows every action; the
/// Material bar keeps some under More, where a row drops a "(n)" count that
/// its title already shows.
Future<void> tapSelectionAction(WidgetTester tester, String label) async {
  var action = find.text(label);
  if (action.evaluate().isEmpty) {
    await tester.tap(findByTooltip('More'));
    await tester.pumpAndSettle();
    action = find.text(label);
    if (action.evaluate().isEmpty) {
      action = find.text(label.replaceFirst(RegExp(r' \(\d+\)$'), ''));
    }
  }
  await tester.ensureVisible(action);
  await tester.tap(action);
}
