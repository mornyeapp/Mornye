import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoButton;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/tutorial_screen.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/desktop/desktop_step_panel.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    debugDesktopPlatformOverride = true;
  });

  tearDown(() => debugDesktopPlatformOverride = null);

  Future<ProviderContainer> pumpTutorial(
    WidgetTester tester, {
    required bool mornye,
  }) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [settingsProvider.overrideWith(FixedSettingsNotifier.new)],
    );
    addTearDown(container.dispose);
    final router = GoRouter(
      initialLocation: '/tutorial',
      routes: [
        GoRoute(path: '/', builder: (context, state) => const Text('home')),
        GoRoute(
          path: '/tutorial',
          builder: (context, state) => const TutorialScreen(),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  AppLocalizations l10n(WidgetTester tester) =>
      AppLocalizations.of(tester.element(find.byType(TutorialScreen)));

  Finder pushButton(String label) => find.ancestor(
    of: find.text(label),
    matching: find.byType(DesktopPushButton),
  );

  double page(WidgetTester tester) =>
      tester.widget<PageView>(find.byType(PageView)).controller!.page!;

  testWidgets('a Mornye computer shows the tutorial in setup\'s panel', (
    tester,
  ) async {
    await pumpTutorial(tester, mornye: true);
    final strings = l10n(tester);

    final pages = tester.getRect(find.byType(PageView));
    expect(pages.width, desktopStepPanelWidth);
    final next = tester.getRect(pushButton(strings.setupNext));
    expect(next.bottom - pages.top, desktopStepPanelHeight);
    expect(next.right, pages.right);
    final title = tester.widget<Text>(find.text(strings.tutorialWelcomeTitle));
    expect(title.style?.fontSize, 17);
    expect(title.style?.fontWeight, FontWeight.w700);
    final note = tester.widget<Text>(find.text(strings.tutorialWelcomeDesc));
    expect(note.style?.fontSize, 13);
    expect(find.byType(DesktopStepDots), findsOneWidget);

    // First page: Skip and the accent Next, no Back yet.
    expect(pushButton(strings.setupSkip), findsOneWidget);
    expect(pushButton(strings.setupNext), findsOneWidget);
    expect(
      tester.widget<DesktopPushButton>(pushButton(strings.setupNext)).accent,
      isTrue,
    );
    expect(find.text('Back'), findsNothing);
    expect(find.byType(ExpressiveButton), findsNothing);
    // Next sits to the right of Skip, at the bottom right.
    expect(
      tester.getCenter(pushButton(strings.setupNext)).dx,
      greaterThan(tester.getCenter(pushButton(strings.setupSkip)).dx),
    );

    await tester.tap(pushButton(strings.setupNext));
    await tester.pumpAndSettle();
    expect(page(tester), 1);
    expect(pushButton('Back'), findsOneWidget);
  });

  testWidgets('the demos and the closing line carry no filled card', (
    tester,
  ) async {
    await pumpTutorial(tester, mornye: true);
    final strings = l10n(tester);
    final controller = tester
        .widget<PageView>(find.byType(PageView))
        .controller!;
    for (var index = 1; index < 6; index++) {
      controller.jumpToPage(index);
      await tester.pumpAndSettle();
      final scheme = Theme.of(
        tester.element(find.byType(TutorialScreen)),
      ).colorScheme;
      final filled = find.byWidgetPredicate((widget) {
        if (widget is! Container) return false;
        final decoration = widget.decoration;
        if (decoration is! BoxDecoration) return false;
        final color = decoration.color;
        return color == scheme.primaryContainer ||
            color == scheme.surfaceContainerHighest.withValues(alpha: 0.5);
      });
      expect(filled, findsNothing, reason: 'page $index');
    }
    expect(find.text(strings.tutorialReadyMessage), findsOneWidget);
    // The last page ends with Get Started; Skip would do the same.
    expect(pushButton(strings.setupGetStarted), findsOneWidget);
    expect(pushButton(strings.setupSkip), findsNothing);
  });

  testWidgets('the download demo turns its glyph into a ring and back', (
    tester,
  ) async {
    await pumpTutorial(tester, mornye: true);
    final strings = l10n(tester);
    tester.widget<PageView>(find.byType(PageView)).controller!.jumpToPage(2);
    await tester.pumpAndSettle();

    final start = find.bySemanticsLabel(strings.tutorialStartDownloadSemantics);
    expect(start, findsOneWidget);
    final button = find.descendant(
      of: find.byType(TutorialScreen),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is CupertinoButton && widget.minimumSize?.width == 28,
      ),
    );
    expect(tester.getSize(button), const Size.square(28));
    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      find.bySemanticsLabel(strings.tutorialDownloadInProgressSemantics),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 2));
    expect(
      find.bySemanticsLabel(strings.tutorialDownloadCompletedSemantics),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 3));
    expect(start, findsOneWidget);
  });

  testWidgets('Enter moves on and Skip stores the finished tutorial', (
    tester,
  ) async {
    final container = await pumpTutorial(tester, mornye: true);
    final strings = l10n(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(page(tester), 1);

    expect(container.read(settingsProvider).hasCompletedTutorial, isFalse);
    await tester.tap(pushButton(strings.setupSkip));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).hasCompletedTutorial, isTrue);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('Material on a computer keeps the walkthrough layout', (
    tester,
  ) async {
    await pumpTutorial(tester, mornye: false);
    final strings = l10n(tester);
    expect(find.byType(DesktopStepPanel), findsNothing);
    expect(find.byType(DesktopPushButton), findsNothing);
    expect(
      find.ancestor(
        of: find.text(strings.setupNext),
        matching: find.byType(ExpressiveButton),
      ),
      findsOneWidget,
    );
    expect(find.text(strings.setupSkip), findsOneWidget);
  });
}
