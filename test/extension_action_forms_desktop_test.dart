import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/extension_action_forms.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';

void main() {
  const channel = MethodChannel('com.zarz.mornye/backend');

  testWidgets('a Mornye computer sets the form as compact rimmed fields', (
    tester,
  ) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          return jsonEncode({
            'success': true,
            'result': {
              'success': true,
              'action_form': {
                'version': 1,
                'title': 'Connect your account',
                'description': 'Sign in to continue.',
                'submit_action': 'connectAccount',
                'fields': [
                  {
                    'key': 'region',
                    'label': 'Account region',
                    'type': 'select',
                    'options': ['Europe', 'Asia'],
                  },
                  {
                    'key': 'password',
                    'label': 'Password',
                    'type': 'password',
                    'required': true,
                  },
                ],
              },
            },
          });
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () {
                  // The mocked method channel answers only off the desktop.
                  debugDesktopPlatformOverride = false;
                  runExtensionActionWithForms(
                    context,
                    'example.account',
                    'connectAccount',
                  );
                  debugDesktopPlatformOverride = true;
                },
                child: const Text('Connect'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();

    expect(find.text('Connect your account'), findsOneWidget);
    // No phone-style filled fields; the label sits on the field's rim.
    expect(find.byType(CupertinoTextField), findsNothing);
    final password = tester.widget<TextField>(find.byType(TextField));
    expect(password.obscureText, isTrue);
    expect(password.decoration?.labelText, 'Password');
    expect(tester.getSize(find.byType(TextField)).height, lessThan(44));
    expect(find.byIcon(CupertinoIcons.chevron_up_chevron_down), findsOne);
    // The description starts at the text column's edge, not centered.
    expect(
      tester.getTopLeft(find.text('Sign in to continue.')).dx,
      tester.getTopLeft(find.text('Connect your account')).dx,
    );

    await tester.tap(find.text('Europe'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Asia'));
    await tester.pumpAndSettle();
    expect(find.text('Asia'), findsOneWidget);
  });
}
