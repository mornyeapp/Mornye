import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/cross_extension_share_sheet.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
import 'package:mornye/widgets/error_card.dart' show EmptyState;

void main() {
  const channel = MethodChannel('com.zarz.mornye/backend');

  Future<void> pump(WidgetTester tester, {required bool desktop}) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (call) async => jsonEncode([
            {
              'extension_id': 'example.one',
              'display_name': 'Example One',
              'found': true,
              'url': 'https://one.example.com/1',
            },
          ]),
        );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    addTearDown(() => debugDesktopPlatformOverride = null);
    // The mocked method channel answers only off the desktop, so the
    // lookup starts first and the desktop look follows.
    debugDesktopPlatformOverride = false;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: CrossExtensionShareSheet(
              name: 'Song',
              artists: 'Artist',
              type: 'track',
              sourceExtensionId: '',
            ),
          ),
        ),
      ),
    );
    debugDesktopPlatformOverride = desktop;
    await tester.pumpAndSettle();
  }

  testWidgets('a Mornye computer lists services as small ruled rows', (
    tester,
  ) async {
    await pump(tester, desktop: true);

    expect(find.text('Example One'), findsOneWidget);
    expect(find.byType(AppSheetOptions), findsOneWidget);
    expect(find.byType(DesktopGlyphButton), findsOneWidget);
    expect(find.byType(AppIconButton), findsNothing);
  });

  testWidgets('a phone keeps the large rows', (tester) async {
    await pump(tester, desktop: false);

    expect(find.text('Example One'), findsOneWidget);
    expect(find.byType(DesktopGlyphButton), findsNothing);
    expect(find.byType(AppIconButton), findsOneWidget);
  });

  testWidgets('Material says no service can look it up as an empty state', (
    tester,
  ) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => jsonEncode([]));
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: CrossExtensionShareSheet(
              name: 'Song',
              artists: 'Artist',
              type: 'track',
              sourceExtensionId: '',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(EmptyState), findsOneWidget);
    expect(find.byType(AppSheetOptions), findsNothing);
  });

  for (final size in [0.8, 1.3]) {
    testWidgets('the share sheet points at the button on the window at '
        'Interface size $size', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const button = ValueKey('share');
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) =>
              AdaptiveUiScaler(userScale: size, child: child!),
          home: const Align(
            alignment: Alignment(0.5, 0.5),
            child: SizedBox(key: button, width: 120, height: 48),
          ),
        ),
      );
      final origin = shareOriginOf(tester.element(find.byKey(button)));
      final onWindow = tester.getRect(find.byKey(button));
      expect(origin.topLeft, onWindow.topLeft);
      expect(origin.width, closeTo(onWindow.width, 0.001));
      expect(origin.height, closeTo(onWindow.height, 0.001));
    });
  }
}
