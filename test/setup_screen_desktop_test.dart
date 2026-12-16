import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoButton;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart'
    show M3EExtendedFab;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/setup_screen.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_folders.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

class _Settings extends FixedSettingsNotifier {
  @override
  Future<void> ensureLoaded() async {}
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    debugDesktopPlatformOverride = true;
    debugDesktopMusicDirectoryOverride = '/Users/listener/Music';
  });

  tearDown(() {
    debugDesktopPlatformOverride = null;
    debugDesktopMusicDirectoryOverride = null;
  });

  Future<void> pumpSetup(WidgetTester tester, {required bool mornye}) async {
    tester.view.physicalSize = const Size(1400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingsProvider.overrideWith(_Settings.new)],
        child: MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const SetupScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder pushButton(String label) => find.ancestor(
    of: find.text(label),
    matching: find.byType(CupertinoButton),
  );

  testWidgets('a Mornye computer shows setup as a small centered panel', (
    tester,
  ) async {
    await pumpSetup(tester, mornye: true);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.byType(M3EExtendedFab), findsNothing);
    expect(find.byType(AppProgressIndicator), findsNothing);
    expect(find.text('1/3'), findsNothing);

    // Next is one 28 pt accent capsule, at the panel's bottom right.
    final next = pushButton('Next');
    expect(tester.getSize(next).height, 28);
    expect(
      tester.widget<CupertinoButton>(next).color,
      MornyeTheme.build(Brightness.dark).colorScheme.primary,
    );
    expect(tester.getTopRight(next).dx, lessThanOrEqualTo(700 + 220));
    final title = tester.widget<Text>(find.text('Mornye'));
    expect(title.style?.fontSize, 26);

    await tester.tap(next);
    await tester.pumpAndSettle();
    final heading = tester.widget<Text>(find.text('Choose Language'));
    expect(heading.style?.fontSize, 17);
    expect(pushButton('Back'), findsOneWidget);
    // The languages sit behind one pop-up instead of a list of filled rows.
    expect(find.text('English'), findsNothing);
    await tester.tap(find.text('System Default'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Deutsch'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SetupScreen)),
    );
    expect(container.read(settingsProvider).locale, 'de');

    await tester.tap(pushButton('Next'));
    await tester.pumpAndSettle();
    expect(find.text('/Users/listener/Music/Mornye'), findsOneWidget);
    expect(pushButton('Change folder'), findsOneWidget);
    expect(pushButton('Get Started'), findsOneWidget);
    expect(
      tester.widget<CupertinoButton>(pushButton('Get Started')).onPressed,
      isNotNull,
    );
    // No filled card around the chosen folder.
    expect(find.byType(ListTile), findsNothing);

    await tester.tap(pushButton('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Choose Language'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('Material computer setup keeps its wizard', (tester) async {
    await pumpSetup(tester, mornye: false);
    expect(find.text('1/3'), findsOneWidget);
    expect(find.byType(AppProgressIndicator), findsOneWidget);
    expect(
      find.byType(FloatingActionButton).evaluate().length +
          find.byType(M3EExtendedFab).evaluate().length,
      1,
    );
    expect(find.byType(CupertinoButton), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('phone setup keeps its wizard in the Mornye style', (
    tester,
  ) async {
    debugDesktopPlatformOverride = false;
    const permissions = MethodChannel(
      'flutter.baseflow.com/permissions/methods',
    );
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      permissions,
      (_) async => PermissionStatus.granted.index,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(permissions, null));
    await pumpSetup(tester, mornye: true);
    expect(find.text('1/4'), findsOneWidget);
    expect(find.byType(AppProgressIndicator), findsOneWidget);
    expect(find.text('Back'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
