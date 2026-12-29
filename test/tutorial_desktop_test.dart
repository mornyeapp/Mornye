import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/tutorial_screen.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/pump_frames.dart';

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
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await pumpFrames(tester, 40);
    return container;
  }

  Finder step(String title) => find.bySemanticsLabel(RegExp('^$title'));

  for (final mornye in [true, false]) {
    testWidgets('someone whose setup ended before the tour gets the tour alone '
        '(${mornye ? 'Mornye' : 'Material'})', (tester) async {
      final container = await pumpTutorial(tester, mornye: mornye);
      expect(step('Add what you need'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await pumpFrames(tester, 30);
      expect(step('Find a song'), findsOneWidget);
      // There is no setup to go back to.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await pumpFrames(tester, 30);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await pumpFrames(tester, 30);
      expect(step('Add what you need'), findsOneWidget);

      await tester.tap(find.text('Skip'));
      await pumpFrames(tester, 50);
      expect(step('Ready when you are'), findsOneWidget);
      expect(container.read(settingsProvider).hasCompletedTutorial, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await pumpFrames(tester, 40);
      expect(container.read(settingsProvider).hasCompletedTutorial, isTrue);
      expect(find.text('home'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 7));
      expect(tester.takeException(), isNull);
    });
  }
}
