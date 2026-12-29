import 'package:flutter_test/flutter_test.dart';

/// Asks for no motion. The pictures of the Material sheets move as long as
/// they show, which `pumpAndSettle` would wait for.
void reduceMotion(WidgetTester tester) {
  final dispatcher = tester.platformDispatcher;
  dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
    disableAnimations: true,
  );
  addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
}
