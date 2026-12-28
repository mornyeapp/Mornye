import 'package:flutter_test/flutter_test.dart';

import 'tooltip_finder.dart';

/// Taps the selection bar action [label]. The bars keep some actions under
/// More, where a row drops a "(n)" count that the title already shows.
Future<void> tapSelectionAction(WidgetTester tester, String label) async {
  var action = find.text(label);
  if (action.evaluate().isEmpty) {
    // Mornye writes the word under its button.
    final word = find.text('More');
    await tester.tap(
      word.evaluate().isEmpty ? findByTooltip('More') : word.last,
    );
    await tester.pumpAndSettle();
    action = find.text(label);
    if (action.evaluate().isEmpty) {
      action = find.text(label.replaceFirst(RegExp(r' \(\d+\)$'), ''));
    }
  }
  await tester.ensureVisible(action);
  await tester.tap(action);
}
