import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secure = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUpAll(() {
    messenger.setMockMethodCallHandler(secure, (call) async => null);
  });
  tearDownAll(() => messenger.setMockMethodCallHandler(secure, null));

  Future<bool> radioAfter({
    required int? migration,
    required bool radio,
  }) async {
    SharedPreferences.setMockInitialValues({
      'app_settings': jsonEncode(
        const AppSettings()
            .copyWith(isFirstLaunch: false, showRadioTab: radio)
            .toJson(),
      ),
      'settings_migration_version': ?migration,
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(settingsProvider.notifier).ensureLoaded();
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getInt('settings_migration_version'), 18);
    // What is stored must agree with what the app holds.
    final stored =
        jsonDecode(preferences.getString('app_settings')!)
            as Map<String, dynamic>;
    expect(
      AppSettings.fromJson(stored).showRadioTab,
      container.read(settingsProvider).showRadioTab,
    );
    return container.read(settingsProvider).showRadioTab;
  }

  test('an install from before the new default gets the Radio tab', () async {
    for (final migration in [15, 17]) {
      expect(
        await radioAfter(migration: migration, radio: false),
        isTrue,
        reason: 'from migration $migration',
      );
    }
  });

  test('a Radio tab switched off after the change stays off', () async {
    expect(await radioAfter(migration: 18, radio: false), isFalse);
  });

  test('a Radio tab that was on stays on', () async {
    expect(await radioAfter(migration: 17, radio: true), isTrue);
  });

  test(
    'settings stored without a migration number keep their choice',
    () async {
      expect(await radioAfter(migration: null, radio: false), isFalse);
    },
  );
}
