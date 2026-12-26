import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/recognition/recognition_route.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/song_details/song_words.dart';

const _origin = Rect.fromLTWH(35, 52, 40, 40);

void main() {
  for (final (name, make) in [
    (
      'Identify Song',
      (WidgetBuilder builder) =>
          RecognitionRoute<String>(origin: _origin, builder: builder),
    ),
    (
      'full lyrics',
      (WidgetBuilder builder) =>
          SongWordsRoute<String>(from: _origin, builder: builder),
    ),
  ]) {
    for (final tier in [MaterialMotionTier.low, MaterialMotionTier.high]) {
      testWidgets('$name opens and returns a result on ${tier.name}', (
        tester,
      ) async {
        final navigator = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: navigator,
            builder: (_, child) =>
                MaterialMotionScope(tier: tier, child: child!),
            home: const SizedBox(),
          ),
        );
        final route = make((_) => const Text('Opened'));
        final result = navigator.currentState!.push(route);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 55));
        expect(find.text('Opened'), findsOneWidget);
        if (tier == MaterialMotionTier.high) {
          expect(route.animation!.value, inExclusiveRange(0, 1));
          addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
          );
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          await tester.pump();
          await tester.pump();
        }
        expect(route.animation!.isCompleted, isTrue);
        navigator.currentState!.pop('done');
        await tester.pump();
        await tester.pump();
        expect(find.text('Opened'), findsNothing);
        expect(await result, 'done');
      });
    }
  }
}
