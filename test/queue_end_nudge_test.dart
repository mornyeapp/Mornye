import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/services/music_player_service.dart' show queueEndReached;
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/motion/queue_end_nudge.dart';

void main() {
  final ticks = <Object?>[];

  setUp(() {
    ticks.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            ticks.add(call.arguments);
          }
          return null;
        });
  });

  Future<void> pump(WidgetTester tester, {bool reducedMotion = false}) =>
      tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: reducedMotion),
              child: const Center(
                child: QueueEndNudge(child: Icon(Icons.skip_next)),
              ),
            ),
          ),
        ),
      );

  double x(WidgetTester tester) => tester.getCenter(find.byType(Icon)).dx;

  testWidgets('Next on the last song pushes the glyph and lets it back', (
    tester,
  ) async {
    await pump(tester);
    final rest = x(tester);
    queueEndReached.value++;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 95));
    expect(x(tester) - rest, inInclusiveRange(4, QueueEndNudge.reach));
    expect(ticks, ['HapticFeedbackType.lightImpact']);
    await tester.pumpAndSettle();
    expect(x(tester), rest);
  });

  testWidgets('reduced motion leaves the tick alone', (tester) async {
    await pump(tester, reducedMotion: true);
    final rest = x(tester);
    queueEndReached.value++;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 95));
    expect(x(tester), rest);
    expect(ticks, hasLength(1));
  });
}
