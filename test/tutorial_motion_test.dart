import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/tutorial_screen.dart';
import 'package:mornye/widgets/animation_utils.dart';

Widget _tutorial({bool reduced = false}) => ProviderScope(
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(400, 800),
        disableAnimations: reduced,
      ),
      child: const TutorialScreen(),
    ),
  ),
);

double _page(WidgetTester tester) =>
    tester.widget<PageView>(find.byType(PageView)).controller!.page!;

Finder _next(WidgetTester tester) => find.text(
  AppLocalizations.of(tester.element(find.byType(TutorialScreen))).setupNext,
);

void main() {
  testWidgets('Next turns the page on the expressive slow spatial spring', (
    tester,
  ) async {
    await tester.pumpWidget(_tutorial());
    await tester.pumpAndSettle();
    // The welcome tips rise in on the shared staggered reveal.
    expect(find.byType(StaggeredListItem), findsNWidgets(3));

    await tester.tap(_next(tester));
    await tester.pump();
    var highest = _page(tester);
    var moved = false;
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      moved = moved || (_page(tester) > 0 && _page(tester) < 1);
      highest = highest > _page(tester) ? highest : _page(tester);
    }
    expect(moved, isTrue);
    // The expressive slow spring overshoots slightly before settling.
    expect(highest, inInclusiveRange(1.01, 1.02));
    await tester.pumpAndSettle();
    expect(_page(tester), 1);
  });

  testWidgets('reduced motion shows the next page at once', (tester) async {
    await tester.pumpWidget(_tutorial(reduced: true));
    await tester.pumpAndSettle();
    expect(find.byType(StaggeredListItem), findsNWidgets(3));

    await tester.tap(_next(tester));
    await tester.pump();
    // The page is there in the first frame, not on the way.
    expect(_page(tester), 1);
  });

  testWidgets('system back turns to the previous page', (tester) async {
    await tester.pumpWidget(_tutorial(reduced: true));
    await tester.pumpAndSettle();
    bool canPop() => tester
        .widget<PopScope>(
          find.descendant(
            of: find.byType(TutorialScreen),
            matching: find.byWidgetPredicate((widget) => widget is PopScope),
          ),
        )
        .canPop;
    // The first page leaves as usual.
    expect(canPop(), isTrue);
    await tester.tap(_next(tester));
    await tester.pumpAndSettle();
    expect(_page(tester), 1);
    expect(canPop(), isFalse);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(TutorialScreen), findsOneWidget);
    expect(_page(tester), 0);
    expect(canPop(), isTrue);
  });

  testWidgets('every page fits a narrow scaled screen', (tester) async {
    // A 360 dp phone at the largest Interface size.
    tester.view.physicalSize = const Size(277, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const TutorialScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (var page = 1; page < 6; page++) {
      await tester.tap(_next(tester));
      await tester.pumpAndSettle();
      expect(_page(tester), page);
      expect(tester.takeException(), isNull);
    }
    // The last page scrolls to its closing card.
    final ready = find.text(
      AppLocalizations.of(
        tester.element(find.byType(TutorialScreen)),
      ).tutorialReadyMessage,
    );
    await tester.drag(
      find.ancestor(of: ready, matching: find.byType(SingleChildScrollView)),
      const Offset(0, -2000),
    );
    await tester.pumpAndSettle();
    final card = tester.getRect(ready);
    final next = tester.getRect(find.text('Get Started'));
    expect(card.bottom, lessThan(next.top));
  });
}
