import 'package:flutter_test/flutter_test.dart';

/// Runs [count] frames of 50 ms. A sheet or menu moves on a spring that
/// starts a frame late, so one long pump leaves it where it was.
Future<void> pumpFrames(WidgetTester tester, [int count = 20]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}
