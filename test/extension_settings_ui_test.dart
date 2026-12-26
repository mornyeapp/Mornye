import 'dart:async';
import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/l10n/l10n.dart' show appLocalizationsDelegates;
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/extension_detail_page.dart';
import 'package:mornye/screens/settings/extensions_page.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/extension_icon_image.dart';

import 'support/fixed_settings.dart';

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(
    extensions: [
      Extension(
        id: 'example.account',
        name: 'example.account',
        displayName: 'Example Music',
        version: '1.0.0',
        description: 'Music with optional personal account access.',
        enabled: true,
        status: 'loaded',
        settings: [
          ExtensionSetting(
            key: 'mode',
            label: 'Download account',
            type: 'select',
            defaultValue: 'Shared account',
            description: 'Choose the account used to download your music.',
            options: [
              'Shared account',
              'Personal account with extended access',
            ],
          ),
          ExtensionSetting(
            key: 'connect',
            label: 'Connect my music account and complete verification',
            type: 'button',
            action: 'connectAccount',
            description:
                'Sign in using your own account. You may be asked for a verification code.',
          ),
        ],
      ),
    ],
  );
}

class _NumberExtensions extends _Extensions {
  @override
  ExtensionState build() {
    final initial = super.build();
    return initial.copyWith(
      extensions: [
        initial.extensions.single.copyWith(
          settings: const [
            ExtensionSetting(
              key: 'delay',
              label: 'Delay',
              type: 'number',
              defaultValue: 2,
            ),
          ],
        ),
      ],
    );
  }

  void removeAll() => state = state.copyWith(extensions: const []);
}

class _IconExtensions extends _Extensions {
  @override
  ExtensionState build() {
    final initial = super.build();
    return initial.copyWith(
      extensions: [
        initial.extensions.single.copyWith(iconPath: '/example-icon.png'),
      ],
    );
  }
}

class _PermissionExtensions extends _Extensions {
  @override
  ExtensionState build() {
    final initial = super.build();
    return initial.copyWith(
      extensions: [
        initial.extensions.single.copyWith(
          permissions: const [
            'network:*',
            'network:http',
            'network:example.com',
            'storage:cache',
          ],
        ),
      ],
    );
  }
}

void main() {
  const channel = MethodChannel('com.zarz.mornye/backend');
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets('extension detail icon decode follows display density', (
    tester,
  ) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (call) async => call.method == 'getExtensionSettings' ? '{}' : null,
        );
    for (final density in [1.0, 3.0]) {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(FixedSettingsNotifier.new),
            extensionProvider.overrideWith(_IconExtensions.new),
          ],
          child: MaterialApp(
            theme: MornyeTheme.build(Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(devicePixelRatio: density),
              child: child!,
            ),
            home: const ExtensionDetailPage(extensionId: 'example.account'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final image = tester.widget<Image>(find.byType(Image));
      expect(image.image, isA<ExtensionIconImage>());
      final fitted = image.image as ExtensionIconImage;
      expect(fitted.extent, (56 * density).ceil());
      expect(tester.getSize(find.byType(Image)), const Size(56, 56));
      expect(tester.takeException(), isNull);
    }
  });

  for (final mornye in [false, true]) {
    testWidgets(
      'account settings work at narrow width and large text ($mornye)',
      (tester) async {
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final updates = <Map<String, dynamic>>[];
        final actions = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              if (call.method == 'getExtensionSettings') return '{}';
              if (call.method == 'setExtensionSettings') {
                updates.add(
                  jsonDecode((call.arguments as Map)['settings'] as String)
                      as Map<String, dynamic>,
                );
                return null;
              }
              if (call.method == 'invokeExtensionAction') {
                actions.add((call.arguments as Map)['action'] as String);
                return jsonEncode({
                  'success': true,
                  'action_form': {
                    'version': 1,
                    'title': 'Account login',
                    'submit_action': 'submitAccount',
                    'cancel_action': '',
                    'fields': [
                      {
                        'key': 'password',
                        'label': 'Password',
                        'type': 'password',
                      },
                    ],
                  },
                });
              }
              return null;
            });
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsProvider.overrideWith(FixedSettingsNotifier.new),
              extensionProvider.overrideWith(_Extensions.new),
            ],
            child: MaterialApp(
              theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(1.3)),
                child: child!,
              ),
              home: const ExtensionDetailPage(extensionId: 'example.account'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final mode = find.byWidgetPredicate(
          (widget) =>
              widget is SettingsItem && widget.title == 'Download account',
        );
        await tester.scrollUntilVisible(mode, 150);
        await tester.tap(find.text('Download account'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Personal account with extended access'));
        await tester.pumpAndSettle();
        expect(updates, [
          {'mode': 'Personal account with extended access'},
        ]);

        final connect = find.byWidgetPredicate(
          (widget) =>
              widget is SettingsItem &&
              widget.title ==
                  'Connect my music account and complete verification',
        );
        await tester.scrollUntilVisible(connect, 150);
        await tester.tap(
          find.text('Connect my music account and complete verification'),
        );
        // The action row remains busy while its account dialog is open.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Account login'), findsOneWidget);
        expect(
          find.byType(mornye ? CupertinoTextField : TextFormField),
          findsOneWidget,
        );
        expect(
          find.text('The extension returned an invalid account form.'),
          findsNothing,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(actions, ['connectAccount']);
        expect(updates.single.containsKey('password'), isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a setting that fails to save says so and keeps its value', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getExtensionSettings') return '{}';
          if (call.method == 'setExtensionSettings') {
            throw PlatformException(code: 'failed', message: 'Disk is full');
          }
          return null;
        });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          extensionProvider.overrideWith(_Extensions.new),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ExtensionDetailPage(extensionId: 'example.account'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Personal account with extended access'));
    await tester.pumpAndSettle();
    expect(find.textContaining("Couldn't save Download account"), findsOne);
    expect(find.text('Shared account'), findsOneWidget);
    expect(find.text('Personal account with extended access'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  Widget detailPage(ExtensionNotifier Function() extensions, {bool? mornye}) =>
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          extensionProvider.overrideWith(extensions),
        ],
        child: MaterialApp(
          theme: mornye == true ? MornyeTheme.build(Brightness.light) : null,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ExtensionDetailPage(extensionId: 'example.account'),
        ),
      );

  testWidgets('leaving before the settings load is fine', (tester) async {
    final settings = Completer<String>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (call) async =>
              call.method == 'getExtensionSettings' ? settings.future : null,
        );
    await tester.pumpWidget(detailPage(_Extensions.new));
    await tester.pumpWidget(const SizedBox.shrink());
    settings.complete('{}');
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a removed extension keeps its name while the page leaves', (
    tester,
  ) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (call) async => call.method == 'getExtensionSettings' ? '{}' : null,
        );
    final extensions = _NumberExtensions();
    await tester.pumpWidget(detailPage(() => extensions));
    await tester.pumpAndSettle();
    extensions.removeAll();
    await tester.pumpAndSettle();
    expect(find.text('Example Music'), findsWidgets);
    expect(find.text('Unknown'), findsNothing);
  });

  for (final mornye in [false, true]) {
    testWidgets('a number takes a decimal comma and refuses text ($mornye)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final saved = <Object?>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getExtensionSettings') return '{}';
            if (call.method == 'setExtensionSettings') {
              final args = call.arguments as Map;
              final settings = jsonDecode(args['settings'] as String) as Map;
              saved.add(settings['delay']);
            }
            return null;
          });
      await tester.pumpWidget(
        detailPage(_NumberExtensions.new, mornye: mornye),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delay'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), 'soon');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid number.'), findsOneWidget);
      expect(saved, isEmpty);
      await tester.enterText(find.byType(EditableText), '1,5');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(saved, [1.5]);
      expect(find.text('1.5'), findsOneWidget);
    });
  }

  testWidgets('values a button returns that fail to save say so', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getExtensionSettings') return '{}';
          if (call.method == 'setExtensionSettings') {
            throw PlatformException(code: 'failed', message: 'Disk is full');
          }
          if (call.method == 'invokeExtensionAction') {
            return jsonEncode({
              'success': true,
              'setting_updates': {
                'mode': 'Personal account with extended access',
              },
            });
          }
          return null;
        });
    await tester.pumpWidget(detailPage(_Extensions.new));
    await tester.pumpAndSettle();
    await tester.tap(
      find.text('Connect my music account and complete verification'),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining("Couldn't save Download account"), findsOne);
    expect(find.text('Shared account'), findsOneWidget);
  });

  for (final mornye in [false, true]) {
    testWidgets('extension permissions read in the app language ($mornye)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (call) async => call.method == 'getExtensionSettings' ? '{}' : null,
          );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(FixedSettingsNotifier.new),
            extensionProvider.overrideWith(_PermissionExtensions.new),
          ],
          child: MaterialApp(
            theme: mornye ? MornyeTheme.build(Brightness.light) : null,
            locale: const Locale('id'),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const ExtensionDetailPage(extensionId: 'example.account'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          mornye
              ? 'Akses jaringan ke semua domain'
              : 'Boleh mengakses semua alamat',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Koneksi HTTP tanpa enkripsi diizinkan'),
        findsOneWidget,
      );
      expect(
        find.text(
          mornye
              ? 'Akses jaringan ke example.com'
              : 'Boleh mengakses example.com',
        ),
        findsOneWidget,
      );
      expect(find.text('Akses penyimpanan: cache'), findsOneWidget);
      expect(find.textContaining('Network access'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final page in [
    const ExtensionDetailPage(extensionId: 'example.account'),
    const ExtensionsPage(),
  ]) {
    testWidgets('${page.runtimeType} glass skips the plain page backdrop', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (call) async => call.method == 'getExtensionSettings' ? '{}' : null,
          );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(FixedSettingsNotifier.new),
            extensionProvider.overrideWith(_Extensions.new),
          ],
          child: MaterialApp(
            theme: MornyeTheme.build(Brightness.dark),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: page,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final glass = find.ancestor(
        of: find.text(
          page is ExtensionsPage
              ? 'Install Extension'
              : 'Music with optional personal account access.',
        ),
        matching: find.byType(MornyeGlass),
      );
      expect(glass, findsOneWidget);
      expect(tester.widget<MornyeGlass>(glass).samplesBackdrop, isFalse);
      expect(
        find.descendant(of: glass, matching: find.byType(BackdropFilter)),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
