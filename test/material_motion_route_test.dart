import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/recognition/recognition_route.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/widgets/motion/material_motion_route.dart';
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
    Future<NavigatorState> mount(
      WidgetTester tester,
      MaterialMotionTier tier,
    ) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          theme: AppTheme.light().copyWith(platform: TargetPlatform.android),
          builder: (_, child) => MaterialMotionScope(tier: tier, child: child!),
          home: const Scaffold(body: Text('Below')),
        ),
      );
      return navigator.currentState!;
    }

    void reduceMotion(WidgetTester tester) {
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
    }

    double left(WidgetTester tester, String label) =>
        tester.getTopLeft(find.text(label, skipOffstage: false)).dx;

    testWidgets('$name opens and returns a result on high', (tester) async {
      final navigator = await mount(tester, MaterialMotionTier.high);
      final route = make((_) => const Text('Opened'));
      final result = navigator.push(route);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 55));
      expect(find.text('Opened'), findsOneWidget);
      expect(route.animation!.value, inExclusiveRange(0, 1));
      expect(left(tester, 'Below'), 0);
      reduceMotion(tester);
      await tester.pump();
      await tester.pump();
      expect(route.animation!.isCompleted, isTrue);
      navigator.pop('done');
      await tester.pump();
      await tester.pump();
      expect(find.text('Opened'), findsNothing);
      expect(await result, 'done');
    });

    testWidgets('$name slides as an ordinary page on low', (tester) async {
      final navigator = await mount(tester, MaterialMotionTier.low);

      /// Where the page and the one below it are on each frame of an
      /// opening and a closing.
      Future<List<(double, double)>> follow(PageRoute<String> route) async {
        final places = <(double, double)>[];
        final entrance = route is MaterialMotionRoute<String>
            ? route.entrance
            : null;
        final result = navigator.push(route);
        await tester.pump();
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          places.add((left(tester, 'Opened'), left(tester, 'Below')));
          // What the page draws itself is at its end already.
          if (entrance != null) expect(entrance.value, 1);
        }
        expect(route.animation!.value, inExclusiveRange(0, 1));
        await tester.pumpAndSettle();
        expect(left(tester, 'Opened'), 0);
        navigator.pop('done');
        await tester.pump();
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          places.add((left(tester, 'Opened'), left(tester, 'Below')));
        }
        await tester.pumpAndSettle();
        expect(find.text('Opened'), findsNothing);
        expect(left(tester, 'Below'), 0);
        expect(await result, 'done');
        return places;
      }

      const page = Align(
        alignment: Alignment.topLeft,
        child: Material(child: Text('Opened')),
      );
      final ordinary = await follow(
        SteadyPageRoute<String>(builder: (_) => page),
      );
      expect(ordinary.first.$1, greaterThan(0));
      expect(await follow(make((_) => page)), ordinary);
    });

    testWidgets('$name cuts on low with reduced motion', (tester) async {
      final navigator = await mount(tester, MaterialMotionTier.low);
      reduceMotion(tester);
      final route = make((_) => const Text('Opened'));
      final result = navigator.push(route);
      await tester.pump();
      await tester.pump();
      expect(route.animation!.isCompleted, isTrue);
      expect(left(tester, 'Opened'), 0);
      navigator.pop('done');
      await tester.pump();
      await tester.pump();
      expect(find.text('Opened'), findsNothing);
      expect(await result, 'done');
    });

    testWidgets('$name stops sliding when motion is turned off', (
      tester,
    ) async {
      final navigator = await mount(tester, MaterialMotionTier.low);
      final route = make((_) => const Text('Opened'));
      navigator.push(route);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 55));
      expect(route.animation!.value, inExclusiveRange(0, 1));
      reduceMotion(tester);
      await tester.pump();
      await tester.pump();
      expect(route.animation!.isCompleted, isTrue);
      expect(left(tester, 'Opened'), 0);
    });
  }
}
