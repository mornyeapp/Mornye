import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const settingsAdvancedKey = ValueKey('settings-advanced');

/// Opens the Advanced rows of a phone settings page; a page without them
/// (Mornye, a tablet) is left as it is.
Future<void> openSettingsAdvanced(WidgetTester tester) async {
  final advanced = find.byKey(settingsAdvancedKey);
  if (find.byKey(settingsAdvancedKey, skipOffstage: false).evaluate().isEmpty) {
    return;
  }
  await tester.scrollUntilVisible(
    advanced,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(advanced);
  await tester.pumpAndSettle();
}
