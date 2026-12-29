import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/screens/settings/playback_settings_page.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/settings_part_page.dart';

void main() {
  testWidgets('the precise volume row stays lit when a setting changes', (
    tester,
  ) async {
    debugAndroidAudioSettingsOverride = true;
    addTearDown(() => debugAndroidAudioSettingsOverride = null);
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialSettingsProvider.overrideWithValue(const AppSettings()),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const SettingsPartPage(SettingsPart.sound),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = lookupAppLocalizations(const Locale('en'));
    bool lit() => tester
        .widget<SettingsSwitchItem>(
          find.widgetWithText(SettingsSwitchItem, l10n.precisePlayerVolume),
        )
        .enabled;
    expect(lit(), isTrue);
    await tester.tap(find.text(l10n.confirmLoudVolume));
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(lit(), isTrue, reason: 'frame $frame');
    }
    await tester.pumpAndSettle();
  });
}
