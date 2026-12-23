import 'package:flutter/rendering.dart'
    show RenderCustomPaint, debugOnProfilePaint;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';

void main() {
  testWidgets('the loading morph paints without rebuilding its widgets', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Center(child: AppLoadingIndicator()),
      ),
    );
    const step = Duration(microseconds: 16667);
    await tester.pump(step);
    final root = tester.element(find.byType(AppLoadingIndicator));
    final paint = tester.renderObject<RenderCustomPaint>(
      find.descendant(
        of: find.byType(LoadingIndicator),
        matching: find.byType(CustomPaint),
      ),
    );
    expect(paint.size, const Size.square(32));
    var paints = 0;
    var builds = 0;
    final previousPaint = debugOnProfilePaint;
    final previousBuild = debugOnRebuildDirtyWidget;
    try {
      debugOnProfilePaint = (object) {
        if (identical(object, paint)) paints++;
      };
      debugOnRebuildDirtyWidget = (element, _) {
        if (identical(element, root)) builds++;
        element.visitAncestorElements((ancestor) {
          if (!identical(ancestor, root)) return true;
          builds++;
          return false;
        });
      };
      for (var frame = 0; frame < 120; frame++) {
        await tester.pump(step);
      }
    } finally {
      debugOnProfilePaint = previousPaint;
      debugOnRebuildDirtyWidget = previousBuild;
    }
    expect(paints, 120);
    expect(builds, 0);
  });

  for (final reduced in [false, true]) {
    testWidgets(
      'loading stops when ${reduced ? 'motion is reduced' : 'its tab is hidden'} and resumes',
      (tester) async {
        var stopped = false;
        late StateSetter update;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(disableAnimations: reduced && stopped),
                  child: TickerMode(
                    enabled: reduced || !stopped,
                    child: const Column(
                      children: [
                        AppLoadingIndicator(semanticLabel: 'Loading'),
                        ShimmerLoading(
                          child: SkeletonBox(width: 100, height: 40),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.binding.hasScheduledFrame, isTrue);
        update(() => stopped = true);
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        expect(tester.binding.hasScheduledFrame, isFalse);
        final indicator = tester.widget<LoadingIndicator>(
          find.byType(LoadingIndicator),
        );
        expect(indicator.value, isNull);
        expect(indicator.semanticsLabel, 'Loading');
        if (reduced) expect(find.bySubtype<ShaderMask>(), findsNothing);
        update(() => stopped = false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.binding.hasScheduledFrame, isTrue);
        expect(find.bySubtype<ShaderMask>(), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('reduced motion shows list content immediately', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: StaggeredListItem(index: 8, child: Text('Album')),
        ),
      ),
    );
    expect(find.text('Album').hitTestable(), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(StaggeredListItem),
        matching: find.byType(FadeTransition),
      ),
      findsNothing,
    );
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('only the first reveal animates, never a row scrolled in', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ListView.builder(
          controller: controller,
          itemCount: 14,
          itemBuilder: (context, index) => StaggeredListItem(
            index: index,
            child: SizedBox(height: 100, child: Text('Song ${index + 1}')),
          ),
        ),
      ),
    );
    // A row animates while it is not fully shown yet.
    bool animates(String title) => tester
        .widgetList<FadeTransition>(
          find.descendant(
            of: find.ancestor(
              of: find.text(title),
              matching: find.byType(StaggeredListItem),
            ),
            matching: find.byType(FadeTransition),
          ),
        )
        .any((fade) => fade.opacity.value < 1);
    expect(animates('Song 1'), isTrue);
    await tester.pumpAndSettle();
    expect(animates('Song 1'), isFalse);

    // Rows the list builds while scrolled appear at once, the last as well
    // as those before it, and rows scrolled back to do not replay.
    Future<void> scrollTo(double target) async {
      final step = target > controller.offset ? 50.0 : -50.0;
      while ((target - controller.offset).abs() >= 50) {
        controller.jumpTo(controller.offset + step);
        await tester.pump();
        for (final element in find.byType(Text).evaluate()) {
          final title = (element.widget as Text).data!;
          expect(animates(title), isFalse, reason: '$title at $target');
        }
      }
    }

    await scrollTo(1000);
    expect(find.text('Song 14'), findsOneWidget);
    await scrollTo(0);
    expect(find.text('Song 1'), findsOneWidget);
  });
}
